"""Offline checks for the repository's PR template and graphical test idioms."""
import os
from pathlib import Path
import re
import sys


def pr_errors(title, body):
    if not re.fullmatch(r"[a-z][a-z0-9-]*(?:\([\w./-]+\))?!?: \S.*", title):
        yield "Use a conventional commit title"
    if re.search(r"<!--|\b(?:TODO|TBD)\b|<(?:insert|describe|screenshot|example)\b", body, re.I):
        yield "Replace template placeholders"
    sections = re.split(r"^## (.+?)\s*$", body, flags=re.M)
    content = dict(zip(sections[1::2], sections[2::2]))
    for heading, fields in (("Summary", []), ("Evidence", ["Before", "After"]),
                            ("Merge Danger", ["Door", "Blast Radius"])):
        section = content.get(heading, "")
        if not section.strip():
            yield f"Fill in {heading}"
        for field in fields:
            if not re.search(r"(?m)^[ \t-]*\*\*" + field + r":\*\*[ \t]+\S", section):
                yield f"Fill in {field}"
    evidence = content.get("Evidence", "")
    if re.search(r"graphical (?:CI|regression)[^\n]{0,80}\b(?:passed|green|verified|10/10)\b", body, re.I):
        if not re.search(r"https://github\.com/[\w.-]+/[\w.-]+/actions/runs/\d+", evidence):
            yield "Link the graphical run in Evidence"
        if not re.search(r"(?<![\w/])[0-9a-f]{7,40}\b", evidence):
            yield "Name the tested commit in Evidence"


def source_errors(source):
    # Only test entry points need skip semantics. Optional helpers can return.
    for test in re.findall(r'^test "[^"]+" \{.*?^\}', source, re.S | re.M):
        if re.search(r'Env\.var\("SIPHON_[A-Z_]+"\)[^{]*\{\s*return\s*\}', test):
            yield f"Silent environment gate in {test.splitlines()[0]}"
        if "Env.var(" in test and re.search(r'if \w+ == "skip"\s*\{\s*return\s*\}', test):
            yield f"Silent mode gate in {test.splitlines()[0]}"
    if re.search(r"\blist_windows\s*\(", source):
        yield "Use complete_windows for assertions or check read_windows completeness"


def self_test():
    title = "test: run widget checks"
    body = """## Summary
exercise fixtures
## Evidence
- **Before:** no check
- **After:** a checked fixture
## Merge Danger
**Door:** Two-way
**Blast Radius:** tests"""
    assert not list(pr_errors(title, body))
    assert list(pr_errors("Widget checks", body))
    assert list(pr_errors(title, Path(".github/pull_request_template.md").read_text()))
    for bad in ("After", "Summary", "Blast Radius"):
        assert list(pr_errors(title, body.replace(bad, "")))
    claim = body.replace("a checked fixture", "Graphical regression passed on abc1234")
    assert list(pr_errors(title, claim))
    assert not list(pr_errors(title, claim.replace("abc1234", "abc1234 https://github.com/example/project/actions/runs/123")))
    disabled = 'test "disabled" {\n if std.sys.Env.var("SIPHON_GUI") != .Some("first") { return }\n}'
    assert list(source_errors(disabled))
    assert list(source_errors("let n = list_windows(app, [], true, false).len()"))
    assert not list(source_errors(disabled.replace("return", 'std.test.skip("disabled")')))
    for path in Path("tests").glob("*.blood"):
        errors = list(source_errors(path.read_text()))
        if errors:
            sys.exit(f"{path}: {errors}")


if __name__ == "__main__":
    if sys.argv[1:] == ["--test"]:
        self_test()
    else:
        if not os.getenv("BODY_FILE"):
            sys.exit("Provide TITLE and BODY_FILE")
        errors = list(pr_errors(os.getenv("TITLE", ""), Path(os.environ["BODY_FILE"]).read_text()))
        if errors:
            sys.exit("\n".join(errors))
