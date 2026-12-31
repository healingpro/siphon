"""A renamed or new desktop test must not silently drop out of every -k selector."""
from pathlib import Path
import re
import tempfile
import unittest

# guards.sh selects desktop tests expecting skips, so it never counts as running them.
NO_RUN = "tests/guards.sh"


def sources(root):
    paths = [root / "Makefile", root / NO_RUN, root / "tests/harness/run.py",
             *root.glob(".github/workflows/*.yml"),
             *(p for folder in ("src", "objc", "tests") for p in root.glob(folder + "/**/*.blood"))]
    return {p.relative_to(root).as_posix(): p.read_text() for p in paths}


def command(line):
    """The line without a comment, which starts at a # outside of quotes at the start of a word."""
    return re.match(r"""(?:[^'"#\\]|\\.|'[^']*'|"(?:[^"\\]|\\.)*"|(?<=\S)#)*""", line)[0]


def errors(files):
    tests, selected, found = {}, set(), []
    for path, text in files.items():
        if path.endswith(".blood"):
            parts = re.split(r'^test "([^"\n]+)"', text, flags=re.M)
            for name, body in zip(parts[1::2], parts[2::2]):
                # A desktop test skips without its environment.
                tests[name], _, helpers = body.partition("\n}")
                tests[name] = "std.test.skip" in tests[name]
                parts[0] += helpers
            if "std.test.skip" in parts[0]:
                found.append(f"{path}: call std.test.skip in the test itself, so that this guard sees it")
    for path, text in files.items():
        for line in map(command, text.replace("\\\n", " ").splitlines()):
            # guards.sh also passes -k to a fake blood on a temporary PATH.
            if 'PATH="$dir' in line or not re.search(r"native\.sh|\$\(GUI_TEST\)|blood test", line):
                continue
            for groups in re.findall(r"""(?<!\S)["']?-k(?:["']?,\s*|=|\s+)(?:'([^']*)'|"([^"]*)"|([^\s'",;]+))""", line):
                k = "".join(groups)
                # Blood matches part of "siphon.<name>" ignoring case; --exact keeps case.
                # It ignores a dead -k beside a live one, so check each separately.
                names = {n for n in tests if (k in (n, "siphon." + n) if "--exact" in line
                                              else k.lower() in ("siphon." + n).lower())}
                if not names:
                    found.append(f"{path}: -k {k!r} matches no test")
                if path != NO_RUN:
                    selected |= names
    return found + [f"no command selects desktop test {n!r}" for n, desktop in tests.items()
                    if desktop and n not in selected]


class SelectorTest(unittest.TestCase):
    def setUp(self):
        self.files = sources(Path(__file__).resolve().parents[1])

    def mutate(self, path, old, new):
        self.assertIn(old, self.files[path])
        return errors({**self.files, path: self.files[path].replace(old, new, 1)})

    def test_repository(self):
        self.assertEqual(errors(self.files), [])

    def test_renamed_test(self):
        # Its old selector still matches other tests, so only the orphan check can notice.
        self.assertEqual(self.mutate("tests/gui_tests.blood", "AppKit panels route", "AppKit sheets route"),
                         ["no command selects desktop test 'AppKit sheets route clicks and clean up every Dock edge'"])

    def test_dead_selector(self):
        for new in ("-k 'Space guard:'", "-k 'Spaces guard:' -k 'Space guard:'"):
            self.assertEqual(self.mutate("Makefile", "-k 'Spaces guard:'", new),
                             ["Makefile: -k 'Space guard:' matches no test"])

    def test_commented_command(self):
        self.assertEqual(self.mutate("Makefile", "\tSIPHON_TOUCH=first", "\t# SIPHON_TOUCH=first"),
                         ["no command selects desktop test "
                          "'live simulated trackpad contacts switch windows through the session tap'"])

        self.assertEqual(self.mutate("Makefile", "-k 'live Command-Tab'", "-k 'live Dock previews' # -k 'live Command-Tab'"),
                         ["no command selects desktop test "
                          "'live Command-Tab previews follow the selected app and dismiss on Escape'"])

    def test_tab_before_the_name(self):
        for blank in ("\t", " \t "):
            self.assertEqual(self.mutate("Makefile", "-k 'Spaces guard:'", f"-k 'Spaces guard:' -k{blank}'Space guard:'"),
                             ["Makefile: -k 'Space guard:' matches no test"])

    def test_nested_test_file(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            for path, text in self.files.items():
                (root / path).parent.mkdir(parents=True, exist_ok=True)
                (root / path).write_text(text)
            nested = root / "tests/nested/orphan_tests.blood"
            nested.parent.mkdir()
            nested.write_text('test "orphan" {\n    std.test.skip("gate")\n}\n')
            self.assertEqual(errors(sources(root)), ["no command selects desktop test 'orphan'"])

    def test_case_is_ignored(self):
        self.assertEqual(self.mutate("Makefile", "'live Command-Tab'", "'LIVE command-tab'"), [])

    def test_unselected_new_test(self):
        path, name = "tests/gui_tests.blood", "new desktop check"
        for body, expected in (('std.test.skip("gate")', [f"no command selects desktop test {name!r}"]), ("assert true", [])):
            added = f'\ntest "{name}" {{\n    {body}\n}}\n'
            self.assertEqual(errors({**self.files, path: self.files[path] + added}), expected)

    def test_hidden_skip(self):
        path = "tests/gui_tests.blood"
        helper = '\npriv fn gate() {\n    std.test.skip("gate")\n}\n'
        for text in (helper + self.files[path], self.files[path] + helper):
            self.assertEqual(errors({**self.files, path: text}),
                             [f"{path}: call std.test.skip in the test itself, so that this guard sees it"])


if __name__ == "__main__":
    unittest.main()
