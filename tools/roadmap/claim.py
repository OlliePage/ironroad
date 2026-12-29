#!/usr/bin/env python3
"""Claim, release, add and list roadmap nodes, then rebuild the page.

    claim.py <node-id> "what you are doing"
        status -> active, session -> "<branch> — what you are doing", updated -> today
    claim.py <node-id> --release <status> [--evidence PATH ...] [--branch NAME]
        status -> live|done|dark|merged|branch|paused|designed|open|blocked|out, session removed
        (live: players have it. done: finished and never released, such as a
        test, tool, plan or art source. dark: released but switched off, and
        requires --switched-off-by "what keeps it from players". merged: waits
        for the next release, whose shipped.py run makes it live)
        (branch requires --branch or is taken from git; blocked requires --blocker)
        (paused preserves its branch and requires --reason)
        (merged/live/done/dark is refused while the node's build output, simulators
        or worktree remain — see --teardown below; --keep-resources "<reason>"
        bypasses that gate and records the reason as evidence instead)
    claim.py <node-id> --teardown
        deletes the node's build output under Scratch/ironroad/<id> (at any
        depth up to 3) and, in its worktree, only a top-level `.build` or
        `DerivedData` that `git check-ignore` confirms is actually ignored
        there; skips and reports any directory a running process has open;
        removes the worktree with `git worktree remove` when it has no
        uncommitted, untracked or non-regenerable ignored files (a stray
        .env, tools/qa/data/, Secrets/, a nested worktree, ...) and is merged into
        origin/master; appends a `teardown YYYY-MM-DD: freed N.N GB; worktree
        removed|kept (<reason>)` evidence line. Cannot be combined with
        --release on the same call. See tools/roadmap/teardown.py.
        On the Mac's own disk it also clears ~/Library/Caches/ironroad-<id>
        and the simulators named "<id>" or "<id> ...", unless in use.
    claim.py --new <node-id> --area <area-id> --title "..." --size S|M|L \
             [--depends a,b] --summary "..." "what you are doing"
        adds the node (status active, claimed) in its area, after the nearest
        id before it in the alphabet
    claim.py --connect <node-id> --into <existing-node-id>
        adds <node-id> to <existing-node-id>'s depends, so a leaf node (e.g. a
        just-finished feature) becomes reachable from whatever gate names it
        as a dependency, without hand-editing the graph JSON
    claim.py --list [ready|active|blocked|<area code>]

Every write runs tools/roadmap/build_tech_tree.py, so the graph is validated
and both pages in this checkout match it. Commit the graph only: Git ignores
the pages. Standard library only.
"""

from __future__ import annotations

import datetime as dt
import json
import subprocess
import sys
from pathlib import Path

import teardown

ROOT = Path(__file__).resolve().parents[2]
GRAPH = ROOT / "docs" / "roadmap" / "tech-tree.json"
BUILD = ROOT / "tools" / "roadmap" / "build_tech_tree.py"


def load() -> dict:
    return json.loads(GRAPH.read_text(encoding="utf-8"))


def save(tree: dict) -> None:
    GRAPH.write_text(
        json.dumps(tree, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )


def branch() -> str:
    p = subprocess.run(
        ["git", "-C", str(ROOT), "rev-parse", "--abbrev-ref", "HEAD"],
        capture_output=True,
        text=True,
    )
    return p.stdout.strip()


def today() -> str:
    return dt.date.today().isoformat()


def rebuild() -> int:
    return subprocess.run([sys.executable, str(BUILD)], cwd=str(ROOT)).returncode


def find(tree: dict, nid: str) -> dict:
    for n in tree["nodes"]:
        if n["id"] == nid:
            return n
    sys.exit(f"no node '{nid}' in {GRAPH.relative_to(ROOT)}; try --list")


def do_list(tree: dict, what: str) -> int:
    nodes = tree["nodes"]
    by_id = {n["id"]: n for n in nodes}
    areas = {a["id"]: a for a in tree["areas"]}
    settled = {"live", "done", "dark", "merged", "branch"}
    if what == "ready":
        rows = [
            n
            for n in nodes
            if n["status"] in ("designed", "open")
            and all(by_id[d]["status"] in settled for d in n["depends"] if d in by_id)
        ]
    elif what in ("active", "blocked", "paused", "branch"):
        rows = [n for n in nodes if n["status"] == what]
    else:
        code = what.upper()
        rows = [n for n in nodes if areas[n["area"]]["code"] == code]
        if not rows:
            sys.exit(
                f"nothing matches '{what}': use ready, active, blocked or an area code "
                + "/".join(a["code"] for a in tree["areas"])
            )
    for n in rows:
        extra = (
            n.get("blocker")
            or n.get("pauseReason")
            or n.get("session")
            or n.get("branch")
            or ""
        )
        print(
            f"{areas[n['area']]['code']}  {n['id']:<26} {n['status']:<9} {n['size']}  {n['title']}"
            + (f"  · {extra}" if extra else "")
        )
    return 0


def main(argv: list[str]) -> int:
    if not argv:
        print(__doc__)
        return 2
    tree = load()

    if argv[0] == "--list":
        return do_list(tree, argv[1] if len(argv) > 1 else "ready")

    opts: dict[str, list[str]] = {}
    positional: list[str] = []
    i = 0
    while i < len(argv):
        a = argv[i]
        if a.startswith("--"):
            vals: list[str] = []
            i += 1
            while i < len(argv) and not argv[i].startswith("--"):
                vals.append(argv[i])
                i += 1
            opts[a] = vals
        else:
            positional.append(a)
            i += 1

    br = branch()
    if "--connect" in opts:
        if not opts["--connect"]:
            sys.exit(
                "--connect needs a node id: claim.py --connect <node-id> --into <existing-node-id>"
            )
        nid = opts["--connect"][0]
        into = opts.get("--into", [])
        if not into:
            sys.exit("--connect needs --into <existing-node-id>")
        target_id = into[0]
        node = find(tree, nid)
        target = find(tree, target_id)
        if node["id"] == target["id"]:
            sys.exit(f"{nid} cannot depend on itself")
        by_id = {n["id"]: n for n in tree["nodes"]}
        # A cycle would form if `nid` already (transitively) depends on
        # `target`: connecting it into target's depends would then make
        # target depend on nid, which depends on target. Walk `nid`'s own
        # depends closure and refuse before writing anything.
        seen: set[str] = set()
        stack = [nid]
        while stack:
            cur = stack.pop()
            for d in by_id.get(cur, {}).get("depends", []):
                if d == target_id:
                    sys.exit(
                        f"{nid} already depends on {target_id} (directly or transitively); "
                        "connecting it in would create a cycle"
                    )
                if d not in seen:
                    seen.add(d)
                    stack.append(d)
        depends = target.setdefault("depends", [])
        if nid in depends:
            print(f"{nid} is already in {target_id}.depends")
            return 0
        depends.append(nid)
        target["updated"] = today()
        save(tree)
        print(f"connected {nid} into {target_id}.depends")
        return rebuild()

    if "--new" in opts:
        nid = opts["--new"][0]
        teardown.validate_node_id(nid)
        if any(n["id"] == nid for n in tree["nodes"]):
            sys.exit(f"'{nid}' already exists; claim it instead")
        area = opts.get("--area", [None])[0]
        if area not in {a["id"] for a in tree["areas"]}:
            sys.exit(
                "--area must be one of " + ", ".join(a["id"] for a in tree["areas"])
            )
        # Written last, as every example has it, what you are doing lands in --summary.
        if not positional and len(opts.get("--summary", [])) > 1:
            positional.append(opts["--summary"].pop())
        if not positional:
            sys.exit(
                'say what you are doing: claim.py --new <id> ... "what you are doing"'
            )
        node = {
            "id": nid,
            "area": area,
            "title": " ".join(opts.get("--title", [nid])),
            "status": "active",
            "size": opts.get("--size", ["M"])[0],
            "summary": " ".join(opts.get("--summary", ["(summary to come)"])),
            "session": f"{br} — {positional[0]}",
            "depends": [d for d in ",".join(opts.get("--depends", [])).split(",") if d],
            "evidence": [],
            "updated": today(),
        }
        # Not at the end of the area: two branches that each added a card there
        # clashed in Git every time.
        lane = [n["id"] for n in tree["nodes"] if n["area"] == area]
        before = max((i for i in lane if i < nid), default=None)
        ids = [n["id"] for n in tree["nodes"]]
        at = ids.index(before) + 1 if before else ids.index(lane[0]) if lane else len(ids)
        tree["nodes"].insert(at, node)
        save(tree)
        print(f"added and claimed {nid} on {br}")
        return rebuild()

    if "--teardown" in opts and "--release" in opts:
        sys.exit(
            "--teardown and --release cannot be combined: run "
            f"`claim.py {positional[0] if positional else '<node-id>'} --teardown` first, "
            "then --release separately"
        )

    nid = positional[0]
    node = find(tree, nid)

    if "--teardown" in opts:
        result = teardown.run_teardown(nid)
        for p in result["skipped"]:
            print(f"kept (open, in use): {p}")
        for p in result["deleted"]:
            print(f"deleted: {p}")
        for p, msg in result.get("errors", []):
            print(f"error deleting {p}: {msg}")
        for p in result.get("mac_folder_left", []):
            print(f"kept (no build tool made it; move it to Scratch or delete it): {p}")
        for name in result.get("simulators_deleted", []):
            print(f"deleted simulator: {name}")
        for name, reason in result.get("simulators_kept", []):
            print(f"kept simulator {name}: {reason}")
        line = teardown.evidence_line(result, today())
        node.setdefault("evidence", []).append(line)
        node["updated"] = today()
        save(tree)
        print(line)
        return rebuild()

    if "--release" in opts:
        status = opts["--release"][0]
        if status not in {s["id"] for s in tree["statuses"]}:
            sys.exit(
                "--release must be one of "
                + ", ".join(s["id"] for s in tree["statuses"])
            )
        if status == "paused" and not opts.get("--reason"):
            sys.exit('a paused node needs --reason "checkpoint and next step"')
        if status == "dark" and not opts.get("--switched-off-by"):
            sys.exit('a switched-off node needs --switched-off-by "what keeps it from players"')
        finished = ("merged", "live", "done", "dark")
        keep_reason = None
        if "--keep-resources" in opts:
            keep_reason = " ".join(opts["--keep-resources"]).strip()
            if not keep_reason:
                sys.exit(
                    '--keep-resources needs a reason: --keep-resources "why the build stays"'
                )
            if status not in finished:
                sys.exit(
                    f"--keep-resources only applies to --release merged|live|done|dark, not '{status}'"
                )
        if status in finished and keep_reason is None:
            reasons = teardown.gate_status(nid)
            if reasons:
                sys.exit(
                    "Roadmap contract: teardown gate — "
                    + "; ".join(reasons)
                    + f". Run `python3 tools/roadmap/claim.py {nid} --teardown` first, or bypass "
                    f'with --keep-resources "<reason>".'
                )
            looked = [root / "ironroad" / nid for root in (teardown.SCRATCH_ROOT, teardown.WORKTREES_ROOT)]
            if not any(path.exists() for path in looked):
                print(
                    f"Neither {looked[0]} nor {looked[1]} exists. A worktree under another name was not "
                    "looked at: see `git worktree list`."
                )
            ids = {n["id"] for n in tree["nodes"]}
            try:
                unowned = [*map(str, teardown.unowned_mac_folders(ids)), *teardown.unowned_simulators(ids)]
            except teardown.SimulatorError as error:
                unowned = [f"(simulators not listed: {error})"]
            if unowned:
                print(
                    "Named after no item, so no teardown clears them. If any is this item's, delete it once "
                    f"nothing uses it: {', '.join(unowned)}"
                )
        previous_branch = (
            node.get("branch") or node.get("session", "").split(" — ", 1)[0] or br
        )
        node["status"] = status
        node.pop("session", None)
        if opts.get("--evidence"):
            node["evidence"] = sorted(
                set(node.get("evidence", [])) | set(opts["--evidence"])
            )
        if keep_reason is not None and status in finished:
            node.setdefault("evidence", []).append(
                f"teardown {today()}: kept resources — {keep_reason}"
            )
        if status in ("branch", "paused"):
            node["branch"] = opts.get(
                "--branch", [previous_branch if status == "paused" else br]
            )[0]
        else:
            node.pop("branch", None)
        if status == "blocked":
            if not opts.get("--blocker"):
                sys.exit('a blocked node needs --blocker "who: what"')
            node["blocker"] = " ".join(opts["--blocker"])
        else:
            node.pop("blocker", None)
        if status == "dark":
            node["switchedOffBy"] = " ".join(opts["--switched-off-by"])
        else:
            node.pop("switchedOffBy", None)
        if status == "paused":
            node["pauseReason"] = " ".join(opts["--reason"])
        else:
            node.pop("pauseReason", None)
        node["updated"] = today()
        save(tree)
        print(f"released {nid} -> {status}")
        return rebuild()

    if len(positional) < 2:
        sys.exit('say what you are doing: claim.py <node-id> "what you are doing"')
    if node["status"] in ("live", "done", "dark", "merged"):
        sys.exit(
            f"{nid} is already {node['status']}; claim a node that still has work in it, or --new"
        )
    node["status"] = "active"
    node["session"] = f"{br} — {positional[1]}"
    node.pop("pauseReason", None)
    node.pop("blocker", None)
    if "branch" in node:
        node["branch"] = br
    node["updated"] = today()
    save(tree)
    print(f"claimed {nid} on {br}")
    return rebuild()


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
