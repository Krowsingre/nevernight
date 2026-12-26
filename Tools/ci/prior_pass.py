#!/usr/bin/env python3
"""Find an earlier app-build pass for the same repository contents.

A device's simulator tests can be reused when an earlier app-build run passed
that device's job on a commit with the identical Git tree. An identical tree
means identical code, content, project file and workflow (and so the same
pinned Xcode and XcodeGen versions). Only runs from this repository's own
pushes or manual runs count, and only from the last 7 days, which bounds drift
in the hosted macOS runner image (the image itself cannot be compared without
holding a macOS runner, which is what this saves).

Any doubt (API error, missing data) means "no earlier pass": the full suite runs.

Usage:
  prior_pass.py plan              writes reuse_iphone/reuse_ipad (and the runs
                                  reused) to $GITHUB_OUTPUT
  prior_pass.py require           exits 1 unless both devices have a pass
                                  (used by the TestFlight upload)

Environment: GITHUB_TOKEN, GITHUB_REPOSITORY, TREE (the tree hash to match).
"""
import datetime
import json
import os
import sys
import urllib.request

WORKFLOW = "app-build.yml"
WORKFLOW_PATH = ".github/workflows/app-build.yml"
DEVICES = {"iphone": "build-and-test (iPhone)", "ipad": "build-and-test (iPad)"}
MAX_AGE_DAYS = 7


def api(path):
    req = urllib.request.Request(
        "https://api.github.com" + path,
        headers={
            "Accept": "application/vnd.github+json",
            "Authorization": "Bearer " + os.environ["GITHUB_TOKEN"],
            "X-GitHub-Api-Version": "2022-11-28",
        },
    )
    with urllib.request.urlopen(req, timeout=30) as response:
        return json.load(response)


def find_passes(repo, tree):
    """Return {device: run html_url} for devices with an earlier pass on `tree`."""
    since = (datetime.datetime.now(datetime.timezone.utc)
             - datetime.timedelta(days=MAX_AGE_DAYS)).strftime("%Y-%m-%d")
    found = {}
    trees = {}
    for page in range(1, 4):
        runs = api(f"/repos/{repo}/actions/workflows/{WORKFLOW}/runs"
                   f"?status=completed&created=%3E%3D{since}&per_page=100&page={page}")["workflow_runs"]
        for run in runs:
            if run.get("event") not in ("push", "workflow_dispatch"):
                continue
            if (run.get("head_repository") or {}).get("full_name") != repo:
                continue
            if run.get("path") != WORKFLOW_PATH:
                continue
            sha = run["head_sha"]
            if sha not in trees:
                trees[sha] = api(f"/repos/{repo}/git/commits/{sha}")["tree"]["sha"]
            if trees[sha] != tree:
                continue
            jobs = api(f"/repos/{repo}/actions/runs/{run['id']}/jobs?per_page=100")["jobs"]
            for device, name in DEVICES.items():
                if device in found:
                    continue
                for job in jobs:
                    # A device reused from an earlier run is a skipped job, so a
                    # successful job is one that really ran the tests.
                    if job["name"] == name and job["conclusion"] == "success":
                        found[device] = f"{run['html_url']} (commit {sha[:7]}, job {job['id']})"
            if len(found) == len(DEVICES):
                return found
        if len(runs) < 100:
            break
    return found


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else "plan"
    repo = os.environ["GITHUB_REPOSITORY"]
    tree = os.environ["TREE"]
    try:
        found = find_passes(repo, tree)
    except Exception as error:  # any doubt: run everything
        print(f"Could not look up earlier runs ({error}); running the full suite.")
        found = {}
    for device, name in DEVICES.items():
        if device in found:
            print(f"{name}: tree {tree[:10]} already passed in {found[device]}")
        else:
            print(f"{name}: no earlier pass for tree {tree[:10]} in the last {MAX_AGE_DAYS} days")
    if mode == "require":
        missing = [DEVICES[d] for d in DEVICES if d not in found]
        if missing:
            print("This commit's contents have not passed: " + ", ".join(missing)
                  + ". Run app-build on it first (Actions > app-build > Run workflow).")
            return 1
        return 0
    with open(os.environ["GITHUB_OUTPUT"], "a") as out:
        for device in DEVICES:
            out.write(f"reuse_{device}={'true' if device in found else 'false'}\n")
            out.write(f"reused_{device}={found.get(device, '')}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
