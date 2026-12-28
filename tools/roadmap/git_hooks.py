#!/usr/bin/env python3
"""Git-native pre-push gate and bounded, remote-confirmed Pages publisher.

Install: python3 tools/roadmap/git_hooks.py install [--delegated]
--delegated asserts an existing core.hooksPath dispatcher calls .git/hooks.
No global Git configuration or existing user hook is overwritten.

Git has no local post-push hook. For a push to origin/master, the pre-push
hook starts a bounded worker which publishes ONLY after origin contains the
pushed commit. Failed/dry-run pushes expire, without claiming publication.
Retries: bash tools/roadmap/publish_pages.sh (synchronous, checks fresh master).
"""
from __future__ import annotations

import fcntl
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import roadmap_guard as guard
import storage

SCRIPT = Path(__file__).resolve()
GRAPH = guard.GRAPH_REL
SNAPSHOT_FILES = (GRAPH, "docs/roadmap/tech-tree.template.html",
                  "tools/roadmap/build_tech_tree.py")
OID = re.compile(r"^[0-9a-f]{40}(?:[0-9a-f]{24})?$")


def git(root, *args):
    return subprocess.check_output(["git", "-C", str(root), *args], text=True,
                                   stderr=subprocess.PIPE, timeout=15).strip()


def common_dir(root):
    directory = Path(git(root, "rev-parse", "--git-common-dir"))
    return (root / directory).resolve() if not directory.is_absolute() else directory


def parse_updates(text):
    updates = []
    for line in text.splitlines():
        parts = line.split()
        if len(parts) != 4 or not all(OID.fullmatch(parts[i]) for i in (1, 3)):
            raise ValueError("malformed pre-push ref input")
        updates.append(tuple(parts))
    return updates


def check_snapshot(root, sha):
    # Inspect the pushed object, not HEAD or a possibly dirty working tree.
    with tempfile.TemporaryDirectory(prefix="ironroad-push-check-", dir=storage.scratch_root()) as folder:
        snapshot = Path(folder)
        for name in SNAPSHOT_FILES:
            path = snapshot / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(subprocess.check_output(
                ["git", "-C", str(root), "show", f"{sha}:{name}"], stderr=subprocess.PIPE, timeout=15))
        # Without --check, which in a branch cut before 28 December 2026 still
        # asks for the two built pages. Building refuses a malformed graph too.
        result = subprocess.run([sys.executable, str(snapshot / SNAPSHOT_FILES[-1])],
                                capture_output=True, text=True, timeout=30,
                                env=dict(os.environ, TMPDIR=folder, PYTHONDONTWRITEBYTECODE="1"))
        if result.returncode:
            raise ValueError("pushed snapshot has an invalid graph:\n" + result.stdout[-1200:])
        return json.loads((snapshot / GRAPH).read_text(encoding="utf-8"))


def validate_updates(root, updates):
    for local_ref, sha, remote_ref, old in updates:
        if not remote_ref.startswith("refs/heads/") or set(sha) == {"0"}:
            continue  # tags and deletions do not carry a source snapshot
        graph = check_snapshot(root, sha)
        # A push to master is compared with what the remote says master is now: this
        # clone's own note of it may be from before the pages left.
        to_master = remote_ref == "refs/heads/master" and set(old) != {"0"}
        put_back = guard.pages_put_back(root, sha, *([old] if to_master else []))
        if put_back:
            raise ValueError(put_back)
        if set(old) == {"0"}:
            base = git(root, "merge-base", sha, "refs/remotes/origin/master")
        else:
            # Unknown remote tip fails closed: fetch that remote before retrying.
            base = old
        changed = set(git(root, "diff", "--name-only", base, sha).splitlines())
        has_work = any(guard.is_work_path(p) for p in changed)
        if has_work and GRAPH not in changed:
            raise ValueError("this push changes work without moving the roadmap; commit a claim/release with it")
        branch = local_ref.removeprefix("refs/heads/")
        if local_ref == "HEAD":
            branch = git(root, "rev-parse", "--abbrev-ref", "HEAD")
        if has_work and remote_ref == "refs/heads/master" and any(
            n.get("status") == "active" and n.get("session", "").split(" — ", 1)[0] == branch
            for n in graph["nodes"]
        ):
            raise ValueError(f"release the active claim on {branch} before pushing work to master")


def confirmed(root, expected):
    """Accept exact tip or a later descendant, never merely a locally-known object."""
    tip = git(root, "ls-remote", "origin", "refs/heads/master").split()
    if not tip:
        return False
    if tip[0] == expected:
        return True
    git(root, "fetch", "-q", "origin", "refs/heads/master:refs/remotes/origin/master")
    return subprocess.run(["git", "-C", str(root), "merge-base", "--is-ancestor", expected, tip[0]],
                          capture_output=True, timeout=15).returncode == 0


def watch(root, expected, duration=45, publisher=None):
    deadline = time.monotonic() + duration
    state = common_dir(root) / "roadmap"
    state.mkdir(exist_ok=True)
    while True:
        try:
            accepted = confirmed(root, expected)
        except (subprocess.SubprocessError, OSError):
            accepted = False
        if accepted:
            # Serialize workers; the publisher fetches/rechecks latest master.
            with (state / "publish.lock").open("a") as lock:
                fcntl.flock(lock, fcntl.LOCK_EX)
                command = publisher or ["bash", str(SCRIPT.with_name("publish_pages.sh"))]
                for attempt in range(3):
                    result = subprocess.run(command, cwd=root, timeout=180)
                    if result.returncode != 4:  # master advanced while rendering
                        break
                if result.returncode:
                    print("roadmap: confirmed push, but publication failed; run tools/roadmap/publish_pages.sh", flush=True)
                return result.returncode
        if time.monotonic() >= deadline:
            print("roadmap: push was not confirmed before timeout; no page published. If it later succeeds, run tools/roadmap/publish_pages.sh", flush=True)
            return 1
        time.sleep(min(2, max(0, deadline - time.monotonic())))


def install(root, delegated=False):
    configured = subprocess.run(["git", "-C", str(root), "config", "--get", "core.hooksPath"],
                                capture_output=True, text=True).stdout.strip()
    hooks = common_dir(root) / "hooks"
    if configured and Path(configured).resolve() != hooks.resolve() and not delegated:
        raise ValueError("custom core.hooksPath exists; verify it delegates to repository-local hooks, then use install --delegated")
    hooks.mkdir(exist_ok=True)
    target = hooks / "pre-push"
    if target.is_symlink() and target.resolve() == SCRIPT:
        return target
    if target.exists() or target.is_symlink():
        raise ValueError(f"existing hook preserved at {target}; integrate explicitly, do not overwrite it")
    target.symlink_to(SCRIPT)
    return target


def main(argv):
    root = Path(git(Path.cwd(), "rev-parse", "--show-toplevel"))
    if argv and argv[0] == "install":
        print(f"roadmap: installed {install(root, '--delegated' in argv)} → {SCRIPT}")
        return 0
    if argv and argv[0] == "watch":
        return watch(Path(argv[1]), argv[2])
    if os.environ.get("IRONROAD_ROADMAP_GUARD") == "off":
        print("roadmap: pre-push gate bypassed explicitly; record why in the PR", file=sys.stderr)
        return 0
    updates = parse_updates(sys.stdin.read())
    validate_updates(root, updates)
    print("roadmap: pushed snapshots checked", file=sys.stderr)
    # Only the configured origin's master is the source of the public page.
    # A URL push bypassing the remote name is validated but needs manual publish.
    if not argv or argv[0] != "origin" or os.environ.get("IRONROAD_ROADMAP_SYNC_PUBLISH") == "1":
        return 0
    for _, sha, remote_ref, old in updates:
        if remote_ref != "refs/heads/master" or set(sha) == {"0"} or sha == old:
            continue
        state = common_dir(root) / "roadmap"
        state.mkdir(exist_ok=True)
        log = state / "publish.log"
        # Git exports repository-local env vars; don't leak them into mirror Git.
        env = dict(os.environ, GIT_TERMINAL_PROMPT="0")
        for key in git(root, "rev-parse", "--local-env-vars").splitlines():
            env.pop(key, None)
        with log.open("a") as output:
            subprocess.Popen([sys.executable, str(SCRIPT), "watch", str(root), sha],
                             cwd=root, env=env, stdin=subprocess.DEVNULL, stdout=output,
                             stderr=subprocess.STDOUT, start_new_session=True, close_fds=True)
        print(f"roadmap: awaiting remote acceptance; publication result → {log}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except (ValueError, OSError, subprocess.SubprocessError) as exc:
        print(f"roadmap: {exc}. Fetch the remote and check the committed graph before retrying.", file=sys.stderr)
        sys.exit(1)
