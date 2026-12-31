import contextlib
import io
import subprocess
from pathlib import Path
import unittest
from unittest.mock import patch

import ci
from contract import CHECKS, JOBS, SPEC, names


def markers(suites):
    return [f"Live coverage {status}: {marker}" for marker in names(suites) for status in ["passed", "confirmed"]]


class Coverage(unittest.TestCase):
    def test_appkit_fixture_stays_in_native_guards(self):
        def commands(target):
            return subprocess.check_output(["make", "-n", target], text=True)
        self.assertNotIn("tests/harness/test_run.py", commands("test-portable"))
        self.assertIn("tests/harness/test_run.py", commands("test-guards"))

    def test_workflow_contract(self):
        regular = Path(".github/workflows/ci.yml").read_text()
        self.assertNotIn("macos-", regular)
        self.assertIn("run: make test-portable", regular)
        self.assertIn("  pull_request:", regular)
        for file in ("compatibility", "graphical"):
            workflow = Path(f".github/workflows/{file}.yml").read_text()
            self.assertEqual(workflow.split("\non:\n")[1].split("\n\n")[0], "  workflow_dispatch:")
            self.assertNotIn("  verify:", workflow)
            self.assertIn("os: [" + ", ".join(SPEC["systems"]) + "]", workflow)
        self.assertIn("check: [" + ", ".join(CHECKS) + "]", workflow)
        for steps in SPEC["steps"].values():
            for name in steps:
                self.assertIn("- name: " + name, workflow)
        self.assertEqual(len(JOBS), 10)
        self.assertNotIn("pull_request:", workflow)

    def test_dock_blocks_cannot_borrow_markers(self):
        lines = []
        for hide in ["false", "true"]:
            for zoom in ["false", "true"]:
                lines += [f"== auto-hide {hide}, magnification {zoom}", *markers(["dock"])]
        self.assertFalse(ci.coverage("dock-left", lines))
        self.assertTrue(ci.coverage("dock-left", lines[:-1]))
        self.assertTrue(ci.coverage("dock-left", lines[1:] + [lines[0]]))
        self.assertTrue(ci.coverage("dock-left", lines + [lines[-1]]))

    def test_skips_and_missing_markers(self):
        lines = markers(["spaces", "actions"])
        self.assertFalse(ci.coverage("spaces", lines))
        for skip in ("Live coverage skipped: preview actions (denied)", "  skip cases=1", "ok listed=1 skipped=1"):
            self.assertTrue(ci.coverage("spaces", lines + [skip]))
        self.assertTrue(ci.coverage("spaces", lines[:-1]))

    def test_diagnosis_stops_at_first_failure(self):
        job = {"steps": [{"number": 4, "name": "Dock", "conclusion": "failure"}]}
        detail = ci.diagnosis(job, ["== auto-hide true, magnification false", "Transition t=1 waiting",
                                    "Transition t=2 /private/title", "make: *** Error", "== auto-hide true, magnification true",
                                    "Transition t=3 wrong case"])
        self.assertEqual(detail, ["first failed step 4 Dock", "== auto-hide true, magnification false", "Transition t=1 waiting"])


class Landing(unittest.TestCase):
    def test_branch_restrictions_override_repo_defaults(self):
        repo = dict(allow_squash_merge=True, allow_merge_commit=True, allow_rebase_merge=True)
        rule = dict(type="pull_request", parameters={"allowed_merge_methods": ["squash"]})
        self.assertEqual(ci.merge_methods(repo, [rule]), ["squash"])
        with self.assertRaises(SystemExit):
            ci.merge_methods(dict(allow_merge_commit=True), [rule])

    def test_stale_heads_and_stacked_bases_stop_landing(self):
        pr = dict(state="open", head=dict(sha="a", ref="topic"), base=dict(ref="parent", sha="b"),
                  stack=dict(number=2, position=2, size=2, base=dict(ref="main")))
        with patch.object(ci, "repository", return_value=pr), self.assertRaisesRegex(SystemExit, "matching"):
            ci.preflight("1", "stale", "topic")
        repo = dict(default_branch="main", allow_squash_merge=True)
        with patch.object(ci, "repository", side_effect=[pr, repo, []]) as read, contextlib.redirect_stdout(io.StringIO()):
            with self.assertRaisesRegex(SystemExit, "Dependent"):
                ci.preflight("1", "a", "topic")
            read.assert_called_with("/rules/branches/main")

    def test_focus_loss_and_preflight_evidence(self):
        job = {"steps": [{"number": 8, "name": "Spaces", "conclusion": "failure"}]}
        lines = ["  746.0 ms Step.Key front=5226 frozen=false", "  817.0 ms done front=352 frozen=false"]
        detail = ci.diagnosis(job, lines + [f"Transition t={i} later" for i in range(30)])
        self.assertIn(lines[0].strip(), detail)
        self.assertIn(lines[1].strip(), detail)
        self.assertLessEqual(len(detail), 26)
        skipped = ["Live coverage skipped: frames (Screen Recording permission is missing)"]
        self.assertIn("preflight returned false", ci.diagnosis(job, skipped)[-1])


class Results(unittest.TestCase):
    def setUp(self):
        self.run_data = dict(id=1, head_sha="a", conclusion="success", html_url="url", run_attempt=1, run_number=1)
        self.jobs = [dict(name=n, head_sha="a", conclusion="success") for n in ("changes", *ci.BUILDS, "verify")]
        self.output = io.StringIO()
        capture = contextlib.redirect_stdout(self.output)
        capture.__enter__()
        self.addCleanup(capture.__exit__, None, None, None)

    def assess(self):
        with patch.object(ci, "api", return_value={"jobs": self.jobs}):
            return ci.assess(self.run_data, False, False)

    def test_missing_pending_failed_skipped_mismatch(self):
        self.assertEqual(self.assess(), (True, False))
        for state in (None, "failure", "skipped"):
            self.jobs[1]["conclusion"] = state
            self.assertFalse(self.assess()[0])
        self.jobs[1].update(conclusion="success", head_sha="b")
        self.assertFalse(self.assess()[0])
        self.jobs.pop(1)
        self.assertFalse(self.assess()[0])

    def test_portable_checks_need_no_macos_jobs(self):
        self.jobs[1:-1] = [dict(name="build", head_sha="a", conclusion="success")]
        self.assertEqual(self.assess(), (True, False))
        self.jobs[1]["conclusion"] = "failure"
        self.assertFalse(self.assess()[0])

    def test_docs_need_verify(self):
        for build in self.jobs[1:-1]:
            build["conclusion"] = "skipped"
        self.assertEqual(self.assess(), (True, True))
        self.jobs.pop()
        self.assertFalse(self.assess()[0])

    def test_retry_and_different_sha(self):
        self.run_data["run_attempt"] = 2
        runs = {"workflow_runs": [self.run_data]}
        with patch.object(ci, "api", return_value=runs):
            self.assertFalse(ci.report("ci", "b", "topic", False)[0])
        with patch.object(ci, "api", side_effect=[runs, {"conclusion": "failure"}, {"jobs": self.jobs}]):
            self.assertTrue(ci.report("ci", "a", "topic", False)[0])
        self.assertIn("different commit", self.output.getvalue())
        self.assertIn("passed after retry", self.output.getvalue())


if __name__ == "__main__":
    unittest.main()
