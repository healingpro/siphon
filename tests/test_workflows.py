"""Run the real `run:` text of workflow steps against fake commands. Never touches the desktop."""
import os
from pathlib import Path
import re
import subprocess as sp
import tempfile
import textwrap
import unittest

WORKFLOWS = Path(__file__).resolve().parent.parent / ".github" / "workflows"
TABS = "Test with tabs preferred and windows minimizing into their app icon"
MATRIX = "Test the Dock with and without auto-hide and magnification"
DOCS = "Check for documentation-only changes"
CONFIGURATIONS = [("0", "0"), ("0", "1"), ("1", "0"), ("1", "1")]

FAKES = {
    "defaults": r'''
verb=$1 domain=$2 key=$3
shift 3
case $verb in
write)
    case $1 in
    -array-add) exit 0 ;;
    -bool) if [ "$2" = true ]; then value=1; else value=0; fi ;;
    -float) value=$2 ;;
    *) value=$1 ;;
    esac
    echo "$value" >"$STATE/$domain.$key" ;;
read) cat "$STATE/$domain.$key" ;;
*) exit 64 ;;
esac
''',
    # WRITEBACK names settings the old Dock saves over while quitting.
    # STUCK lists the restarts (1, 2, ... or "all") after which the old Dock stays.
    "killall": r'''
[ "$1" = Dock ] || exit 64
count=$(($(cat "$STATE/kills") + 1))
echo "$count" >"$STATE/kills"
for key in $WRITEBACK; do cp "$STATE/loaded.$key" "$STATE/com.apple.dock.$key"; done
case " $STUCK " in *" all "* | *" $count "*) exit 0 ;; esac
echo $(($(cat "$STATE/pid") + 1)) >"$STATE/pid"
for key in $WRITEBACK; do cp "$STATE/com.apple.dock.$key" "$STATE/loaded.$key"; done
''',
    "pgrep": 'cat "$STATE/pid"\n',
    "osascript": "exit 0\n",
    "sleep": "exit 0\n",
    "screencapture": "exit 0\n",
    "python3": "exit 0\n",
    "mktemp": 'mkdir "$STATE/folder" && echo "$STATE/folder"\n',
    "make": r'''
dock=$STATE/com.apple.dock
echo "$* $(cat "$dock.orientation") $(cat "$dock.autohide") $(cat "$dock.magnification") $(cat "$dock.minimize-to-application")" >>"$STATE/runs"
''',
    # Answers `cat-file` and `diff --quiet` for the paths in CHANGED, one per line.
    # Like Git without pathspec magic, `*` also matches `/`.
    "git": r'''
case $1 in
cat-file) exit 0 ;;
diff) ;;
*) exit 64 ;;
esac
while [ $# -gt 0 ] && [ "$1" != -- ]; do shift; done
[ $# -gt 0 ] || exit 64
shift
set -f
for path in $CHANGED; do
    included=0 excluded=0
    for spec; do
        case $spec in
        ':!'*) pattern=${spec#??}
            case $path in $pattern | $pattern/*) excluded=1 ;; esac ;;
        .) included=1 ;;
        *) case $path in $spec | $spec/*) included=1 ;; esac ;;
        esac
    done
    if [ $included = 1 ] && [ $excluded = 0 ]; then exit 1; fi
done
exit 0
''',
}


def step_script(workflow, name):
    """The `run: |` block of the one step called `name`, as GitHub would hand it to the shell."""
    lines = (WORKFLOWS / workflow).read_text().splitlines()
    starts = [i for i, line in enumerate(lines) if re.match(r" {6}- ", line)]
    blocks = [lines[a:b] for a, b in zip(starts, starts[1:] + [len(lines)])]
    title = re.compile(r" {6}(- | {2})name: " + re.escape(name) + r"\s*$")
    found = [block for block in blocks if any(title.match(line) for line in block)]
    if len(found) != 1:
        raise AssertionError(f"{workflow}: expected one step named {name!r}, found {len(found)}. "
                             "If the step was renamed, update this test.")
    for i, line in enumerate(found[0]):
        key = re.match(r"( {6}(?:- | {2}))run: \|\s*$", line)
        if key:
            body = []
            for text in found[0][i + 1:]:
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
            state, fakes = root / "state", root / "bin"
            state.mkdir()
            fakes.mkdir()
            for command, body in FAKES.items():
                (fakes / command).write_text("#!/bin/sh\n" + body)
                (fakes / command).chmod(0o755)
            for key, value in {"orientation": "bottom", "autohide": "0", "magnification": "0",
                               "minimize-to-application": "0"}.items():
                (state / f"com.apple.dock.{key}").write_text(value + "\n")
                (state / f"loaded.{key}").write_text(value + "\n")
            (state / "kills").write_text("0\n")
            (state / "pid").write_text("100\n")
            (root / "step.sh").write_text(script)
            output = root / "output"
            output.touch()
            # Only the fakes and the base system: nothing inherited can reach the real Dock.
            environment = {"PATH": f"{fakes}:/usr/bin:/bin", "HOME": folder, "STATE": str(state),
                           "GITHUB_OUTPUT": str(output), "WRITEBACK": "", "STUCK": "", **env}
            # What GitHub runs for `shell: bash`.
            done = sp.run(["bash", "--noprofile", "--norc", "-eo", "pipefail", "step.sh"], cwd=root,
                          env=environment, capture_output=True, text=True, timeout=30)
            runs = state / "runs"
            done.runs = [line.split() for line in runs.read_text().splitlines()] if runs.exists() else []
            done.outputs = output.read_text().splitlines()
            return done

    def tabs(self, **env):
        return self.run_step("graphical.yml", TABS, **env)

    def matrix(self, edge="left", **env):
        return self.run_step("graphical.yml", MATRIX, CHECK="dock-" + edge, **env)

    def assert_tabs_rejected(self, done):
        self.assertNotEqual(done.returncode, 0, done.stderr)
        self.assertIn("The Dock preference was not applied", done.stderr)
        self.assertEqual(done.runs, [])

    def assert_matrix(self, done, edge, applied, status):
        """`applied` lists the (auto-hide, magnification) pairs that reached `make`."""
        self.assertEqual(done.returncode, status, done.stderr)
        self.assertEqual(done.stdout.count("== auto-hide "), 4, done.stdout + done.stderr)
        self.assertEqual(done.runs, [["test-dock", edge, hide, zoom, "0"] for hide, zoom in applied])
        self.assertEqual(done.stderr.count("Dock configuration not applied"), 4 - len(applied), done.stderr)

    def test_tabs_step_passes_when_the_dock_restarts(self):
        done = self.tabs()
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(done.runs, [["test-windows", "bottom", "0", "0", "1"]])

    def test_tabs_step_fails_when_the_dock_never_restarts(self):
        self.assert_tabs_rejected(self.tabs(STUCK="all"))

    def test_tabs_step_fails_when_the_old_dock_writes_back(self):
        self.assert_tabs_rejected(self.tabs(WRITEBACK="minimize-to-application"))

    def test_matrix_passes_when_the_dock_restarts(self):
        for edge in ("bottom", "left", "right"):
            with self.subTest(edge):
                self.assert_matrix(self.matrix(edge), edge, CONFIGURATIONS, 0)

    def test_matrix_fails_when_the_dock_never_restarts(self):
        done = self.matrix(STUCK="all")
        self.assert_matrix(done, "left", [], 1)
        self.assertEqual(done.stderr.count("The Dock did not restart"), 4, done.stderr)

    def test_one_bad_configuration_does_not_stop_the_others(self):
        self.assert_matrix(self.matrix(STUCK="2"), "left",
                           [pair for pair in CONFIGURATIONS if pair != ("0", "1")], 1)

    def test_matrix_fails_when_auto_hide_is_written_back(self):
        self.assert_matrix(self.matrix(WRITEBACK="autohide"), "left", [("0", "0"), ("0", "1")], 1)

    def test_matrix_fails_when_magnification_is_written_back(self):
        self.assert_matrix(self.matrix(WRITEBACK="magnification"), "left", [("0", "0"), ("1", "0")], 1)

    def test_matrix_fails_when_orientation_is_written_back(self):
        self.assert_matrix(self.matrix(WRITEBACK="orientation"), "left", [], 1)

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
