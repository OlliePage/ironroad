#!/usr/bin/env python3
"""The roadmap contract's mechanical half.

Claude Code hooks (see .claude/settings.json) call this with one mode; CI calls
the `ci` mode. Every mode FAILS OPEN on a missing tool, a parse error or a
branch that predates the contract (no docs/roadmap/tech-tree.json), so it can
never brick legitimate work. Escape hatch for one session:
`export IRONROAD_ROADMAP_GUARD=off`; say why in the pull request.

    edit      PreToolUse Edit|Write|MultiEdit|NotebookEdit
              refuses an edit to a work path on a branch with no claimed node
    bash      PreToolUse Bash
              on `git push` / `gh pr create` / `gh pr merge`: refuses when work
              changed but the graph did not, when the graph is malformed, when
              the built pages are back in Git, or (merge / push to master) when a claim is still unreleased
    published PostToolUse Bash
              after a merge or a push to master, publishes the page mirror
    stop      Stop
              refuses to end a turn that left unclaimed changes to work paths
    session   SessionStart
              tells the agent the contract, its claims and the ready frontier
    ci        --base <ref> --head <ref> --branch <name>
              the same checks for a pull request

A "claim" is a node whose status is `active` and whose `session` names the
current branch. `tools/roadmap/claim.py` writes one.
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from pathlib import Path

GRAPH_REL = "docs/roadmap/tech-tree.json"
BUILT_PAGES = ("docs/roadmap/index.html", "docs/roadmap/tech-tree.html")
EXEMPT_PREFIXES = ("docs/roadmap/", "tools/roadmap/", ".claude/", ".superpowers/", ".github/")
EXEMPT_FILES = {"CLAUDE.md", "AGENTS.md", ".gitignore"}
CLAIM_CMD = 'python3 tools/roadmap/claim.py <node-id> "what you are doing"'
LIST_CMD = "python3 tools/roadmap/claim.py --list ready"
RELEASE_CMD = "python3 tools/roadmap/claim.py <node-id> --release branch --evidence <path>"
SHIP_RE = re.compile(r"\bgit\s+push\b|\bgh\s+pr\s+(create|merge)\b")
MERGE_RE = re.compile(r"\bgh\s+pr\s+merge\b|\bgit\s+push\b[^;&|]*\b(HEAD:master|origin\s+master|master:master)\b")


def sh(args: list[str], cwd: Path | None = None, timeout: int = 8) -> tuple[int, str]:
    try:
        p = subprocess.run(args, cwd=str(cwd) if cwd else None, capture_output=True, text=True, timeout=timeout)
        return p.returncode, (p.stdout or "").strip()
    except Exception:
        return 1, ""


def repo_root(start: Path) -> Path | None:
    p = start
    while not p.exists() and p != p.parent:
        p = p.parent
    rc, out = sh(["git", "-C", str(p), "rev-parse", "--show-toplevel"])
    return Path(out) if rc == 0 and out else None


def branch_of(root: Path) -> str:
    return sh(["git", "-C", str(root), "rev-parse", "--abbrev-ref", "HEAD"])[1]


def load_graph(root: Path) -> dict | None:
    try:
        return json.loads((root / GRAPH_REL).read_text(encoding="utf-8"))
    except Exception:
        return None


def graph_at(root: Path, ref: str) -> dict | None:
    rc, out = sh(["git", "-C", str(root), "show", f"{ref}:{GRAPH_REL}"])
    if rc != 0 or not out:
        return None
    try:
        return json.loads(out)
    except Exception:
        return None


def claims(graph: dict | None, branch: str) -> list[dict]:
    if not graph or not branch or branch in ("master", "HEAD"):
        return []
    return [n for n in graph.get("nodes", []) if n.get("status") == "active"
            and (n.get("session") or "").split(" — ", 1)[0] == branch]


def checkpoints(graph: dict | None, branch: str) -> list[dict]:
    """Nodes this branch has released to `branch` or `paused`: its own record on the graph."""
    if not graph or not branch or branch in ("master", "HEAD"):
        return []
    return [n for n in graph.get("nodes", []) if n.get("status") in ("branch", "paused")
            and n.get("branch") == branch]


def is_work_path(rel: str) -> bool:
    rel = rel.replace(os.sep, "/")
    if rel in EXEMPT_FILES:
        return False
    return not rel.startswith(EXEMPT_PREFIXES)


def merge_base(root: Path) -> str | None:
    for base in ("origin/master", "master"):
        rc, out = sh(["git", "-C", str(root), "merge-base", "HEAD", base])
        if rc == 0 and out:
            return out
    return None


def changed_paths(root: Path, base: str, head: str | None) -> set[str]:
    """Paths that differ between base and head (None = the working tree, plus untracked)."""
    args = ["git", "-C", str(root), "diff", "--name-only", base] + ([head] if head else [])
    rc, out = sh(args)
    paths = set(out.splitlines()) if rc == 0 else set()
    if head is None:
        rc, out = sh(["git", "-C", str(root), "ls-files", "--others", "--exclude-standard"])
        if rc == 0:
            paths |= set(out.splitlines())
    return {p for p in paths if p}


def run_check(root: Path) -> tuple[bool, str]:
    rc, out = sh([sys.executable, str(root / "tools/roadmap/build_tech_tree.py"), "--check"], cwd=root, timeout=30)
    return rc == 0, out


def pages_put_back(root: Path, sha: str, master: str = "refs/remotes/origin/master") -> str | None:
    """Why this commit is refused, when it keeps the built pages and the master it
    has joined does not. A branch cut before master dropped them may still hold them."""
    def kept(ref: str) -> set[str]:
        return set(sh(["git", "-C", str(root), "ls-tree", "--name-only", ref, "--", *BUILT_PAGES])[1].splitlines())

    rc, joined = sh(["git", "-C", str(root), "merge-base", sha, master])
    if rc != 0 or not kept(sha) - kept(joined):
        return None
    return ("the two built roadmap pages are no longer kept in Git. Take them out with "
            f"`git rm -q --cached --ignore-unmatch {' '.join(BUILT_PAGES)}`, commit, and push again")


def deny(reason: str) -> None:
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
                                             "permissionDecisionReason": reason}}))
    sys.exit(0)


def read_stdin() -> dict:
    try:
        return json.loads(sys.stdin.read() or "{}")
    except Exception:
        return {}


# ---------------------------------------------------------------- modes

def mode_edit() -> None:
    data = read_stdin()
    fp = (data.get("tool_input") or {}).get("file_path") or (data.get("tool_input") or {}).get("notebook_path")
    if not fp:
        return
    p = Path(fp)
    if not p.is_absolute():
        p = Path.cwd() / p
    root = repo_root(p.parent)
    if root is None:
        return
    try:
        rel = str(p.resolve().relative_to(root.resolve()))
    except ValueError:
        return
    if not is_work_path(rel):
        return
    graph = load_graph(root)
    if graph is None:
        return
    br = branch_of(root)
    if br in ("master", "HEAD", ""):
        return
    if claims(graph, br):
        return
    deny(f"Roadmap contract: no node is claimed on branch '{br}', so '{rel}' cannot be edited yet. "
         f"Claim the node this work moves first: {CLAIM_CMD}  (find one with `{LIST_CMD}`; add one with "
         f"`python3 tools/roadmap/claim.py --new ...`). The claim marks the node active with this branch in "
         f"its session field and rebuilds the page. Session override: export IRONROAD_ROADMAP_GUARD=off.")


def pr_head_branch(root: Path, cmd: str) -> str | None:
    m = re.search(r"\bgh\s+pr\s+merge\s+(\S+)", cmd)
    target = m.group(1) if m and not m.group(1).startswith("-") else None
    args = ["gh", "pr", "view"] + ([target] if target else []) + ["--json", "headRefName", "--jq", ".headRefName"]
    env = {k: v for k, v in os.environ.items() if k != "GH_TOKEN"}
    try:
        p = subprocess.run(args, cwd=str(root), capture_output=True, text=True, timeout=8, env=env)
        return p.stdout.strip() or None if p.returncode == 0 else None
    except Exception:
        return None


def mode_bash() -> None:
    data = read_stdin()
    cmd = (data.get("tool_input") or {}).get("command") or ""
    if not SHIP_RE.search(cmd):
        return
    root = repo_root(Path.cwd())
    # Only a missing graph predates the contract. One that cannot be read, such as
    # a join left with its markers in, is refused below.
    if root is None or not (root / GRAPH_REL).exists():
        return
    br = branch_of(root)
    merging = bool(MERGE_RE.search(cmd))

    if br not in ("master", "HEAD", ""):
        mb = merge_base(root)
        if mb:
            work = {p for p in changed_paths(root, mb, "HEAD") if is_work_path(p)}
            if work and GRAPH_REL not in changed_paths(root, mb, "HEAD"):
                # Rule 5 pushes every claim straight to master, so a branch that
                # has merged master back in carries a graph identical to the
                # merge base's. That claim *is* the graph having moved with the
                # work; refusing here only forces a cosmetic re-claim on every
                # merge of master (seen on claude/vibrant-wright-vjn826,
                # 2026-09-15). Accept when the base graph already holds this
                # branch's active claim, or a node this branch released to
                # `branch` or `paused` (a paused checkpoint pushed to master
                # under rule 5 and merged back looked unclaimed, same branch,
                # later that day); deny only when no node was ever claimed.
                base_graph = graph_at(root, mb)
                if not (base_graph and (claims(base_graph, br) or checkpoints(base_graph, br))):
                    deny(f"Roadmap contract: this branch changes {len(work)} work file(s) but {GRAPH_REL} has not moved "
                         f"since it left master. Claim or move the node this work is for ({CLAIM_CMD}; when done "
                         f"{RELEASE_CMD}), commit the graph, then push.")
        ok, out = run_check(root)
        if not ok:
            deny("Roadmap contract: the graph is invalid. Mend what "
                 "`python3 tools/roadmap/build_tech_tree.py` names, commit the graph, then retry.\n" + out[-800:])
        put_back = pages_put_back(root, "HEAD")
        if put_back:
            deny(f"Roadmap contract: {put_back}.")
        if merging:
            held = claims(load_graph(root), br)
            if held:
                ids = ", ".join(n["id"] for n in held)
                deny(f"Roadmap contract: release the claim before merging. Node(s) still active on '{br}': {ids}. "
                     f"Set the status the merge earns and cite the evidence: {RELEASE_CMD}; commit; retry.")
        return

    # On master (or detached): a merge from the shared checkout. Ask gh which branch it is.
    if merging and "gh pr merge" in cmd:
        head = pr_head_branch(root, cmd)
        if not head:
            return
        sh(["git", "-C", str(root), "fetch", "-q", "origin", head], timeout=20)
        g = graph_at(root, f"origin/{head}")
        held = claims(g, head)
        if held:
            ids = ", ".join(n["id"] for n in held)
            deny(f"Roadmap contract: PR branch '{head}' still holds an active claim ({ids}). Release it on that "
                 f"branch first: {RELEASE_CMD}; commit; push; then merge.")


def mode_published() -> None:
    data = read_stdin()
    cmd = (data.get("tool_input") or {}).get("command") or ""
    if not SHIP_RE.search(cmd) or "gh pr create" in cmd:
        return
    response = data.get("tool_response") or {}
    if not isinstance(response, dict):
        return
    # Never report success for a tool call known to have failed/interrupted.
    if response.get("is_error") or response.get("isError") or response.get("interrupted"):
        return
    if response.get("exit_code", response.get("exitCode", 0)) != 0:
        return
    root = repo_root(Path.cwd())
    if root is None:
        return
    script = root / "tools/roadmap/publish_pages.sh"
    if not script.exists():
        return
    rc, out = sh(["bash", str(script)], cwd=root, timeout=55)
    msg = "Roadmap page mirror published." if rc == 0 else "Roadmap page mirror not published (see output)."
    print(json.dumps({"systemMessage": msg + ("\n" + out[-600:] if out else "")}))


def mode_stop() -> None:
    data = read_stdin()
    if data.get("stop_hook_active"):
        return
    root = repo_root(Path.cwd())
    if root is None:
        return
    graph = load_graph(root)
    if graph is None:
        return
    br = branch_of(root)
    if br in ("master", "HEAD", ""):
        return
    mb = merge_base(root)
    if not mb:
        return
    changed = changed_paths(root, mb, None)
    work = {p for p in changed if is_work_path(p)}
    # Same rule as `bash` and `ci`: work that already moved the graph (a claim
    # released with evidence and committed) is not unclaimed work, and neither
    # is work whose node this branch has paused or released to `branch` and
    # whose checkpoint master already carries (rule 5, merged back in).
    if not work or claims(graph, br) or checkpoints(graph, br) or GRAPH_REL in changed:
        return
    sample = ", ".join(sorted(work)[:5]) + (" …" if len(work) > 5 else "")
    print(json.dumps({"decision": "block",
                      "reason": f"Roadmap contract: branch '{br}' has changes to work files ({sample}) but no node "
                                f"is claimed for them. Before finishing, claim the node this work moves "
                                f"({CLAIM_CMD}) or, if it is done, move its status with evidence "
                                f"({RELEASE_CMD}). Then commit {GRAPH_REL} with "
                                f"the work."}))


def mode_session() -> None:
    root = repo_root(Path.cwd())
    if root is None:
        return
    graph = load_graph(root)
    if graph is None:
        return
    br = branch_of(root)
    nodes = graph.get("nodes", [])
    mine = claims(graph, br)
    active = [n for n in nodes if n.get("status") == "active"]
    blocked = [n for n in nodes if n.get("status") == "blocked"]
    settled = {"live", "done", "dark", "merged", "branch"}
    by_id = {n["id"]: n for n in nodes}
    ready = [n for n in nodes if n.get("status") in ("designed", "open")
             and all(by_id.get(d, {}).get("status") in settled for d in n.get("depends", []))]
    pages = (graph.get("meta") or {}).get("pagesUrl") or "not published"
    artifact = (graph.get("meta") or {}).get("artifactUrl")
    lines = [
        "ROADMAP CONTRACT (docs/roadmap/production-schematic.md §4; page: " + pages + ").",
        "Every change to code or docs on a branch moves one node in docs/roadmap/tech-tree.json. "
        f"Claim it before editing: {CLAIM_CMD}. When the evidence exists, release it: {RELEASE_CMD}. "
        "Commit the graph with the work; the two pages it builds stay out of Git. Hooks refuse edits without a claim, pushes "
        "whose graph did not move, and merges with an unreleased claim.",
    ]
    if artifact:
        lines.append(
            "After every claim.py write, republish docs/roadmap/tech-tree.html to the live preview "
            f"with the Artifact tool (url: {artifact}); Pages only follows master, the preview is what "
            "Ollie watches during the session, and no hook can do this for you. Git does not keep that "
            "file: with no claim to write, build it first with python3 tools/roadmap/build_tech_tree.py."
        )
    lines += [
        f"Branch: {br}. " + (
            "Your claims: " + "; ".join(f"{n['id']} ({n.get('session')})" for n in mine)
            if mine else f"No claim on this branch yet. See what is ready: {LIST_CMD}"),
        f"Elsewhere: {len(active)} active, {len(blocked)} blocked on Ollie, {len(ready)} ready to start.",
    ]
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext": "\n".join(lines)}}))


def mode_ci(argv: list[str]) -> int:
    opts = dict(zip(argv[::2], argv[1::2]))
    base, head, br = opts.get("--base", "origin/master"), opts.get("--head", "HEAD"), opts.get("--branch", "")
    root = repo_root(Path.cwd())
    if root is None:
        print("not a git repository")
        return 1
    findings: list[str] = []
    rc, out = sh(["git", "-C", str(root), "merge-base", head, base])
    mb = out if rc == 0 and out else base
    changed = changed_paths(root, mb, head)
    work = {p for p in changed if is_work_path(p)}
    base_graph = graph_at(root, mb)
    if work and GRAPH_REL not in changed and not (claims(base_graph, br) or checkpoints(base_graph, br)):
        findings.append(f"{len(work)} work file(s) changed but {GRAPH_REL} did not: "
                        + ", ".join(sorted(work)[:8]))
    ok, out = run_check(root)
    if not ok:
        findings.append("build_tech_tree.py --check failed:\n" + out)
    put_back = pages_put_back(root, head)
    if put_back:
        findings.append(put_back)
    g = graph_at(root, head) or load_graph(root)
    held = claims(g, br)
    if held:
        findings.append("claim still active on this branch: " + ", ".join(n["id"] for n in held)
                        + f". Release it before merging: {RELEASE_CMD}")
    if findings:
        print("roadmap contract: %d finding(s)" % len(findings))
        for f in findings:
            print("  -", f)
        return 1
    print("roadmap contract: graph valid and moved with the work, no unreleased claim")
    return 0


def main(argv: list[str]) -> int:
    if os.environ.get("IRONROAD_ROADMAP_GUARD", "on") == "off":
        return 0
    mode = argv[0] if argv else ""
    if mode == "ci":
        return mode_ci(argv[1:])
    try:
        {"edit": mode_edit, "bash": mode_bash, "published": mode_published,
         "stop": mode_stop, "session": mode_session}.get(mode, lambda: None)()
    except SystemExit:
        raise
    except Exception:
        return 0  # fail open
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
