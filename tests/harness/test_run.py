"""Use real CFPreferences in a unique domain. Never restart the user's Dock."""
import contextlib
import os
from pathlib import Path
import signal
import subprocess
import tempfile
import unittest
from unittest.mock import Mock, patch
import uuid

import run


class Harness(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        work = tempfile.TemporaryDirectory()
        cls.addClassCleanup(work.cleanup)
        cls.folder = Path(work.name)
        run.SNAPSHOT = cls.folder / "restore.plist"
        run.DESKTOP = cls.folder / "desktop"
        run.DOMAIN = "local.siphon.tests." + uuid.uuid4().hex
        subprocess.run(["swiftc", "tests/harness/Desktop.swift", "-o", run.DESKTOP], check=True)
        cls.addClassCleanup(run.settings, {})

    def setUp(self):
        for sig in run.SIGNALS:
            self.addCleanup(signal.signal, sig, signal.signal(sig, run.interrupted))
        real = run.native

        def native(command, *args, **kwargs):
            if command in ("read", "write"):
                return real(command, *args, **kwargs)
            if command in ("session", "warp", "pointer"):
                return b"20 30"
            self.fail(command)

        for name, value in (("native", native), ("restart", lambda: None)):
            mock = patch.object(run, name, value)
            mock.start()
            self.addCleanup(mock.stop)

    def test_lock_stops_group_and_releases_input(self):
        calls = []

        def locked(command):
            calls.append(command)
            if command == "session":
                raise RuntimeError("locked")

        with patch.object(run, "native", locked):
            with self.assertRaisesRegex(RuntimeError, "locked"):
                run.execute(["sleep", "30"], self.folder / "log", (), None)
        self.assertEqual(calls, ["session", "release"])

    def test_click_fixtures_retired_before_dock_restart(self):
        active = set()

        def fixture(stack, work, index, *options):
            active.add(index)
            stack.callback(active.remove, index)
            return str(index), Mock(pid=index, **{"poll.return_value": None, "wait.return_value": -9})

        def observe(command, log, fixtures, recorder):
            if log.stem == "quit":
                self.assertEqual(active, {5, 6})
                self.assertEqual([p.pid for p in fixtures], [5])
                self.assertIn("SIPHON_QUIT_PID=6", command)
                (work / "cancelled").touch()
                return
            self.assertEqual(active, {1, 2})
            if log.stem == "click":
                self.assertIn("SIPHON_CLICK_FIXTURE=2", command)

        def matrix(state, folder, run_case):
            self.assertEqual(active, {3, 4})
            self.assertEqual(os.environ["SIPHON_FIXTURES"], "3,4")

        with contextlib.ExitStack() as stack:
            work = Path(stack.enter_context(tempfile.TemporaryDirectory()))
            stack.enter_context(patch.dict(os.environ))
            stack.enter_context(patch.multiple(run, fixture=fixture, execute=observe, matrix=matrix,
                                               native=lambda *args: b"1", MARKERS={}))
            run.suite("full", work, lambda message: None, {}, stack, work)
        self.assertFalse(active)

    def test_warp_returns_integral_coordinates(self):
        run.checkpoint({"pointer": ["801.109375", "808.46875"]})
        with patch.object(run, "native", return_value=b"802.0 808.0"):
            with self.assertRaisesRegex(RuntimeError, "Pointer"):
                run.restore()
        with patch.object(run, "native", return_value=b"801.0 808.0"):
            run.restore()
        self.assertFalse(run.SNAPSHOT.exists())

    def test_matrix(self):
        run.settings({})
        labels = set()
        with run.transaction() as state:
            run.matrix(state, self.folder, lambda name, label, **env: labels.add(label))
        self.assertEqual(len(labels), 12)
        self.assertEqual(len(run.MARKERS["dock"]), 4)
        run.verify({})

    def test_failure_and_signal(self):
        original = {"autohide": False, "largesize": 97.5, "persistent-others": [{"id": 1}]}
        for sig in (None, signal.SIGTERM):
            run.settings(original)
            with self.assertRaises(InterruptedError if sig else ValueError):
                with run.transaction() as state:
                    def fail(*args, **kwargs):
                        if sig:
                            os.kill(os.getpid(), sig)
                        raise ValueError()
                    run.matrix(state, self.folder, fail)
            run.verify(original)
            self.assertFalse(run.SNAPSHOT.exists())

    def test_restore_after_stack_reappears(self):
        # The terminating Dock can flush its old stack after our first write.
        original = {"autohide": False, "persistent-others": [{"id": 7}]}
        run.checkpoint({"dock": original, "stack": "file:///test/", "pointer": ["20", "30"]})
        tile = {"tile-data": {"file-data": {"_CFURLString": "file:///test/"}}}
        stale = {**original, "persistent-others": [{"id": 7}, tile]}
        attempts = []

        def flush():
            attempts.append(1)
            if len(attempts) == 1:
                run.settings(stale)

        with patch.object(run, "restart", flush):
            run.restore()
        self.assertEqual(len(attempts), 2)
        self.assertFalse(run.SNAPSHOT.exists())
        run.verify(original)

    def test_failed_verification_keeps_recovery(self):
        run.checkpoint({"dock": {"autohide": False}, "pointer": ["20", "30"]})
        with patch.object(run, "restart", lambda: run.settings({"autohide": 0})):
            with self.assertRaises(RuntimeError):
                run.restore()
        self.assertTrue(run.SNAPSHOT.exists())
        run.restore()
        run.verify({"autohide": False})


if __name__ == "__main__":
    unittest.main()
