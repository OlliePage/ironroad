#!/usr/bin/env python3
"""Three-way merge a branch's roadmap into current master without losing other work.

Nodes merge by id and fields, not array position. Conflicting changes fail closed;
generated HTML is rebuilt afterwards. Does not modify the source worktree.
"""
from __future__ import annotations

import argparse
import copy
import json
import re
import subprocess
from pathlib import Path

MISSING = object()
GRAPH = "docs/roadmap/tech-tree.json"


def publication_base(root, branch, ours="HEAD", theirs="origin/master"):
    """Last successfully published branch snapshot, otherwise the ancestry base.

Roadmap-only commits are copied to master, not merged. The original ancestry
base therefore cannot distinguish our previously published new node from a
concurrent addition. Use the roadmap-only commit's source receipt instead.
"""
    def git(*args):
        return subprocess.check_output(["git", "-C", str(root), *args], text=True).strip()
    ancestry = git("merge-base", ours, theirs)
    records = git("log", "--format=%H%x00%B%x00", "--first-parent", theirs, "--", GRAPH).split("\0")
    for index in range(0, len(records) - 1, 2):
        receipt, body = records[index].strip(), records[index + 1]
        match = re.search(r"^From (.+) at ([0-9a-f]{7,64}); roadmap files only \(contract rule 5\)\.$", body, re.MULTILINE)
        if not match or match[1] != branch:
            continue
        try:
            source = git("rev-parse", "--verify", match[2] + "^{commit}")
        except subprocess.CalledProcessError:
            # The receipt names a commit this checkout never received: the
            # branch commit was rewritten, or never pushed, after its
            # roadmap-only copy reached master. It cannot serve as a base,
            # so look further back rather than aborting the publication.
            continue
        ancestor = subprocess.run(["git", "-C", str(root), "merge-base", "--is-ancestor", source, ours],
                                  capture_output=True).returncode == 0
        # Copies made before 28 December 2026 carry the two built pages as well.
        paths = set(git("diff-tree", "--no-commit-id", "--name-only", "-r", receipt).splitlines())
        if ancestor and paths and paths <= {GRAPH, "docs/roadmap/index.html", "docs/roadmap/tech-tree.html"}:
            # When master has been merged into the branch since this
            # publication, the ancestry base descends from the roadmap-only
            # copy and so already carries the published snapshot plus
            # everything master received after it (other sessions' releases
            # of the same node included); it is the newer common state.
            superseded = subprocess.run(["git", "-C", str(root), "merge-base", "--is-ancestor", receipt, ancestry],
                                        capture_output=True).returncode == 0
            return ancestry if superseded else source
    return ancestry


def merge(base, ours, theirs, path="graph"):
    if ours == theirs or theirs == base:
        return copy.deepcopy(ours) if ours is not MISSING else MISSING
    if ours == base:
        return copy.deepcopy(theirs) if theirs is not MISSING else MISSING
    if all(isinstance(v, dict) for v in (base, ours, theirs)):
        result = {}
        for key in dict.fromkeys([*theirs, *ours, *base]):
            value = merge(base.get(key, MISSING), ours.get(key, MISSING),
                          theirs.get(key, MISSING), f"{path}.{key}")
            if value is not MISSING:
                result[key] = value
        return result
    if path == "graph.nodes" and all(isinstance(v, list) for v in (base, ours, theirs)):
        maps = []
        for rows in (base, ours, theirs):
            indexed = {row["id"]: row for row in rows}
            if len(indexed) != len(rows):
                raise ValueError("duplicate node id")
            maps.append(indexed)
        combined = merge(*maps, path="nodes")
        # Master's order, with each local addition after the card it follows on the
        # branch. Anywhere else, the branch would hold it twice after joining master.
        ours_ids, order = list(maps[1]), [nid for nid in maps[2] if nid in combined]
        for before, nid in zip([None, *ours_ids], ours_ids):
            if nid in combined and nid not in maps[2]:
                order.insert(order.index(before) + 1 if before in order else len(order), nid)
        return [combined[nid] for nid in order]
    if path == "graph.meta.asOf" and all(isinstance(v, str) for v in (ours, theirs)):
        return max(ours, theirs)
    raise ValueError(f"concurrent roadmap conflict at {path}; reconcile explicitly, then retry")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--base")
    parser.add_argument("--branch", default="")
    parser.add_argument("--ours", default="HEAD")
    parser.add_argument("--theirs", default="origin/master")
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    def read(ref):
        return json.loads(subprocess.check_output(
            ["git", "-C", str(args.root), "show", f"{ref}:{GRAPH}"], text=True))
    try:
        base = args.base or publication_base(args.root, args.branch, args.ours, args.theirs)
        result = merge(read(base), read(args.ours), read(args.theirs))
    except ValueError as exc:
        parser.exit(2, f"merge_graph: {exc}\n")
    args.out.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
