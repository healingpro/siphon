"""Coverage shared by local checks, workflow steps and the GitHub reporter."""
import itertools
import json
from pathlib import Path
import subprocess
import sys

SPEC = json.loads(Path(__file__).with_name("coverage.json").read_text())
MARKERS = SPEC["markers"]
CASES = list(itertools.product(SPEC["edges"], (False, True), (False, True)))
CHECKS = ["gui", "spaces", *["dock-" + edge for edge in SPEC["edges"]]]
JOBS = {f"graphical ({os}, {check})": check for os in SPEC["systems"] for check in CHECKS}
BUILDS = [f"build ({os})" for os in SPEC["systems"]]


def names(suites):
    return [marker for suite in suites for marker in MARKERS[suite]]


if __name__ == "__main__":
    subprocess.run(["tests/require-live.sh", sys.argv[1], *names(sys.argv[2:])], check=True)
