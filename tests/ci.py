"""Dispatch and audit GitHub Actions runs for an exact commit. No local log files."""
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import json
import os
import re
import subprocess as sp
import sys
from urllib.parse import quote

from contract import BUILDS, CASES, JOBS, SPEC, names


def output(*args):
    return sp.check_output(args, text=True).strip()


def repository(path=""):
    return json.loads(output("gh", "api", "repos/{owner}/{repo}" + path))


def api(path):
    return repository("/actions/" + path)


def merge_methods(repo, rules):
    methods = {name for name, key in (("squash", "allow_squash_merge"),
                                       ("merge", "allow_merge_commit"),
                                       ("rebase", "allow_rebase_merge")) if repo.get(key)}
    for rule in rules:
        if rule["type"] == "pull_request":
            methods.intersection_update(rule["parameters"].get("allowed_merge_methods", methods))
        if rule["type"] == "required_linear_history":
            methods.discard("merge")
    if not methods:
        sys.exit("No common merge method. Check branch rules and repository settings.")
    return sorted(methods)


def preflight(number, sha, branch):
    if not re.fullmatch(r"[1-9][0-9]*", number):
        sys.exit("Supply PR=<number> for the intended pull request")
    pr = repository("/pulls/" + number)
    head, base = pr["head"], pr["base"]
    if pr["state"] != "open" or head["sha"] != sha or head["ref"] != branch:
        sys.exit("Expected an open PR matching BRANCH and SHA. Fetch and check the intended head.")
    repo = repository()
    stack = pr.get("stack")
    target = stack["base"]["ref"] if stack else base["ref"]
    rules = repository("/rules/branches/" + quote(target, safe=""))
    methods = merge_methods(repo, rules)
    print("Base", base["ref"], base["sha"], "allowed on", target, ", ".join(methods))
    if stack:
        print("Native stack", stack["number"], "position", stack["position"], "of", stack["size"],
              "requires a stack-aware merge")
    if base["ref"] != repo["default_branch"]:
        sys.exit("Dependent PR. Check its parent and intended landing branch before merging.")
    if pr["draft"] or pr["mergeable"] is not True:
        sys.exit("Draft, conflicting or mergeability unknown. Inspect the PR before merging.")
    if sp.run(["git", "cat-file", "-e", base["sha"] + "^{commit}"], stderr=sp.DEVNULL).returncode:
        sys.exit("Fetch the current base from origin first")
    tree = sp.run(["git", "merge-tree", "--write-tree", base["sha"], sha], capture_output=True, text=True)
    if tree.returncode:
        sys.exit("Local merge simulation failed. Inspect the base and head before landing.")
    print("Expected tree", tree.stdout.splitlines()[0])
    print("Check required CI and any separate graphical evidence before merging.")



def logs(job):
    # Download directly to memory. Never echo raw workflow output or signed URLs.
    raw = sp.check_output(["gh", "api", "--allow-escape-sequences",
                           f"repos/{{owner}}/{{repo}}/actions/jobs/{job['id']}/logs"])
    lines = raw.decode("utf-8-sig", "replace").splitlines()
    return [re.sub(r"^\d{4}-\S+Z ", "", line) for line in lines if "\x1b" not in line]


def coverage(check, lines):
    expected = {}
    if check.startswith("dock-"):
        for edge, hide, zoom in CASES:
            if check == "dock-" + edge:
                label = f"== auto-hide {hide}, magnification {zoom}".lower()
                expected[label] = names(["dock"])
    else:
        expected[check] = names(["gui", "switcher", "touch", "click", "quit"] if check == "gui" else ["spaces", "actions"])

    errors = []
    scope = check
    starts = Counter()
    confirmed = Counter()
    passed = Counter()
    stage = False
    for line in lines:
        if line.startswith("== auto-hide "):
            scope = line
            starts[scope] += 1
        if line.startswith("Live coverage confirmed: "):
            confirmed[scope, line.split(": ", 1)[1]] += 1
        if line.startswith("Live coverage passed: "):
            passed[scope, line.split(": ", 1)[1]] += 1
        if check == "gui" and line == "Stage Manager is on, so minimized and hidden checks were skipped":
            stage = True
            continue
        if stage and line in [f"Live coverage skipped: {m} (Stage Manager is on)" for m in names(["dock"]) if m.startswith("Dock frames,")]:
            continue
        if (line.startswith("Live coverage skipped:") or re.search(r"\b(were|was) skipped\b", line)
                or re.search(r"^ok listed=.* skipped=[1-9]", line) or line.lstrip().startswith("skip cases=")):
            errors.append(f"{scope} skipped")
    for label, markers in expected.items():
        if check.startswith("dock-") and starts[label] != 1:
            errors.append(f"{label} missing or repeated")
        for marker in markers:
            if confirmed[label, marker] != 1 or passed[label, marker] != 1:
                errors.append(f"{label} missing or repeated {marker}")
    if check == "gui" and not stage:
        errors.append("missing Stage Manager observation")
    return errors


def diagnosis(job, lines):
    failed = next((s for s in job["steps"] if s["conclusion"] in ("failure", "timed_out", "cancelled")), None)
    if not failed:
        return ["no failing step recorded"]
    result = [f"first failed step {failed['number']} {failed['name']}"]
    # Stop at the next step so later independent checks cannot hide the original failure.
    history = []
    case = ""
    failed_case = ""
    for line in lines:
        if line.startswith("== auto-hide "):
            if failed_case:
                break
            case = line
            history = []
        if line.startswith("##[group]") and failed_case:
            break
        if line.startswith("Live coverage skipped:") and "Screen Recording permission is missing" in line:
            history.append("Screen Recording preflight returned false. Check when it ran and whether frames arrived.")
        if re.fullmatch(r"  [0-9.]+ ms (?:Step[.]\w+|done) front=[0-9]+ frozen=(?:true|false)", line):
            if not history or history[-1].split(" ms ")[-1] != line.split(" ms ")[-1]:
                history.append(line.strip())
        if re.match(r"^Transition t=[0-9.]+ ", line) or re.match(r"^(Step at |Failed after |Crossed Edge\.)", line):
            if all(c.isprintable() for c in line) and "/" not in line and "@" not in line:
                history.append(line[:600])
        if re.search(r"^make.*\*\*\*|^Missing live coverage:|^##\[error\]|^Failed after ", line):
            failed_case = case or "suite"
    first = next((i for i, line in enumerate(history) if " front=" in line and " ms done " in line), None)
    if first is not None and first < len(history) - 24:
        early = history[max(first - 2, 0):first + 1]
        history = early + history[-(24 - len(early)):]
    return result + [failed_case or case] + history[-24:]


def inspect_job(job, diagnose):
    try:
        return read_job(job, diagnose)
    except sp.CalledProcessError:
        return "missing logs", [job["html_url"]]


def read_job(job, diagnose):
    name = job["name"]
    conclusion = job["conclusion"]
    if not conclusion:
        return "pending", []
    if conclusion != "success":
        detail = diagnosis(job, logs(job)) if diagnose and conclusion != "skipped" else []
        return ("skipped" if conclusion == "skipped" else "failed"), detail
    if name in JOBS:
        successful = {step["name"] for step in job["steps"] if step["conclusion"] == "success"}
        required = SPEC["steps"][JOBS[name].split("-")[0]]
        errors = [f"missing step {step}" for step in required if step not in successful]
        errors.extend(coverage(JOBS[name], logs(job)))
        if errors:
            return "missing coverage", errors
        if JOBS[name] == "gui":
            return "passed", ["Stage Manager omits minimized/hidden and live Dock frames by design"]
    return "passed", []


def assess(run, graphical, diagnose):
    jobs = api(f"runs/{run['id']}/jobs?per_page=100")["jobs"]
    expected = list(JOBS) if graphical else ["changes", *BUILDS, "verify"]
    if not graphical and any(j["name"] == "build" and j["conclusion"] == "skipped" for j in jobs):
        # GitHub can skip the matrix before expanding its OS rows.
        if not any(j["name"] in BUILDS for j in jobs):
            expected = ["changes", "build", "verify"]
    builds = expected[1:-1]
    counts = Counter(j["name"] for j in jobs)
    selected = [j for j in jobs if j["name"] in expected]
    with ThreadPoolExecutor(max_workers=4) as pool:
        results = dict(zip((j["name"] for j in selected), pool.map(lambda j: inspect_job(j, diagnose), selected)))
    docs = (not graphical and all(results.get(n, ('',))[0] == "skipped" for n in builds)
            and all(results.get(n, ('',))[0] == "passed" for n in ("changes", "verify")))
    ok = run["conclusion"] == "success"
    for name in expected:
        status, detail = results.get(name, ("missing", []))
        if counts[name] > 1:
            status = "duplicate"
        if any(j["head_sha"] != run["head_sha"] for j in selected if j["name"] == name):
            status = "different commit"
        if docs and name in builds and status == "skipped":
            status = "skipped (documentation exemption verified)"
        elif status != "passed":
            ok = False
        print(" ", name, status)
        for line in detail:
            print("   ", line)
    return ok, docs and ok


def report(workflow, sha, branch, diagnose):
    path = f"workflows/{workflow}.yml/runs?"
    page = api(path + "per_page=100&head_sha=" + sha)
    runs = [r for r in page["workflow_runs"] if r["head_sha"] == sha]
    if not runs:
        others = api(path + "per_page=1&branch=" + quote(branch, safe=""))["workflow_runs"]
        if others and others[0]["head_sha"] != sha:
            other = others[0]
            print(workflow, other["conclusion"] or "pending", "on a different commit", other["head_sha"], other["html_url"])
        print(workflow, "missing", sha)
        return False, False
    runs.sort(key=lambda r: r["run_number"], reverse=True)
    current = runs[0]
    retried = False
    for run in runs:
        print(workflow, run["html_url"], "attempt", run["run_attempt"], run["conclusion"] or "pending")
        if run["run_attempt"] > 1 or (run != current and run["conclusion"] != "success"):
            retried = True
        for attempt in range(1, run["run_attempt"]):
            prior = api(f"runs/{run['id']}/attempts/{attempt}")
            print("  prior attempt", attempt, prior["conclusion"])
            if diagnose and prior["conclusion"] == "failure":
                for job in api(f"runs/{run['id']}/attempts/{attempt}/jobs?per_page=100")["jobs"]:
                    if job["conclusion"] == "failure":
                        print(job["name"], *inspect_job(job, True)[1], sep="\n    ")
        if diagnose and run != current and run["conclusion"] == "failure":
            assess(run, workflow == "graphical", True)
    ok, docs = assess(current, workflow == "graphical", diagnose)
    if ok and retried:
        print(workflow, "passed after retry — review earlier attempts")
    if docs:
        print("Documentation-only build exemption")
    return ok, docs


def main(mode):
    sha = output("git", "rev-parse", "--verify", os.environ.get("SHA") or "HEAD")
    branch = os.environ.get("BRANCH") or output("git", "branch", "--show-current")
    if not branch or not re.fullmatch("[0-9a-f]{40}", sha):
        sys.exit("Specify a branch and commit")
    print(branch, sha, flush=True)
    if mode == "preflight":
        return preflight(os.environ.get("PR", ""), sha, branch)
    if mode == "graphical":
        remote = output("git", "ls-remote", "--exit-code", "origin", "refs/heads/" + branch)
        if remote.split()[0] != sha:
            sys.exit("Push the intended commit before dispatch")
        url = output("gh", "workflow", "run", "graphical.yml", "--ref", branch)
        print(url)
        match = re.search(r"/runs/(\d+)$", url)
        if not match or api("runs/" + match[1])["head_sha"] != sha:
            sys.exit("Cannot confirm dispatch on the intended commit")
        return
    regular, docs = report("ci", sha, branch, mode == "diagnose")
    if docs:
        print("Graphical verification exempt for documentation-only changes")
        return
    graphical, _ = report("graphical", sha, branch, mode == "diagnose")
    if not (regular and graphical):
        sys.exit(1)


if __name__ == "__main__":
    main(sys.argv[1])
