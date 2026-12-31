"""A renamed or new desktop test must not silently drop out of every -k selector."""
from pathlib import Path
import ast
import re
import shlex
import tempfile
import unittest

# guards.sh selects desktop tests expecting skips, so it never counts as running them.
NO_RUN = "tests/guards.sh"


def sources(root):
    paths = [root / "Makefile", root / "tests/harness/run.py", *root.glob("tests/**/*.sh"),
             *root.glob(".github/**/*.yml"), *root.glob(".github/**/*.yaml"),
             *(p for folder in ("src", "objc", "tests") for p in root.glob(folder + "/**/*.blood"))]
    return {p.relative_to(root).as_posix(): p.read_text() for p in paths}


def command(line):
    """The line without a comment, which starts at a # outside of quotes at the start of a word."""
    return re.match(r"""(?:[^'"#\\]|\\.|'[^']*'|"(?:[^"\\]|\\.)*"|(?<=\S)#)*""", line)[0]


def runs(line):
    """The arguments of each native test run that this line of a script starts itself."""
    lexer = shlex.shlex(re.sub(r"^\s*(- )?(run: )?[@+-]*", "", line), posix=True, punctuation_chars=";&|")
    lexer.whitespace_split, lexer.commenters = True, ""
    try:
        words = list(lexer)
    except ValueError:  # Part of a longer quoted text.
        return []
    found, start = [], True
    for i, word in enumerate(words):
        if re.fullmatch("[;&|]+", word):
            start = True
        elif start and (word in ("tests/native.sh", "$(GUI_TEST)") or words[i:i + 2] == ["blood", "test"]):
            end = next((j for j in range(i, len(words)) if re.fullmatch("[;&|]+", words[j])), len(words))
            found.append(words[i:end])
            start = False
        elif not re.match(r"\w+=", word) and word not in ("(", "{", "!", "if", "then", "else", "do", "reject"):
            start = False
    return found


def python_runs(text):
    """The lists that a Python script assigns as the command of a native test run."""
    lists = [node.value for node in ast.walk(ast.parse(text)) if isinstance(node, ast.Assign) and isinstance(node.value, ast.List)]
    words = [[item.value if isinstance(item, ast.Constant) else None for item in found.elts] for found in lists]
    return [found for found in words if found[:1] == ["tests/native.sh"]]


def commands(path, text):
    """Each run as its arguments, or as the text this guard can't read. There is one way to write a run,
    because a guard that guesses what other lines do would count some that never run."""
    if path.endswith(".py"):
        found = python_runs(text)
        return found + ["native.sh"] * (sum("native.sh" in str(node.value) for node in ast.walk(ast.parse(text))
                                            if isinstance(node, ast.Constant)) - len(found))
    result = []
    for line in map(command, text.replace("\\\n", " ").splitlines()):
        # guards.sh also passes -k to a fake blood on a temporary PATH.
        if 'PATH="$dir' in line:
            continue
        found = runs(line)
        result += found
        if re.search(r"native\.sh|GUI_TEST|\bblood\b.*\btest\b", line):
            selectors = len(re.findall(r"""(?<![^\s'"])-k(?![\w-])""", line))
            if selectors != sum(word == "-k" for run in found for word in run) or "--list" in line:
                result.append(line.strip())
    return result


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
        if path.endswith(".blood"):
            continue
        if path == "Makefile":
            if re.findall(r"(?m)^.*GUI_TEST\s*[:+?]*=.*$", text) != ["GUI_TEST = tests/native.sh"]:
                found.append(f"{path}: GUI_TEST has to be tests/native.sh")
            text = text.replace("$(APP_TEST)", re.search(r"(?m)^APP_TEST = (.*)$", text)[1])
        for arguments in commands(path, text):
            if isinstance(arguments, str):
                found.append(f"{path}: this guard can't read {arguments!r}")
                continue
            for k in [after for word, after in zip(arguments, arguments[1:] + [""]) if word == "-k"]:
                # Blood matches part of "siphon.<name>" ignoring case; --exact keeps case.
                # It ignores a dead -k beside a live one, so check each separately.
                names = {n for n in tests if k and (k in (n, "siphon." + n) if "--exact" in arguments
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

    def test_only_a_command_that_runs_counts(self):
        orphan = "no command selects desktop test 'live Command-Tab previews follow the selected app and dismiss on Escape'"
        real = "SIPHON_NATIVE=first $(GUI_TEST) -k 'live Command-Tab'"
        self.assertEqual(self.mutate("Makefile", real, "# " + real), [orphan])
        for printed in ("echo " + real, "SIPHON_NATIVE=first echo $(GUI_TEST) -k 'live Command-Tab'", f'echo "; {real}"',
                        "true || echo " + real, "printf '%s' " + real, "env " + real, "./tests/native.sh -k 'live Command-Tab'",
                        real + " --list", "$(GUI_TEST) '-k=live Command-Tab'"):
            with self.subTest(printed):
                found = self.mutate("Makefile", real, printed)
                self.assertTrue(any(error.startswith("Makefile: this guard can't read") for error in found), found)
        for run in ("@" + real, "cd . && " + real, "if ! " + real + "; then exit 1; fi"):
            with self.subTest(run):
                self.assertEqual(self.mutate("Makefile", real, run), [])
        self.assertEqual(self.mutate("Makefile", real, "$(GUI_TEST) -k"), ["Makefile: -k '' matches no test", orphan])

    def test_the_runner_runs(self):
        for runner in ("echo tests/native.sh", "true tests/native.sh", ""):
            self.assertEqual(self.mutate("Makefile", "GUI_TEST = tests/native.sh", "GUI_TEST = " + runner),
                             ["Makefile: GUI_TEST has to be tests/native.sh"])
        self.assertEqual(self.mutate("Makefile", "\ntest-denied: app\n", "\ntest-denied: GUI_TEST = echo\ntest-denied: app\n"),
                         ["Makefile: GUI_TEST has to be tests/native.sh"])
        self.assertTrue(self.mutate("Makefile", " && SIPHON_BUNDLE=", " && echo SIPHON_BUNDLE=")[0].startswith("Makefile: this guard can't read"))

    def test_the_harness_command(self):
        path, real = "tests/harness/run.py", 'command = ["tests/native.sh", "-k", "live Dock click"]'
        self.assertIn(real, self.files[path])
        name = next(error for error in self.mutate(path, real, "command = []"))
        self.assertTrue(name.startswith("no command selects desktop test 'live Dock click"), name)
        self.assertEqual(self.mutate(path, real, 'command = []  # ["tests/native.sh", "-k", "live Dock click"]'), [name])
        self.assertEqual(self.mutate(path, real, 'print(["tests/native.sh", "-k", "live Dock click"])'),
                         [f"{path}: this guard can't read 'native.sh'", name])
        self.assertEqual(self.mutate(path, real, "command = ['tests/native.sh',\n                       '-k', 'live Dock click']"), [])

    def test_a_blood_file_runs_no_command(self):
        path = "tests/gui_tests.blood"
        added = '\ntest "lonely" {\n    std.test.skip("gate")\n}\n// \nblood test -k \'lonely\'\n'
        self.assertEqual(errors({**self.files, path: self.files[path] + added}), ["no command selects desktop test 'lonely'"])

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
            # Workflows and scripts are found wherever they are.
            nested.unlink()
            for path, line in ((".github/workflows/new.yaml", "      - run: blood test -k 'gone'\n"),
                               ("tests/nested/new.sh", "blood test -k 'gone'\n")):
                (root / path).write_text(line)
                self.assertEqual(errors(sources(root)), [f"{path}: -k 'gone' matches no test"])
                (root / path).unlink()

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
