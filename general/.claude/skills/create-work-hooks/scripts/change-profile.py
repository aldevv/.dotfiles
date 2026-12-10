#!/usr/bin/env python3
"""Size, risk and review history of the change a repo is about to push, so the pre-push steps can
scale their checking: reuse an earlier pass, do a light check, or do the full one.

  change-profile.py <repo>                         print the profile as JSON
  change-profile.py <repo> --can-reuse <step>      exit 0 if every commit already passed <step> before
  change-profile.py <repo> --record <step> [--summary TEXT] [--reused]   log a pass
"""
import argparse
import fnmatch
import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

HISTORY = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "work-hooks" / "history.jsonl"
DEFAULT_RISKY = [
    "*.sql", "*migration*", ".gitlab-ci.yml", ".github/workflows/*", "Dockerfile*", "*deployment*.y*ml",
    "*values*.y*ml", "Chart.yaml", "requirements*.txt", "setup.py", "pyproject.toml", "package.json",
    "go.mod", "*.lock", "*lock.json", "*.tf",
]
# Kinds pick the validator playbooks. Globs match the file path, its basename, or "<repo name>/<path>".
# A tree adds its own in <tree>/.claude/work-hooks/kinds.txt as "<kind> <glob>" lines.
DEFAULT_KINDS = {
    "sql": ["*.sql"],
    "api": ["*openapi*", "*swagger*", "*/routes/*", "*/api/*", "*/handlers/*", "*/controllers/*", "*/endpoints/*"],
    "deploy": ["*deployment*.y*ml", "*values*.y*ml", "Chart.yaml", "*/templates/*.y*ml", "*.tf", "Dockerfile*", "appspec.y*ml"],
    "ci": [".gitlab-ci.yml", ".github/workflows/*"],
    "deps": ["requirements*.txt", "setup.py", "pyproject.toml", "package.json", "go.mod", "*.lock", "*lock.json"],
    "code": ["*.py", "*.go", "*.js", "*.ts", "*.java", "*.rb", "*.c", "*.sh", "*.rs"],
}
# Where each change's evidence goes, relative to the tree unless absolute or ~. A tree overrides it with one
# line in <tree>/.claude/work-hooks/evidence-layout. {ref} is the ticket id when there is one, else the branch.
DEFAULT_EVIDENCE_LAYOUT = ".evidence/{repo}/{ref}/{sha}"
TICKET_RE = re.compile(r"\b([A-Za-z][A-Za-z0-9]+-[0-9]+)\b")
LIGHT_MAX_LINES = 40
LIGHT_MAX_FILES = 5
SIMILAR_LIMIT = 5


def git(root, *args):
    return subprocess.run(["git", "-C", str(root), *args], capture_output=True, text=True, check=True).stdout.strip()


def main_checkout(root):
    """Worktrees share history with their main checkout."""
    return Path(git(root, "rev-parse", "--path-format=absolute", "--git-common-dir")).parent


def find_tree(root):
    for folder in [main_checkout(root), *main_checkout(root).parents]:
        if (folder / ".claude" / "work-hooks").is_dir():
            return folder
    return Path(os.environ.get("WORK") or Path.home() / "work")


def base_commit(root):
    try:
        default = git(root, "symbolic-ref", "--short", "refs/remotes/origin/HEAD")
    except subprocess.CalledProcessError:
        default = next((f"origin/{b}" for b in ("main", "master", "trunk", "develop")
                        if subprocess.run(["git", "-C", str(root), "rev-parse", "-q", "--verify", f"origin/{b}"], capture_output=True).returncode == 0), None)
    if default is None:
        return git(root, "rev-parse", "HEAD~1")
    return git(root, "merge-base", "HEAD", default)


def patch_ids(root, base):
    ids = []
    for commit in git(root, "rev-list", "--no-merges", "--reverse", f"{base}..HEAD").split():
        show = subprocess.run(["git", "-C", str(root), "show", commit], capture_output=True, check=True).stdout
        out = subprocess.run(["git", "patch-id", "--stable"], input=show, capture_output=True, check=True).stdout.decode().split()
        if out:
            ids.append(out[0])
    return ids


def risky_patterns(tree):
    extra = tree / ".claude" / "work-hooks" / "risk.txt"
    lines = extra.read_text().splitlines() if extra.exists() else []
    return DEFAULT_RISKY + [line.strip() for line in lines if line.strip() and not line.startswith("#")]


def matches(path, repo_name, patterns):
    return any(fnmatch.fnmatch(c, p) for p in patterns for c in (path, os.path.basename(path), f"{repo_name}/{path}"))


def change_kinds(files, repo_name, tree):
    kinds = {kind: list(globs) for kind, globs in DEFAULT_KINDS.items()}
    extra = tree / ".claude" / "work-hooks" / "kinds.txt"
    for line in extra.read_text().splitlines() if extra.exists() else []:
        parts = line.split()
        if len(parts) == 2 and not line.startswith("#"):
            kinds.setdefault(parts[0], []).append(parts[1])
    return sorted(kind for kind, globs in kinds.items() if any(matches(f, repo_name, globs) for f in files))


def ticket_id(root, base):
    """First ticket-looking id in the branch name, else in the commit subjects (upper case only there)."""
    branch = git(root, "rev-parse", "--abbrev-ref", "HEAD")
    match = TICKET_RE.search(branch.split("/")[-1])
    if match:
        return match.group(1).upper()
    for subject in git(root, "log", "--format=%s", f"{base}..HEAD").splitlines():
        match = re.search(r"\b([A-Z][A-Z0-9]+-[0-9]+)\b", subject)
        if match:
            return match.group(1)
    return None


def evidence_layout(tree):
    custom = tree / ".claude" / "work-hooks" / "evidence-layout"
    lines = [l.strip() for l in custom.read_text().splitlines() if l.strip() and not l.startswith("#")] if custom.exists() else []
    return lines[0] if lines else DEFAULT_EVIDENCE_LAYOUT


def evidence_paths(tree, repo_name, branch, ticket, sha):
    """(evidence dir for this HEAD, evidence root = the layout's part before its first placeholder)."""
    layout = evidence_layout(tree)
    safe_branch = re.sub(r"[^A-Za-z0-9._-]+", "-", branch)
    values = {"repo": repo_name, "ref": ticket or safe_branch, "ticket": ticket or "no-ticket",
              "branch": safe_branch, "sha": sha[:10]}
    def resolve(text):
        path = Path(os.path.expanduser(text))
        return path if path.is_absolute() else tree / path
    root_part = layout.split("{", 1)[0]
    root = resolve(root_part if root_part.endswith("/") else os.path.dirname(root_part) or ".")
    return resolve(layout.format(**values)), root


def load_history():
    if not HISTORY.exists():
        return []
    return [json.loads(line) for line in HISTORY.read_text().splitlines() if line.strip()]


def passed_ids(history, repo, step):
    return {pid for entry in history if entry["repo"] == repo and entry["step"] == step for pid in entry["patch_ids"]}


def profile(root):
    root = Path(git(root, "rev-parse", "--show-toplevel"))
    repo, tree, base = str(main_checkout(root)), find_tree(root), base_commit(root)
    numstat = [line.split("\t") for line in git(root, "diff", "--numstat", f"{base}..HEAD").splitlines() if line]
    files = [cols[2] for cols in numstat]
    lines = sum(int(a) + int(d) for a, d, _ in numstat if a != "-")
    patterns = risky_patterns(tree)
    repo_name = Path(repo).name
    risky = [f for f in files if matches(f, repo_name, patterns)]
    ids = patch_ids(root, base)
    history = load_history()
    reusable = {step: bool(ids) and set(ids) <= passed_ids(history, repo, step) for step in ("review", "validate")}
    tier = "light" if not risky and lines <= LIGHT_MAX_LINES and len(files) <= LIGHT_MAX_FILES else "full"
    branch = git(root, "rev-parse", "--abbrev-ref", "HEAD")
    ticket = ticket_id(root, base)
    head = git(root, "rev-parse", "HEAD")
    evidence_dir, evidence_root = evidence_paths(tree, repo_name, branch, ticket, head)
    similar = [{"when": e["when"], "step": e["step"], "summary": e.get("summary", "")}
               for e in history if e["repo"] == repo and e.get("summary") and not e.get("reused")][-SIMILAR_LIMIT:]
    return {
        "repo": repo, "tree": str(tree), "base": base, "head": head, "branch": branch, "ticket": ticket,
        "evidence_dir": str(evidence_dir), "evidence_root": str(evidence_root),
        "files": len(files), "lines": lines, "risky_files": risky, "tier": tier, "kinds": change_kinds(files, repo_name, tree),
        "reusable": reusable, "patch_ids": ids, "similar_past_changes": similar,
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("repo")
    parser.add_argument("--can-reuse", choices=["review", "validate"])
    parser.add_argument("--record", choices=["review", "validate"])
    parser.add_argument("--summary", default="")
    parser.add_argument("--reused", action="store_true")
    args = parser.parse_args()
    prof = profile(args.repo)
    if args.can_reuse:
        sys.exit(0 if prof["reusable"][args.can_reuse] else 1)
    if args.record:
        HISTORY.parent.mkdir(parents=True, exist_ok=True)
        entry = {"when": time.strftime("%Y-%m-%dT%H:%M:%S"), "step": args.record, "repo": prof["repo"], "head": prof["head"],
                 "patch_ids": prof["patch_ids"], "files": prof["files"], "lines": prof["lines"], "summary": args.summary, "reused": args.reused}
        with HISTORY.open("a") as fh:
            fh.write(json.dumps(entry) + "\n")
        return
    print(json.dumps(prof, indent=2))


if __name__ == "__main__":
    main()
