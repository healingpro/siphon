import contextlib
import io
from pathlib import Path
import unittest
from unittest.mock import patch

import ci
from contract import CHECKS, JOBS, SPEC, names


def markers(suites):
    return [f"Live coverage {status}: {marker}" for marker in names(suites) for status in ["passed", "confirmed"]]


class Coverage(unittest.TestCase):
    def test_workflow_contract(self):
        for file in ("ci", "graphical"):
            workflow = Path(f".github/workflows/{file}.yml").read_text()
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
