"""Serial local graphical verification. All mutable state lives outside the checkout."""
import contextlib
import fcntl
import os
from pathlib import Path
import platform
import plistlib
import shutil
import signal
import subprocess as sp
import sys
import tempfile
import time
import uuid

ROOT = Path.home() / "Library/Application Support/siphon-tests"
SNAPSHOT = ROOT / "restore.plist"
DESKTOP = ROOT / "desktop"
DOMAIN = "com.apple.dock"
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from contract import MARKERS, CASES


def native(*args, data=None):
    return sp.check_output([DESKTOP, *args], input=data, timeout=15)


def settings(values=None):
    if values is None:
        return plistlib.loads(native("read", DOMAIN))
    # CFPreferences can retain a numerically equal value with the wrong type.
    current = settings()
    ambiguous = {k for k in current.keys() & values.keys() if current[k] == values[k]
                 and plistlib.dumps(current[k]) != plistlib.dumps(values[k])}
    if ambiguous:
        filtered = {k: v for k, v in current.items() if k not in ambiguous}
        native("write", DOMAIN, data=plistlib.dumps(filtered, fmt=plistlib.FMT_BINARY))
    native("write", DOMAIN, data=plistlib.dumps(values, fmt=plistlib.FMT_BINARY))


def verify(expected):
    actual = settings()
    # Python equality conflates False, 0 and 0.0. Compare typed property lists.
    if plistlib.dumps(expected) != plistlib.dumps(actual):
        raise RuntimeError("Dock values, types or key presence changed")


def restart():
    old = native("dock", "restart")
    end = time.monotonic() + 12
    while time.monotonic() < end:
        time.sleep(0.2)
        try:
            if native("dock") != old:
                return
        except sp.CalledProcessError:
            pass
    raise RuntimeError("Replacement Dock did not expose its Accessibility children")


def restore():
    if not SNAPSHOT.exists():
        print("No pending restoration")
        return
    state = plistlib.loads(SNAPSHOT.read_bytes())
    if "dock" in state:
        expected = state["dock"]
        settings(expected)
        restart()
        # The old Dock can leave our temporary stack behind after restart.
        # Reapply once only for that extra item. Retain the journal on failure.
        tiles = settings().get("persistent-others", [])
        saved = expected.get("persistent-others", [])
        last = tiles[-1].get("tile-data", {}) if tiles else {}
        url = last.get("file-data", {}).get("_CFURLString")
        if state.get("stack") and url == state["stack"] and tiles[:-1] == saved:
            print("Temporary stack survived restart, restoring again")
            settings(expected)
            restart()
        verify(expected)
    native("warp", *state["pointer"])
    # A physical trackpad reports fractions. CGWarpMouseCursorPosition can
    # return the integral point even when passed the original fractions.
    actual = list(map(float, native("pointer").split()))
    expected = list(map(float, state["pointer"]))
    if actual != expected and actual != [int(x) for x in expected]:
        raise RuntimeError("Pointer did not return")
    SNAPSHOT.unlink()
    print("Verified restoration")


def checkpoint(state):
    temp = SNAPSHOT.with_suffix(".tmp")
    temp.write_bytes(plistlib.dumps(state, fmt=plistlib.FMT_BINARY))
    temp.replace(SNAPSHOT)


@contextlib.contextmanager
def transaction():
    if SNAPSHOT.exists():
        raise RuntimeError("Previous run needs make test-restore")
    state = {"pointer": native("pointer").decode().split()}
    checkpoint(state)
    try:
        yield state
    finally:
        previous = {sig: signal.signal(sig, signal.SIG_IGN) for sig in SIGNALS}
        try:
            restore()
        finally:
            for sig, handler in previous.items():
                signal.signal(sig, handler)


def matrix(state, folder, run):
    original = settings()
    state["dock"] = original
    state["stack"] = folder.resolve().as_uri() + "/"
    checkpoint(state)
    tile = {"tile-type": "directory-tile", "tile-data": {"file-data": {
        "_CFURLString": state["stack"], "_CFURLStringType": 15}}}
    for edge, hide, zoom in CASES:
        native("session")
        changes = dict(orientation=edge, autohide=hide, magnification=zoom, largesize=128.0)
        settings({**original, **changes, "persistent-others": original.get("persistent-others", []) + [tile]})
        restart()
        current = settings()
        if plistlib.dumps({k: current[k] for k in changes}) != plistlib.dumps(changes):
            raise RuntimeError("Dock did not adopt requested configuration")
        run("dock", f"{edge}-hide-{hide}-zoom-{zoom}", SIPHON_DOCK_FOLDER=str(folder))


def stop(child, sig=signal.SIGTERM):
    if child.poll() is None:
        child.send_signal(sig)
        try:
            child.wait(timeout=10)
        except sp.TimeoutExpired:
            child.kill()
            child.wait()


def fixture(stack, work, index, *options):
    bundle = f"local.siphon.fixture.{uuid.uuid4().hex}"
    contents = work / f"Fixture{index}.app/Contents"
    binary = contents / "MacOS/Fixture"
    binary.parent.mkdir(parents=True)
    shutil.copy2(DESKTOP, binary)
    (contents / "Info.plist").write_bytes(plistlib.dumps(dict(
        CFBundleIdentifier=bundle, CFBundleExecutable="Fixture", CFBundlePackageType="APPL")))
    ready = work / f"ready{index}"
    child = sp.Popen([binary, "fixture", ready, *options], start_new_session=True)
    stack.callback(stop, child)
    end = time.monotonic() + 10
    while not ready.exists():
        if child.poll() is not None or time.monotonic() > end:
            raise RuntimeError("Disposable fixture did not open")
        time.sleep(0.1)
    return bundle, child


def execute(command, log, fixtures, recorder):
    # Keep the observer, its fixture and any frozen subprocess in one group.
    with log.open("wb") as output:
        child = sp.Popen(command, stdout=output, stderr=sp.STDOUT, start_new_session=True)
        try:
            deadline = time.monotonic() + 600
            while child.poll() is None:
                native("session")
                if any(p.poll() is not None for p in fixtures):
                    raise RuntimeError("Fixture exited during suite")
                if recorder and recorder.poll() is not None:
                    raise RuntimeError("Recorder exited during suite")
                if time.monotonic() > deadline:
                    raise RuntimeError("Suite deadline expired")
                time.sleep(0.5)
            if child.returncode:
                raise RuntimeError(f"Suite failed ({child.returncode}), see private log")
        except BaseException:
            for sig in (signal.SIGCONT, signal.SIGTERM, signal.SIGKILL):
                child.poll()  # Reap the leader before signaling any remaining group members.
                with contextlib.suppress(ProcessLookupError):
                    os.killpg(child.pid, sig)
                time.sleep(0.1)
            child.wait()
            native("release")
            raise


def suite(mode, directory, report, state, stack, work):
    folder = work / "Stack"
    (folder / "Siphon fixture").mkdir(parents=True)
    recorder = None
    if mode == "record":
        movie = directory / "desktop.mov"
        recorder = sp.Popen(["screencapture", "-x", "-v", "-k", "-D1", movie], start_new_session=True)
        stack.callback(stop, recorder, signal.SIGINT)

    def run(name, label=None, **env):
        native("session")
        label = label or name
        report(f"start {label}")
        log = directory / (label + ".log")
        command = ["make", "test-" + name] if name != "build" else ["blood", "build"]
        if name in ("click", "quit"):
            command = ["tests/native.sh", "-k", "live Dock " + name]
        try:
            execute(["env", *[f"{k}={v}" for k, v in env.items()], *command], log,
                    (one,) if name == "quit" else (one, two), recorder)
        finally:
            if mode == "click" and log.exists():
                print(log.read_text(errors="replace"), end="", flush=True)
        if name in MARKERS:
            sp.run(["tests/require-live.sh", log, *MARKERS[name]], check=True)
        report(f"passed {label} {MARKERS.get(name, [])}")

    if mode != "matrix":
        # Restarting Dock just after minimization can leave the clicked app
        # running with an icon but no AX windows. Retire it before the matrix.
        with contextlib.ExitStack() as initial:
            first, one = fixture(initial, work, 1)
            second, two = fixture(initial, work, 2)
            if mode != "click":
                for name in ("unit", "build", "gui", "app", "switcher", "touch", "spaces", "actions"):
                    run(name)
                report("excluded test-denied (requires distinct app grants), physical input and real media")
            run("click", SIPHON_CLICK_FIXTURE=second if int(native("front")) == one.pid else first)

        with contextlib.ExitStack() as quitting:
            cancelled = work / "cancelled"
            normal, one = fixture(quitting, work, 5, cancelled)
            force, two = fixture(quitting, work, 6, "")
            run("quit", SIPHON_QUIT_NORMAL=normal, SIPHON_QUIT_FORCE=force,
                SIPHON_QUIT_CANCELLED=cancelled, SIPHON_QUIT_PID=two.pid)
            if two.wait(timeout=5) == 0 or one.poll() is not None or not cancelled.exists():
                raise RuntimeError("Expected cancelled quit and forced process exit")
        if mode == "click":
            return

    first, one = fixture(stack, work, 3)
    second, two = fixture(stack, work, 4)
    os.environ["SIPHON_FIXTURES"] = first + "," + second
    matrix(state, folder, run)


SIGNALS = (signal.SIGHUP, signal.SIGINT, signal.SIGTERM)


def interrupted(sig, frame):
    raise InterruptedError(f"signal {sig}")


def main(mode):
    os.umask(0o077)
    ROOT.mkdir(mode=0o700, parents=True, exist_ok=True)
    if ROOT.is_symlink() or ROOT.stat().st_mode & 0o077 or ROOT.stat().st_uid != os.getuid():
        raise RuntimeError("Harness directory must be private")
    with (ROOT / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        sp.run(["swiftc", "tests/harness/Desktop.swift", "-o", DESKTOP], check=True)
        if mode == "restore":
            return restore()
        if SNAPSHOT.exists():
            raise RuntimeError("First run make test-restore")
        for tool in ("blood", "make", "codesign", "git", "screencapture"):
            if not shutil.which(tool):
                raise RuntimeError(f"Missing {tool}")
        if os.environ.get("SIPHON_CAPTURE", "on") != "on":
            raise RuntimeError("Full coverage requires live capture")
        for key in list(os.environ):
            if key.startswith("SIPHON_") or key in ("MAKEFLAGS", "MFLAGS", "MAKELEVEL", "GUI_TEST"):
                del os.environ[key]
        displays = native("preflight").decode().strip()
        native("dock")
        directory = Path(tempfile.mkdtemp(prefix="run-", dir=ROOT))
        print("Private report directory", directory, flush=True)

        def report(message):
            print(message, flush=True)
            with (directory / "report.txt").open("a") as out:
                print(message, file=out)

        sha = sp.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
        dirty = bool(sp.check_output(["git", "status", "--porcelain"]))
        report(f"{sha} dirty={dirty} macOS {platform.mac_ver()[0]} {mode}\n{displays}")
        report("Dock " + str({k: v for k, v in settings().items() if k != "persistent-others"}))
        for sig in SIGNALS:
            signal.signal(sig, interrupted)
        try:
            with tempfile.TemporaryDirectory(dir="/private/tmp") as path, transaction() as state:
                with contextlib.ExitStack() as stack:
                    if mode == "preflight":
                        fixture(stack, Path(path), 1)
                        fixture(stack, Path(path), 2)
                    else:
                        suite(mode, directory, report, state, stack, Path(path))
            if mode == "record" and not (directory / "desktop.mov").stat().st_size:
                raise RuntimeError("Empty recording")
        except BaseException as error:
            report(f"failed {type(error).__name__} recovery_required={SNAPSHOT.exists()}")
            raise
        report("passed and restored")


if __name__ == "__main__":
    try:
        main(sys.argv[1])
    except sp.CalledProcessError as error:
        sys.exit(f"{Path(error.cmd[0]).name} {error.cmd[1]} exited {error.returncode}")
    except (RuntimeError, OSError, sp.TimeoutExpired) as error:
        sys.exit(str(error))
