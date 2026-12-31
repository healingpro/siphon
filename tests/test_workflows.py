"""Run the real `run:` text of workflow steps against fake commands. Never touches the desktop."""
import os
from pathlib import Path
import re
import shutil
import subprocess as sp
import tempfile
import textwrap
import unittest

import ci

WORKFLOWS = Path(__file__).resolve().parent.parent / ".github" / "workflows"
TABS = "Test with tabs preferred and windows minimizing into their app icon"
MATRIX = "Test the Dock with and without auto-hide and magnification"
DOCS = "Check for documentation-only changes"
STEPS = [
    ("Test AppKit windows, panels, capture and settings", "matrix.check == 'gui'",
     ["make test-gui test-switcher test-touch test-click 2>&1 | tee test.log",
      "python3 tests/contract.py test.log gui switcher touch"]),
    ("Test Spaces and frozen-app recovery", "matrix.check == 'spaces'",
     ["make test-spaces 2>&1 | tee spaces.log", "python3 tests/contract.py spaces.log spaces"]),
    ("Test preview actions across Spaces", "${{ !cancelled() && matrix.check == 'spaces' }}",
     ["make test-actions 2>&1 | tee actions.log", "python3 tests/contract.py actions.log actions"]),
    (TABS, "${{ !cancelled() && matrix.check == 'gui' }}", ["make test-windows 2>&1 | tee preferences.log"]),
    ("Test with Stage Manager", "${{ !cancelled() && matrix.check == 'gui' }}",
     ["make test-windows test-dock 2>&1 | tee stage-manager.log",
      'grep "Stage Manager is on" stage-manager.log']),
]
CONFIGURATIONS = [("0", "0"), ("0", "1"), ("1", "0"), ("1", "1")]

# Shell functions in place of every command that reaches the desktop, the network or a real run.
# BASH_ENV loads them into the step and into the scripts it starts.
FAKES = r"""
defaults() {
    [[ $# -ge 3 ]] || return 64
    local verb=$1 domain=$2 key=$3 value
    shift 3
    case $verb in
    write)
        # Only the forms the steps use: the key, the number of arguments and the type.
        case "$domain $key $# $1" in
        "com.apple.dock persistent-others 2 -array-add")
            # Only the folder of this run may be added, as a tile the Dock keeps.
            [[ $2 == "$TILE" ]] || return 64
            : >"$STATE/tile"
            return 0 ;;
        "com.apple.dock autohide 2 -bool" | "com.apple.dock magnification 2 -bool" | \
            "com.apple.dock minimize-to-application 2 -bool")
            case $2 in true) value=1 ;; false) value=0 ;; *) return 64 ;; esac ;;
        "com.apple.dock largesize 2 -float") value=$2 ;;
        "com.apple.dock orientation 1 "[!-]* | "-g AppleWindowTabbingMode 1 "[!-]*) value=$1 ;;
        *) return 64 ;;
        esac
        echo "$value" >"$STATE/$domain.$key" ;;
    read)
        [[ $# == 0 ]] || return 64
        [[ ! -e $STATE/$domain.$key ]] || echo "$(<"$STATE/$domain.$key")"
        [[ $key != "$UNREADABLE" ]] ;;
    *) return 64 ;;
    esac
}
# WRITEBACK names settings the old Dock saves over while quitting.
# STUCK lists the restarts (1, 2, ... or "all") after which the old Dock stays.
# KILL is what killall returns. LATE is how often the old Dock is still seen after that.
# UNREADABLE names a setting whose read prints its value and fails.
killall() {
    [[ $# == 1 && $1 == Dock ]] || return 64
    local count=$(($(<"$STATE/kills") + 1)) key
    echo "$count" >"$STATE/kills"
    for key in $WRITEBACK; do echo "$(<"$STATE/loaded.$key")" >"$STATE/$key"; done
    case " $STUCK " in *" all "* | *" $count "*) return "$KILL" ;; esac
    echo $(($(<"$STATE/pid") + 1)) >"$STATE/pid"
    for key in $WRITEBACK; do echo "$(<"$STATE/$key")" >"$STATE/loaded.$key"; done
    return "$KILL"
}
# PIDS replaces the answer, and LOST is what the first question returns without one.
pgrep() {
    [[ $# == 2 && $1 == -x && $2 == Dock ]] || return 64
    if (( $(<"$STATE/kills") && $(<"$STATE/late") )); then
        echo $(($(<"$STATE/late") - 1)) >"$STATE/late"
        echo 100
        return
    fi
    if [[ -n $LOST && ! -e $STATE/asked ]]; then : >"$STATE/asked"; return "$LOST"; fi
    printf '%b\n' "${PIDS:-$(<"$STATE/pid")}"
}
osascript() {
    [[ $# == 2 && $1 == -e && $2 == 'tell application "System Events" to tell process "Dock" to count of UI elements of list 1' ]] || return 64
    return "$SCRIPT"
}
sleep() { [[ $# == 1 && $1 != "$BROKEN_SLEEP" ]]; }
screencapture() { return 0; }
python3() { echo "$*" >>"$STATE/contracts"; return "$CONTRACT"; }
mktemp() { [[ "$*" == "-d /tmp/siphon-stack.XXXXXX" ]] && mkdir "$STATE/folder" && echo "$STATE/folder"; }
make() {
    local dock=$STATE/com.apple.dock
    echo "$* $(<"$dock.orientation") $(<"$dock.autohide") $(<"$dock.magnification")" \
        "$(<"$dock.minimize-to-application") $(<"$dock.largesize") $(<"$STATE/-g.AppleWindowTabbingMode")" >>"$STATE/runs"
    return "$MAKE"
}
# Answers `cat-file` and `diff --quiet` for the paths in CHANGED, one per line.
# Like Git without pathspec magic, `*` also matches `/`.
git() {
    case $1 in
    cat-file) return 0 ;;
    diff) ;;
    *) return 64 ;;
    esac
    while [[ $# -gt 0 && $1 != -- ]]; do shift; done
    [[ $# -gt 0 ]] || return 64
    shift
    local path spec pattern included excluded
    for path in $CHANGED; do
        included=0 excluded=0
        for spec; do
            case $spec in
            ':!'*)
                pattern=${spec#??}
                case $path in $pattern | $pattern/*) excluded=1 ;; esac ;;
            .) included=1 ;;
            *) case $path in $spec | $spec/*) included=1 ;; esac ;;
            esac
        done
        if [[ $included == 1 && $excluded == 0 ]]; then return 1; fi
    done
}
"""
# What the Dock needs to know about a folder in it.
TILE = ("<dict><key>tile-type</key><string>directory-tile</string><key>tile-data</key><dict><key>file-data</key>"
        "<dict><key>_CFURLString</key><string>file://{folder}/</string><key>_CFURLStringType</key><integer>15</integer>"
        "</dict></dict></dict>")
# The only real programs a step can find.
TOOLS = ("bash", "cat", "env", "mkdir", "tee")


def checked(name, script):
    """Refuse to run a script that could reach a program by another way than its plain name."""
    # The one path in the steps is where they create their folder.
    found = re.search(r"""(?<![\w$}<])/(?!tmp/siphon-stack\.XXXXXX\)|dev/null(?![^\s;&|)]))\w|\.\./|\bPATH=|\b(command|exec|sudo|builtin|enable)\b""",
                      re.sub(r"\A#!/bin/bash\n", "", script))
    if found:
        raise AssertionError(f"{name}: this test does not run a script with {found[0]!r}")
    return script


def step_block(workflow, name):
    """The lines of the one step called `name`."""
    lines = (WORKFLOWS / workflow).read_text().splitlines()
    starts = [i for i, line in enumerate(lines) if re.match(r" {6}- ", line)]
    blocks = [lines[a:b] for a, b in zip(starts, starts[1:] + [len(lines)])]
    title = re.compile(r" {6}(- | {2})name: " + re.escape(name) + r"\s*$")
    found = [block for block in blocks if any(title.match(line) for line in block)]
    if len(found) != 1:
        raise AssertionError(f"{workflow}: expected one step named {name!r}, found {len(found)}. "
                             "If the step was renamed, update this test.")
    return found[0]


def step_env(workflow, name, **matrix):
    """The step's own `env:` mapping, with the matrix filled in."""
    found = re.search(r"^        env:\n((?:          .*\n)+)", "\n".join(step_block(workflow, name)) + "\n", re.M)
    pairs = [line.strip().split(": ", 1) for line in found[1].splitlines()] if found else []
    return {key: re.sub(r"\$\{\{ matrix\.(\w+) \}\}", lambda value: matrix[value[1]], text) for key, text in pairs}


def step_script(workflow, name):
    """The `run: |` block of the one step called `name`, as GitHub would hand it to the shell."""
    block = step_block(workflow, name)
    for i, line in enumerate(block):
        key = re.match(r"( {6}(?:- | {2}))run: \|\s*$", line)
        if key:
            body = []
            for text in block[i + 1:]:
                if text.strip() and len(text) - len(text.lstrip()) <= len(key[1]):
                    break
                body.append(text)
            script = textwrap.dedent("\n".join(body) + "\n")
            if "${{" in script:
                raise AssertionError(f"{workflow}: step {name!r} uses an expression this test cannot fill in")
            return script
    raise AssertionError(f"{workflow}: step {name!r} has no `run: |` block")


class Steps(unittest.TestCase):
    def run_step(self, workflow, name, **env):
        script = step_script(workflow, name)
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            state, tools, scripts = root / "state", root / "bin", root / "tests"
            for path in (state, tools, scripts):
                path.mkdir()
            for tool in TOOLS:
                (tools / tool).symlink_to(shutil.which(tool, path="/bin:/usr/bin"))
            restart = scripts / "restart-dock.sh"
            shutil.copy(WORKFLOWS.parents[1] / "tests/restart-dock.sh", restart)  # With its mode.
            checked(restart.name, restart.read_text())
            for key, value in {"com.apple.dock.orientation": "bottom", "com.apple.dock.autohide": "0",
                               "com.apple.dock.magnification": "0", "com.apple.dock.minimize-to-application": "0",
                               "com.apple.dock.largesize": "64", "-g.AppleWindowTabbingMode": "manual"}.items():
                (state / key).write_text(value + "\n")
                (state / f"loaded.{key}").write_text(value + "\n")
            (state / "kills").write_text("0\n")
            (state / "pid").write_text("100\n")
            (state / "late").write_text(env.pop("LATE", "0") + "\n")
            (root / "fakes.sh").write_text(FAKES)
            (root / "step.sh").write_text(checked(name, script))
            output = root / "output"
            output.touch()
            environment = {"PATH": str(tools), "HOME": folder, "STATE": str(state), "BASH_ENV": str(root / "fakes.sh"),
                           "GITHUB_OUTPUT": str(output), "WRITEBACK": "", "STUCK": "", "KILL": "0", "PIDS": "", "TILE": TILE.format(folder=(state / "folder").resolve()),
                           "LOST": "", "SCRIPT": "0", "BROKEN_SLEEP": "", "UNREADABLE": "", "CONTRACT": "0", "MAKE": "0", **env}
            # What GitHub runs for `shell: bash`.
            done = sp.run(["/bin/bash", "--noprofile", "--norc", "-eo", "pipefail", "step.sh"], cwd=root,
                          env=environment, capture_output=True, text=True, timeout=30)
            done.runs, done.contracts = ([line.split() for line in (state / file).read_text().splitlines()]
                                         if (state / file).exists() else [] for file in ("runs", "contracts"))
            done.outputs = output.read_text().splitlines()
            done.tile = (state / "tile").exists()
            return done

    def tabs(self, **env):
        return self.run_step("graphical.yml", TABS, **env)

    def matrix(self, edge="left", **env):
        return self.run_step("graphical.yml", MATRIX, **step_env("graphical.yml", MATRIX, check="dock-" + edge), **env)

    def assert_tabs_rejected(self, done, reason):
        self.assertNotEqual(done.returncode, 0, done.stderr)
        self.assertIn("::error::Dock setup: " + reason, done.stdout)
        self.assertEqual(done.runs, [])

    def assert_matrix(self, done, edge, applied, status, reason=""):
        """`applied` lists the (auto-hide, magnification) pairs that reached `make`."""
        self.assertEqual(done.returncode, status, done.stderr)
        self.assertEqual(done.stdout.count("== auto-hide "), 4, done.stdout + done.stderr)
        self.assertEqual(done.runs, [["test-dock", edge, hide, zoom, "0", "128", "manual"] for hide, zoom in applied])
        self.assertEqual(done.stdout.count("::error::Dock setup: " + reason), 4 - len(applied), done.stdout)
        words = {"0": "false", "1": "true"}
        self.assertEqual(done.contracts, [["tests/contract.py", f"dock-{words[hide]}-{words[zoom]}.log", "dock"]
                                          for hide, zoom in applied])

    def test_tabs_step_passes_when_the_dock_restarts(self):
        done = self.tabs()
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(done.runs, [["test-windows", "bottom", "0", "0", "1", "64", "always"]])

    def test_tabs_step_fails_when_a_setting_is_written_back(self):
        self.assert_tabs_rejected(self.tabs(WRITEBACK="com.apple.dock.minimize-to-application"),
                                  "expected minimize-to-application=1, found 0")
        self.assert_tabs_rejected(self.tabs(WRITEBACK="-g.AppleWindowTabbingMode"), "tabs are not preferred")

    def test_a_setting_that_cannot_be_read_is_rejected(self):
        self.assert_tabs_rejected(self.tabs(UNREADABLE="AppleWindowTabbingMode"), "tabs are not preferred")
        self.assert_tabs_rejected(self.tabs(UNREADABLE="minimize-to-application"),
                                  "expected minimize-to-application=1, found nothing")

    def test_a_slow_restart_is_waited_for(self):
        self.assertEqual(self.tabs(LATE="39").returncode, 0)
        self.assert_tabs_rejected(self.tabs(LATE="40"), "the Dock did not restart")

    def test_an_unproven_restart_is_rejected(self):
        cases = [({"STUCK": "all"}, "the Dock did not restart"),
                 ({"SCRIPT": "1"}, "the Dock did not restart"),
                 # Two Docks, before and after.
                 ({"PIDS": r"100\n101", "KILL": "1"}, "expected one running Dock"),
                 # Nobody knows which Dock ran before.
                 ({"LOST": "2", "KILL": "1", "STUCK": "all"}, "expected one running Dock"),
                 ({"LOST": "1", "STUCK": "all"}, "expected one running Dock"),
                 ({"KILL": "1"}, "could not quit the Dock"),
                 ({"BROKEN_SLEEP": "0.8"}, "could not wait"),
                 ({"BROKEN_SLEEP": "0.15", "STUCK": "all"}, "could not wait")]
        for faults, reason in cases:
            with self.subTest(**faults):
                self.assert_tabs_rejected(self.tabs(**faults), reason)
                if "LOST" not in faults:
                    self.assert_matrix(self.matrix(**faults), "left", [], 1, reason)

    def test_matrix_passes_when_the_dock_restarts(self):
        for edge in ("bottom", "left", "right"):
            with self.subTest(edge):
                done = self.matrix(edge)
                self.assert_matrix(done, edge, CONFIGURATIONS, 0)
                self.assertTrue(done.tile)

    def test_one_bad_configuration_does_not_stop_the_others(self):
        done = self.matrix(STUCK="2")
        self.assert_matrix(done, "left", [pair for pair in CONFIGURATIONS if pair != ("0", "1")], 1)
        # The report names the configuration that failed, not the last one. GitHub shows ::error:: as ##[error].
        log = (done.stdout + "::error::Process completed with exit code 1.\n").replace("::error::", "##[error]")
        job = {"steps": [{"number": 9, "name": MATRIX, "conclusion": "failure"}]}
        self.assertEqual(ci.diagnosis(job, log.splitlines())[1], "== auto-hide false, magnification true")

    def test_matrix_fails_when_a_setting_is_written_back(self):
        for key, applied, reason in (("autohide", [("0", "0"), ("0", "1")], "expected autohide=1, found 0"),
                                     ("magnification", [("0", "0"), ("1", "0")], "expected magnification=1, found 0"),
                                     ("orientation", [], "expected orientation=left, found bottom"),
                                     ("largesize", [], "expected largesize=128, found 64")):
            with self.subTest(key):
                self.assert_matrix(self.matrix(WRITEBACK="com.apple.dock." + key), "left", applied, 1, reason)

    def test_matrix_fails_when_a_run_or_its_coverage_fails(self):
        for fault in ("MAKE", "CONTRACT"):
            with self.subTest(fault):
                done = self.matrix(**{fault: "1"})
                self.assertEqual((done.returncode, len(done.runs)), (1, 4), done.stderr)
                self.assertEqual(len(done.contracts), 0 if fault == "MAKE" else 4)

    def test_the_dock_steps_run_in_their_jobs(self):
        text = (WORKFLOWS / "graphical.yml").read_text()
        # Without this shell a failing `make ... | tee` passes.
        self.assertIn("    defaults:\n      run:\n", text)
        self.assertIn("\n        shell: bash\n    steps:\n", text)
        self.assertEqual(text.count("shell:"), 1)
        # No other step may change what the tested ones set up.
        blocks = re.split(r"(?m)^(?=      - )", text)
        self.assertEqual([next((n for n in (TABS, "Test with Stage Manager", MATRIX) if f"name: {n}\n" in block), block)
                          for block in blocks if re.search(r"\bdefaults\s+[a-z]|killall|restart-dock", block)],
                         [TABS, "Test with Stage Manager", MATRIX])
        self.assertNotRegex(text, r"continue-on-error|if: false|make .*\|\| *true|contract\.py .*\|\| *true")
        self.assertNotRegex(text, r"(?m)^    if:")
        for name, condition, commands in STEPS:
            with self.subTest(name):
                self.assertIn(f"      - name: {name}\n        if: {condition}\n        run: |\n", text)
                script = step_script("graphical.yml", name)
                self.assertEqual([line for line in script.splitlines() if re.match("make |python3 |grep ", line)], commands)
        self.assertIn(f"      - name: {MATRIX}\n        if: startsWith(matrix.check, 'dock-')\n", text)
        self.assertIn("        check: [gui, spaces, dock-bottom, dock-left, dock-right]\n", text)

    def test_a_script_cannot_reach_a_real_program(self):
        for line in ("/usr/bin/defaults read x", "x=$(/usr/bin/pgrep Dock)", "PATH=/usr/bin killall Dock",
                     "command killall Dock", 'open "/Applications/Notes.app"', "sudo killall Dock",
                     "/private/tmp/tool", "x=$(/tmp/tool)", "/dev/null.bak", "/dev/null-suffix", "/dev/null/extra",
                     "//usr/bin/killall Dock", "../../usr/bin/killall Dock"):
            with self.subTest(line), self.assertRaises(AssertionError):
                checked("step", line + "\n")
        for line in ("pgrep Dock >/dev/null 2>&1", "x=$(pgrep Dock 2>/dev/null)", "pgrep Dock >/dev/null; true"):
            with self.subTest(line):
                checked("step", line + "\n")

    def test_the_stand_ins_accept_only_what_the_steps_use(self):
        dock = "defaults write com.apple.dock "
        accepted = (dock + "largesize -float 128", dock + "autohide -bool false", dock + "orientation left",
                    dock + 'persistent-others -array-add "$TILE"', "defaults write -g AppleWindowTabbingMode always",
                    "killall Dock", "sleep 1", "mktemp -d /tmp/siphon-stack.XXXXXX")
        refused = ("killall", "killall Dock Finder", "killall -9 Dock", "killall Finder",
                   dock + "largesize 128", dock + "largesize -int 128", dock + "largesize -float 128 1",
                   dock + "autohide true", dock + "autohide -bool", dock + "autohide -bool maybe", dock + "autohide -float 1",
                   dock + "magnification 1", dock + "minimize-to-application true", dock + "orientation -bool true",
                   dock + "orientation", dock + "orientation left right", dock + "tilesize -float 64",
                   dock + 'persistent-others -array "$TILE"', dock + "persistent-others -array-add tile",
                   dock + 'persistent-others -array-add "$TILE" "$TILE"', "defaults write -g AppleWindowTabbingMode -bool true",
                   "defaults write -g autohide -bool true", "defaults delete com.apple.dock autohide",
                   "defaults read com.apple.dock", "defaults read com.apple.dock autohide extra")
        for line, status in [(line, 0) for line in accepted] + [(line, 64) for line in refused]:
            with self.subTest(line), tempfile.TemporaryDirectory() as folder:
                for file in ("kills", "pid"):
                    (Path(folder) / file).write_text("0\n")
                done = sp.run(["/bin/bash", "-c", FAKES + line], capture_output=True, text=True, timeout=10,
                              env={"PATH": "/bin", "STATE": folder, "TILE": "a tile", "KILL": "0", "BROKEN_SLEEP": "",
                                   "WRITEBACK": "", "STUCK": "", "UNREADABLE": ""})
                self.assertEqual(done.returncode, status, done.stderr)

    def docs_only(self, *changed):
        done = self.run_step("ci.yml", DOCS, EVENT="pull_request", PR_BASE="base", CHANGED="\n".join(changed))
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertIn(done.outputs, ([], ["docs_only=true"]))
        return bool(done.outputs)

    def test_markdown_changes_are_docs_only(self):
        self.assertTrue(self.docs_only("README.md", "tests/README.md"))
        self.assertFalse(self.docs_only("src/main.blood"))

    def test_pull_request_template_is_not_docs_only(self):
        self.assertFalse(self.docs_only(".github/pull_request_template.md"))
        self.assertFalse(self.docs_only("README.md", ".github/pull_request_template.md"))


if __name__ == "__main__":
    unittest.main()
