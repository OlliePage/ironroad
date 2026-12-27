#!/usr/bin/env python3
"""Move finished cards to live after a release.

    shipped.py --app-commit <sha> --server-commit <sha> --label "Server v42, TestFlight build 3611"
        every card that was `merged` in both commits becomes `live`, and the
        page names the release. Give what each half runs now, also when only
        one of them was released: a card may need both
    ... --switched-off ID "what keeps it from players"   (repeatable)
        released, but players cannot reach it: `dark` instead of `live`
    ... --behind-the-scenes ID [ID ...]
        never reaches a player (a test, tool, plan or art source): `done`
    ... --also ID [ID ...]
        cards players do have that the rule above leaves out: one that needs
        only the newer half, or whose status reached master after its code
    ... --dry-run
        print the moves and write nothing

A release never moved the cards it shipped, so by 27 December 2026 the public
page called 255 finished cards "merged, not live" although every one of them was
in that day's release or never needed one. Run this in the receipt step of every
release (docs/operations/production-runbook.md, "A release in 20 minutes").
Safe to run twice. Standard library only.
"""
from __future__ import annotations

import argparse
import json
import subprocess
import sys

import claim


def git(*args: str) -> str:
    return subprocess.run(["git", "-C", str(claim.ROOT), *args], capture_output=True, text=True, check=True).stdout.strip()


def ship(tree: dict, app: dict, server: dict, *, label: str, commit: str, date: str,
         switched_off: dict[str, str] | None = None, behind: set[str] | None = None,
         also: set[str] | None = None) -> tuple[list[tuple[str, str]], list[str]]:
    """Changes `tree` in place. Returns (moves, merged cards that were left alone)."""
    switched_off, behind, also = switched_off or {}, behind or set(), also or set()
    nodes = {n["id"]: n for n in tree["nodes"]}
    named = set(switched_off) | behind | also
    if len(named) != len(switched_off) + len(behind) + len(also):
        raise ValueError("a card may be named once only")
    for nid in sorted(named):
        if nid not in nodes:
            raise ValueError(f"no card '{nid}'")
        if nodes[nid]["status"] not in ("merged", "live", "dark", "done"):
            raise ValueError(f"{nid} is {nodes[nid]['status']}; release it to merged first")
    # Cards already past merged in the older half still count as in it.
    app_has, server_has = ({n["id"] for n in half["nodes"] if n["status"] in ("merged", "live", "dark", "done")}
                           for half in (app, server))
    in_release = app_has & server_has
    moves, left = [], []
    for nid, node in nodes.items():
        if nid in switched_off:
            status = "dark"
        elif nid in behind:
            status = "done"
        elif nid in also or (node["status"] == "merged" and nid in in_release):
            status = "live"
        else:
            if node["status"] == "merged":
                left.append(nid)
            continue
        reason = switched_off.get(nid)
        if node["status"] == status and node.get("switchedOffBy") == reason:
            continue
        node["status"] = status
        node.pop("switchedOffBy", None)
        if reason:
            node["switchedOffBy"] = reason
        node["updated"] = claim.today()
        moves.append((nid, status))
    tree["meta"]["release"] = {"label": label, "commit": commit, "date": date}
    return moves, left


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--app-commit", required=True, help="what the newest TestFlight build was made from")
    parser.add_argument("--server-commit", required=True, help="what the live server was built from")
    parser.add_argument("--label", required=True)
    parser.add_argument("--date", default=claim.today(), help="YYYY-MM-DD, today unless the release was earlier")
    parser.add_argument("--switched-off", nargs=2, action="append", default=[], metavar=("ID", "WHY"))
    parser.add_argument("--behind-the-scenes", nargs="+", default=[], metavar="ID")
    parser.add_argument("--also", nargs="+", default=[], metavar="ID")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args(argv)
    commits, graphs = [], []
    for name in (args.app_commit, args.server_commit):
        try:
            commit = git("rev-parse", "--verify", name + "^{commit}")
            git("merge-base", "--is-ancestor", commit, "origin/master")
        except subprocess.CalledProcessError:
            sys.exit(f"{name} is not a commit on origin/master; fetch, then name the released commit")
        commits.append(commit[:9])
        graphs.append(json.loads(git("show", f"{commit}:docs/roadmap/tech-tree.json")))
    tree = claim.load()
    try:
        moves, left = ship(tree, *graphs, label=args.label, commit=" / ".join(dict.fromkeys(commits)), date=args.date,
                           switched_off=dict(args.switched_off), behind=set(args.behind_the_scenes), also=set(args.also))
    except ValueError as error:
        sys.exit(str(error))
    for nid, status in moves:
        print(f"{status:<5} {nid}")
    print(f"{len(moves)} cards moved for {args.label}.")
    if left:
        print("Merged, but not in both the app and the server. Name any that players do have with --also: " + ", ".join(left))
    if args.dry_run:
        print("Dry run: nothing written.")
        return 0
    claim.save(tree)
    return claim.rebuild()


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
