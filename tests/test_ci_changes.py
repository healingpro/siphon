"""Run the real `run:` step of the `changes` job in a made-up repository with a fake curl."""
import json
import os
from pathlib import Path
import re
import subprocess as sp
import tempfile
import textwrap
import unittest

CIC_WORKFLOW = Path(__file__).resolve().parent.parent / ".github" / "workflows" / "ci.yml"
CIC_STEP = "Check for documentation-only changes"
CIC_MISSING = "f" * 40
CIC_SELF = 900
CIC_CURL = r'''#!/bin/sh
printf '%s\n' "$@" >>"$CIC_STATE/args"
cat "$CIC_STATE/body"
exit "$(cat "$CIC_STATE/status")"
'''


def cic_job(text, name):
    found = re.search(rf"^  {name}:\n((?:(?:    .*)?\n)+)", text, re.M)
    if not found:
        raise AssertionError(f"no job {name!r}")
    return found[1]


def cic_step():
    """The step's `env:` mapping, `run: |` script and shell, as written in ci.yml."""
    job = cic_job(CIC_WORKFLOW.read_text(), "changes")
    steps = [s for s in re.split(r"^(?=      - )", job, flags=re.M) if f"name: {CIC_STEP}\n" in s]
    if len(steps) != 1:
        raise AssertionError(f"expected one step named {CIC_STEP!r}")
    env = re.search(r"^        env:\n((?:          .*\n)+)", steps[0], re.M)[1]
    pairs = [line.strip().split(": ", 1) for line in env.splitlines() if not line.strip().startswith("#")]
    script = textwrap.dedent(steps[0].split("run: |\n", 1)[1])
    # Without `shell: bash`, GitHub leaves pipefail out.
    shell = ["bash", "--noprofile", "--norc", "-eo", "pipefail", "-c"] if "\n        shell: bash\n" in steps[0] else ["bash", "-e", "-c"]
    if "${{" in script:
        raise AssertionError("pass event values through env:, not into the script")
    return dict(pairs), script, shell


def cic_expand(value, context):
    """Enough of GitHub's expressions for this step: names joined by `||`."""
    found = re.fullmatch(r"\$\{\{ (.*) \}\}", value)
    if not found:
        return value
    for name in found[1].split(" || "):
        if context[name]:  # An unknown name is a KeyError, not a silent blank.
            return context[name]
    return ""


def cic_run(sha, number=1, event="push", branch="main", conclusion="success",
            status="completed"):
    return {"run_number": number, "head_sha": sha, "event": event, "head_branch": branch, "conclusion": conclusion,
            "status": status}


class CicChanges(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.folder = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.folder.cleanup)
        cls.root = Path(cls.folder.name)
        cls.repo = cls.root / "repo"
        cls.repo.mkdir()
        cls.git_env = {"PATH": "/usr/bin:/bin", "HOME": str(cls.root), "GIT_CONFIG_NOSYSTEM": "1",
                       "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@example.invalid",
                       "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@example.invalid"}
        cls.cic_git("init", "-q", "-b", "main")
        ci = ".github/workflows/ci.yml"
        real = CIC_WORKFLOW.read_text()
        cls.legacy = cls.cic_commit(None, {ci: "name: CI\n", "app.blood": "0"})
        cls.legacy_docs = cls.cic_commit(cls.legacy, {"README.md": "legacy"})
        cls.good = cls.cic_commit(cls.legacy, {ci: real, "app.blood": "1"})
        cls.good_docs = cls.cic_commit(cls.good, {"README.md": "docs"})
        cls.bad = cls.cic_commit(cls.good, {"app.blood": "broken"})
        cls.bad_docs = cls.cic_commit(cls.bad, {"README.md": "docs"})
        # Not ancestors of the commits above, as after a force push.
        cls.side_same = cls.cic_commit(cls.good, {"NOTES.md": "side"})
        cls.side_other = cls.cic_commit(cls.good, {"app.blood": "side"})

    @classmethod
    def cic_git(cls, *args):
        return sp.run(["git", *args], cwd=cls.repo, env=cls.git_env, check=True,
                      capture_output=True, text=True).stdout.strip()

    @classmethod
    def cic_commit(cls, parent, files):
        if parent:
            cls.cic_git("checkout", "-q", "--detach", parent)
        for name, text in files.items():
            (cls.repo / name).parent.mkdir(parents=True, exist_ok=True)
            (cls.repo / name).write_text(text)
        cls.cic_git("add", "-A")
        cls.cic_git("commit", "-qm", "c")
        return cls.cic_git("rev-parse", "HEAD")

    def cic_skips(self, head, runs=(), *, before=None, event="push", pr_base="", body=None, status=0):
        """The commit the step compared with if it skips the macOS builds, else None. The step itself must always succeed."""
        self.cic_git("checkout", "-q", "--detach", head)
        state = Path(tempfile.mkdtemp(dir=self.root))
        (state / "bin").mkdir()
        (state / "bin" / "curl").write_text(CIC_CURL)
        (state / "bin" / "curl").chmod(0o755)
        (state / "body").write_text(json.dumps({"workflow_runs": list(runs)}) if body is None else body)
        (state / "status").write_text(str(status))
        env, script, shell = cic_step()
        context = {"github.event_name": event, "github.token": "made-up-token",
                   "github.event.pull_request.base.sha": pr_base,
                   "github.event.before": "" if event != "push" else before or self.good}
        output = state / "output"
        output.touch()
        environment = dict(self.git_env, PATH=f"{state / 'bin'}:/usr/bin:/bin", CIC_STATE=str(state),
                           GITHUB_OUTPUT=str(output), GITHUB_API_URL="https://api.invalid",
                           GITHUB_REPOSITORY="o/r", GITHUB_RUN_NUMBER=str(CIC_SELF))
        environment.update({key: cic_expand(value, context) for key, value in env.items()})
        done = sp.run([*shell, script], cwd=self.repo, env=environment, capture_output=True, text=True, timeout=10)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.args = (state / "args").read_text().splitlines() if (state / "args").exists() else []
        written = output.read_text().splitlines()
        self.assertIn(written, ([], ["docs_only=true"]))
        if not written:
            return None
        # The log must show which commit made the builds unnecessary.
        compared = re.findall(r"^Comparing with ([0-9a-f]{40})$", done.stdout, re.M)
        self.assertEqual(len(compared), 1, done.stdout)
        return compared[0]

    def test_1_first_push_builds(self):
        self.assertFalse(self.cic_skips(self.good_docs, [cic_run(self.good)], before="0" * 40))

    def test_2_force_push(self):
        skips = self.cic_skips
        head = self.good_docs
        self.assertFalse(skips(head, [cic_run(CIC_MISSING)], before=CIC_MISSING))
        self.assertFalse(skips(head, [cic_run(self.side_other)]))
        # Not an ancestor, but its code is the same as HEAD's, so that code passed.
        self.assertEqual(skips(head, [cic_run(self.side_same)]), self.side_same)
        self.assertEqual(skips(head, [cic_run(CIC_MISSING, 2), cic_run(self.good)]), self.good)
        self.assertFalse(skips(self.bad_docs, [cic_run(CIC_MISSING, 2), cic_run(self.good)]))

    def test_3_no_passing_commit_builds(self):
        self.assertFalse(self.cic_skips(self.good_docs, []))
        self.assertFalse(self.cic_skips(self.good_docs, [cic_run(self.good, conclusion="failure"),
                                                         cic_run(self.good, conclusion="cancelled"),
                                                         cic_run(self.good, conclusion=None)]))

    def test_3_green_run_from_before_this_change_is_not_trusted(self):
        self.assertFalse(self.cic_skips(self.legacy_docs, [cic_run(self.legacy)], before=self.legacy))

    def test_4_bad_answers_build(self):
        run = cic_run(self.good)
        passing = json.dumps({"workflow_runs": [run]})
        nameless = {key: value for key, value in run.items() if key != "run_number"}
        answers = {"no answer": ("", 28), "partial answer": (passing, 28),
                   "HTTP error": ('{"message":"Not Found"}', 22), "empty": ("", 0),
                   "not JSON": ("<html>", 0), "truncated": (passing[:-3], 0),
                   "trailing junk": (passing + "}", 0), "empty object": ("{}", 0),
                   "wrong type": ('{"workflow_runs":7}', 0),
                   "not a commit id": (json.dumps({"workflow_runs": [cic_run("HEAD")]}), 0),
                   "a second line in the commit id": (json.dumps({"workflow_runs": [cic_run(self.good + "\nx")]}), 0),
                   "a line before the commit id": (json.dumps({"workflow_runs": [cic_run("x\n" + self.good)]}), 0),
                   "a line end in the commit id": (json.dumps({"workflow_runs": [cic_run(self.good + "\n")]}), 0),
                   "no run number": (json.dumps({"workflow_runs": [nameless]}), 0),
                   "one bad run after a good one": (json.dumps({"workflow_runs": [run, cic_run(None, 2)]}), 0),
                   **{f"run number {number}": (json.dumps({"workflow_runs": [cic_run(self.good, number)]}), 0)
                      for number in (0, -1, 1.5, "1", True)},
                   "one run number twice": (json.dumps({"workflow_runs": [run, cic_run(self.side_same)]}), 0),
                   "a lost byte": (passing.replace("success", "succ\0ess"), 0),
                   "junk after a lost byte": (passing + "\0junk", 0),
                   "runs by name": (json.dumps({"workflow_runs": {"CI": run}}), 0),
                   "two answers": (passing + passing, 0),
                   "still running": (json.dumps({"workflow_runs": [cic_run(self.good, status="in_progress")]}), 0)}
        for name, (body, status) in answers.items():
            with self.subTest(name):
                self.assertFalse(self.cic_skips(self.good_docs, body=body, status=status))

    def test_5_docs_push_after_failed_code_push_builds(self):
        runs = [cic_run(self.bad, 2, conclusion="failure"), cic_run(self.good)]
        self.assertFalse(self.cic_skips(self.bad_docs, runs, before=self.bad))
        runs[0]["conclusion"] = "cancelled"
        self.assertFalse(self.cic_skips(self.bad_docs, runs, before=self.bad))

    def test_5_the_newest_passing_run_counts_in_any_order(self):
        for runs in ([cic_run(self.good, 7), cic_run(self.side_other, 30)], [cic_run(self.side_other, 30), cic_run(self.good, 7)]):
            self.assertFalse(self.cic_skips(self.good_docs, runs))
            runs = [{**run, "run_number": 40 - run["run_number"]} for run in runs]
            self.assertEqual(self.cic_skips(self.good_docs, runs), self.good)

    def test_6_docs_push_after_passing_code_push_skips(self):
        for event in ("push", "workflow_dispatch"):
            with self.subTest(event):
                self.assertEqual(self.cic_skips(self.good_docs, [cic_run(self.good, event=event)]), self.good)
        self.assertIn("--fail", self.args)
        self.assertEqual(self.args[self.args.index("--max-time") + 1], "30")
        self.assertIn("Authorization: Bearer made-up-token", self.args)
        self.assertEqual(self.args[-1], "https://api.invalid/repos/o/r/actions/workflows/ci.yml/"
                                        "runs?branch=main&status=success&per_page=100")

    def test_pull_request_template_is_not_documentation(self):
        head = self.cic_commit(self.good, {".github/pull_request_template.md": "x"})
        self.assertFalse(self.cic_skips(head, [cic_run(self.good)]))

    def test_7_other_runs_do_not_count(self):
        others = {"itself": cic_run(self.bad, CIC_SELF),
                  "a later run, seen when all jobs run again": cic_run(self.bad_docs, CIC_SELF + 1),
                  "pull request from a fork's main": cic_run(self.bad, event="pull_request"),
                  "another branch": cic_run(self.bad, branch="topic")}
        for name, run in others.items():
            with self.subTest(name):
                self.assertFalse(self.cic_skips(self.bad_docs, [run], before=self.bad))

    def test_pull_request_keeps_its_base(self):
        self.assertEqual(self.cic_skips(self.bad_docs, event="pull_request", pr_base=self.bad), self.bad)
        self.assertEqual(self.args, [])
        self.assertFalse(self.cic_skips(self.bad_docs, event="pull_request", pr_base=self.good))
        self.assertFalse(self.cic_skips(self.bad_docs, event="pull_request", pr_base=CIC_MISSING))

    def test_workflow_dispatch_builds(self):
        self.assertFalse(self.cic_skips(self.good_docs, [cic_run(self.good)], event="workflow_dispatch"))
        self.assertEqual(self.args, [])

    def test_the_jobs_use_the_answer(self):
        text = CIC_WORKFLOW.read_text()
        self.assertIn("\n          fetch-depth: 0\n", cic_job(text, "changes"))
        self.assertIn("    outputs:\n      docs_only: ${{ steps.diff.outputs.docs_only }}\n", cic_job(text, "changes"))
        self.assertIn(f"      - id: diff\n        name: {CIC_STEP}\n", cic_job(text, "changes"))
        self.assertIn("    needs: changes\n    if: needs.changes.outputs.docs_only != 'true'\n", cic_job(text, "build"))
        self.assertIn("    needs: [changes, build]\n    if: always()\n", cic_job(text, "verify"))

    def test_verify_passes_only_for_proven_builds(self):
        job = cic_job(CIC_WORKFLOW.read_text(), "verify")
        script = textwrap.dedent(job.split("      - run: |\n", 1)[1])
        self.assertNotIn("- ", job.split("      - run: |\n", 1)[1])
        results = ("success", "failure", "cancelled", "skipped")
        for changes in results:
            for build in results:
                for docs in ("true", "", "false"):
                    context = {"needs.changes.result": changes, "needs.build.result": build,
                               "needs.changes.outputs.docs_only": docs}
                    text = re.sub(r"\$\{\{ (.*?) \}\}", lambda found: context[found[1]], script)
                    # What GitHub runs for a step without `shell:`.
                    done = sp.run(["bash", "-e", "-c", text], env={"PATH": "/usr/bin:/bin"}, timeout=10)
                    with self.subTest(changes=changes, build=build, docs=docs):
                        self.assertEqual(done.returncode == 0, changes == "success" and
                                         build == ("skipped" if docs == "true" else "success"))

    def test_only_this_job_may_read_actions(self):
        text = CIC_WORKFLOW.read_text()
        self.assertIn("    permissions:\n      actions: read\n      contents: read\n",
                      cic_job(text, "changes"))
        self.assertEqual(len(re.findall(r"^\s*actions:", text, re.M)), 1)


if __name__ == "__main__":
    unittest.main()
