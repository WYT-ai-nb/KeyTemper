"""Rebuild the published 0.2.1 commit ledger and optionally check GitHub's public records."""
import argparse
from collections import Counter
import json
from pathlib import Path
import subprocess
from urllib.request import urlopen

from source_size import role

ROOT = Path(__file__).resolve().parents[1]
BASELINE = "fd9cb0620d24efcaf770cf03f8baf712aefe12a2"
REPORT = ROOT / "evidence/history-0.2.1.json"
REPOSITORY = "WYT-ai-nb/KeyTemper"
API = f"https://api.github.com/repos/{REPOSITORY}"
RUNS = (48845684543, 48846093806)
SNAPSHOTS = {
    "34376a7": "release.json",
    "4dbf7c4": "studio-release.json",
    "9e038b4": "size-current.json",
    "e99ac17": "studio-release.json",
}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def git(*args, data=None):
    # Non-ASCII paths occur in the proposal. Keep patch text stable across Git configs.
    return subprocess.check_output(
        ["git", "--no-replace-objects", "-c", "core.quotePath=true", *args], cwd=ROOT, input=data,
    )


def classify(paths):
    # Classify each changeset once. The history guide explains the actual change.
    if any(role(path, False) for path in paths):
        return "product"
    if any(path.startswith(("tools/", ".github/workflows/")) for path in paths):
        return "verification_or_distribution"
    if any(path.startswith("examples/") for path in paths):
        return "contract_and_examples"
    require(all(path.startswith(("docs/", "evidence/")) or path == "README.md"
                for path in paths), "Unclassified changeset")
    return "documentation_or_results"


def patch_id(commit):
    patch = git(
        "show", "--format=", "--binary", "--full-index", "--no-color",
        "--no-ext-diff", "--no-textconv", "--no-renames", "--no-indent-heuristic",
        "--src-prefix=a/", "--dst-prefix=b/", "--diff-algorithm=myers", "-U3", commit,
    )
    result = git("patch-id", "--stable", data=patch).decode().split()
    require(len(result) == 2, f"Missing stable patch ID for {commit}")
    return result[0]


def history():
    git("merge-base", "--is-ancestor", BASELINE, "HEAD")
    lines = git(
        "log", "--reverse", "--format=%H%x00%P%x00%an%x00%aI%x00%s", BASELINE,
    ).decode().splitlines()
    require(len(lines) == 16, "Expected complete history through v0.2.1. Use a full Git clone.")
    previous = ""
    commits = []
    for line in lines:
        commit, parent, author, date, subject = line.split("\0")
        require(parent == previous, f"Unexpected parent of {commit}")
        names = git("diff-tree", "--root", "-r", "--no-renames", "--no-commit-id",
                    "--name-only", "-z", commit)
        paths = names.decode().split("\0")[:-1]
        require(paths, f"Empty commit {commit}")
        commits.append({
            "sha": commit, "parent": parent or None, "author": author,
            "author_date": date, "subject": subject, "category": classify(paths),
            "patch_id": patch_id(commit), "files_changed": len(paths),
        })
        previous = commit
    require(len({c["patch_id"] for c in commits}) == len(commits), "Repeated patch")
    # These reports came immediately after each measured revision. Use the
    # historical report contents, since later versions reused the same names.
    for item in commits:
        path = SNAPSHOTS.get(item["sha"][:7])
        if path:
            report = json.loads(git("show", f"{item['sha']}:evidence/{path}"))
            measured = report["revision"] if path == "size-current.json" else report["tested_commit"]
            require(measured == item["parent"], f"Wrong revision in {path} at {item['sha']}")
            item["evidence_for_parent"] = "evidence/" + path
    return {
        "baseline": BASELINE,
        "counts": dict(Counter(c["category"] for c in commits)),
        "commits": commits,
    }


def github(path):
    with urlopen(f"{API}/{path}", timeout=25) as response:
        return json.load(response)


def verify_public(commits):
    remote = github(f"commits?sha={BASELINE}&per_page=100")
    require([c["sha"] for c in reversed(remote)] == [c["sha"] for c in commits],
            "GitHub commit sequence differs from the local baseline")
    logins = [(c["author"] or {}).get("login") for c in reversed(remote)]
    require(logins == [None] * 14 + ["WYT-ai-nb"] * 2, "GitHub author associations have changed")
    tag = github("git/refs/tags/v0.2.1")["object"]
    require(tag["type"] == "commit" and tag["sha"] == BASELINE, "Public tag moved")
    for item, run_id in zip(commits[-2:], RUNS, strict=True):
        run = github(f"actions/runs/{run_id}")
        require(run["head_sha"] == item["sha"] and run["head_branch"] == "main"
                and run["event"] == "push" and run["conclusion"] == "success"
                and run["path"] == ".github/workflows/test.yml",
                f"Run {run_id} does not match this push")
    release = github("releases/tags/v0.2.1")
    require(not release["draft"] and not release["prerelease"], "Expected a published release")
    assets = {a["name"]: a["digest"] for a in release["assets"]}
    demo = json.loads(git("show", f"{BASELINE}:docs/acceptance/demo-results.json"))
    install = json.loads(git("show", f"{BASELINE}:evidence/registry-install-0.2.1.json"))
    require(assets.get(demo["kit"]) == "sha256:" + demo["kit_sha256"], "Offline kit mismatch")
    require(assets.get("WYT-ai-nb-keytemper-0.2.1.zip") == "sha256:" + install["registry_zip_sha256"],
            "Release library differs from registry installation record")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--online", action="store_true", help="also check GitHub's public API")
    args = parser.parse_args()
    actual = history()
    require(actual == json.loads(REPORT.read_bytes()), "Published history ledger mismatch")
    print(f"{BASELINE[:7]}: {len(actual['commits'])} distinct patches, {actual['counts']}")
    if args.online:
        verify_public(actual["commits"])
        print("Verified public history, account associations, tag, CI runs and two release digests.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        raise SystemExit(f"History verification failed: {exc}") from exc
