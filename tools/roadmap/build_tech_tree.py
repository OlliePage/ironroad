#!/usr/bin/env python3
"""Validate docs/roadmap/tech-tree.json and render docs/roadmap/tech-tree.html.

Standard library only. Exits non-zero, printing every finding, when the graph
is malformed, so a session that edits the JSON cannot publish a page whose
numbers are wrong.

    python3 tools/roadmap/build_tech_tree.py            # validate + render
    python3 tools/roadmap/build_tech_tree.py --check    # validate only
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DATA = ROOT / "docs" / "roadmap" / "tech-tree.json"
TEMPLATE = ROOT / "docs" / "roadmap" / "tech-tree.template.html"
OUTPUT = ROOT / "docs" / "roadmap" / "tech-tree.html"
PLACEHOLDER = "__TECH_TREE_DATA__"

SIZES = {"S": 1, "M": 2, "L": 3}


def load() -> dict:
    with DATA.open(encoding="utf-8") as fh:
        return json.load(fh)


def validate(tree: dict) -> list[str]:
    findings: list[str] = []
    statuses = {s["id"]: s for s in tree["statuses"]}
    areas = {a["id"] for a in tree["areas"]}
    nodes = tree["nodes"]
    by_id: dict[str, dict] = {}

    for node in nodes:
        nid = node.get("id", "<missing id>")
        if nid in by_id:
            findings.append(f"{nid}: duplicate id")
        by_id[nid] = node
        for key in ("area", "title", "status", "size", "summary", "depends", "evidence", "updated"):
            if key not in node:
                findings.append(f"{nid}: missing field '{key}'")
        if node.get("area") not in areas:
            findings.append(f"{nid}: unknown area '{node.get('area')}'")
        if node.get("status") not in statuses:
            findings.append(f"{nid}: unknown status '{node.get('status')}'")
        if node.get("size") not in SIZES:
            findings.append(f"{nid}: size must be S, M or L")
        status = node.get("status")
        if status in ("live", "merged", "branch") and not node.get("evidence"):
            findings.append(f"{nid}: a {status} node must cite evidence")
        if status == "blocked" and not node.get("blocker"):
            findings.append(f"{nid}: a blocked node must name its blocker")
        if status == "active" and not node.get("session"):
            findings.append(f"{nid}: an active node must name its session")
        if status == "branch" and not node.get("branch"):
            findings.append(f"{nid}: a branch node must name its branch")
        if node.get("area") == "goal" and not node.get("gate"):
            findings.append(f"{nid}: only gates may sit in the goal lane")

    for node in nodes:
        nid = node["id"]
        for dep in node.get("depends", []):
            if dep not in by_id:
                findings.append(f"{nid}: depends on unknown node '{dep}'")
            elif dep == nid:
                findings.append(f"{nid}: depends on itself")

    # Cycle check by DFS colouring.
    WHITE, GREY, BLACK = 0, 1, 2
    colour = {nid: WHITE for nid in by_id}

    def visit(nid: str, path: list[str]) -> None:
        colour[nid] = GREY
        for dep in by_id[nid].get("depends", []):
            if dep not in by_id:
                continue
            if colour[dep] == GREY:
                findings.append("cycle: " + " -> ".join(path + [nid, dep]))
            elif colour[dep] == WHITE:
                visit(dep, path + [nid])
        colour[nid] = BLACK

    for nid in by_id:
        if colour[nid] == WHITE:
            visit(nid, [])

    for tier, spec in tree.get("tiers", {}).items():
        for gate in spec["gates"]:
            if gate not in by_id:
                findings.append(f"tier {tier}: unknown gate '{gate}'")
            elif not by_id[gate].get("gate"):
                findings.append(f"tier {tier}: '{gate}' is not a gate node")

    for branch in tree.get("branches", []):
        for nid in branch.get("nodes", []):
            if nid not in by_id:
                findings.append(f"branch {branch['name']}: unknown node '{nid}'")

    return findings


def compute(tree: dict) -> dict:
    """Depth, completion and the frontier. Pure; the page reads these numbers."""
    statuses = {s["id"]: s for s in tree["statuses"]}
    by_id = {n["id"]: n for n in tree["nodes"]}
    depth: dict[str, int] = {}

    def node_depth(nid: str) -> int:
        if nid in depth:
            return depth[nid]
        deps = [d for d in by_id[nid].get("depends", []) if d in by_id]
        depth[nid] = 0 if not deps else 1 + max(node_depth(d) for d in deps)
        return depth[nid]

    for nid in by_id:
        node_depth(nid)

    dependents: dict[str, list[str]] = {nid: [] for nid in by_id}
    for node in tree["nodes"]:
        for dep in node.get("depends", []):
            if dep in dependents:
                dependents[dep].append(node["id"])

    def progress(node: dict) -> float | None:
        return statuses[node["status"]]["progress"]

    def completion(node_ids: list[str]) -> dict:
        weight = 0.0
        earned = 0.0
        counts = {s: 0 for s in statuses}
        for nid in node_ids:
            node = by_id[nid]
            counts[node["status"]] += 1
            p = progress(node)
            if p is None:
                continue
            w = SIZES[node["size"]]
            weight += w
            earned += w * p
        pct = round(100 * earned / weight) if weight else 0
        return {"percent": pct, "counts": counts, "weighted": weight}

    areas = {}
    for area in tree["areas"]:
        ids = [n["id"] for n in tree["nodes"] if n["area"] == area["id"]]
        areas[area["id"]] = completion(ids)

    settled = {"live", "merged", "branch"}
    frontier = []
    for node in tree["nodes"]:
        if node["status"] not in ("designed", "open"):
            continue
        deps = node.get("depends", [])
        if all(by_id[d]["status"] in settled for d in deps if d in by_id):
            frontier.append(node["id"])

    overall_ids = [n["id"] for n in tree["nodes"] if n["area"] != "goal"]
    return {
        "depth": depth,
        "maxDepth": max(depth.values()) if depth else 0,
        "dependents": dependents,
        "areas": areas,
        "overall": completion(overall_ids),
        "frontier": frontier,
        "active": [n["id"] for n in tree["nodes"] if n["status"] == "active"],
        "blocked": [n["id"] for n in tree["nodes"] if n["status"] == "blocked"],
    }


def render(tree: dict, computed: dict) -> str:
    template = TEMPLATE.read_text(encoding="utf-8")
    if PLACEHOLDER not in template:
        raise SystemExit(f"template lacks {PLACEHOLDER}")
    payload = json.dumps({"tree": tree, "computed": computed}, ensure_ascii=False)
    payload = payload.replace("</", "<\\/")  # never close the script tag early
    return template.replace(PLACEHOLDER, payload)


def main(argv: list[str]) -> int:
    tree = load()
    findings = validate(tree)
    if findings:
        print(f"tech-tree.json: {len(findings)} finding(s)")
        for f in findings:
            print("  -", f)
        return 1
    computed = compute(tree)
    o = computed["overall"]
    print(f"{len(tree['nodes'])} nodes, {len(tree['areas'])} areas, max depth {computed['maxDepth']}, "
          f"overall {o['percent']} %, frontier {len(computed['frontier'])}, "
          f"active {len(computed['active'])}, blocked {len(computed['blocked'])}")
    if "--check" in argv:
        return 0
    OUTPUT.write_text(render(tree, computed), encoding="utf-8")
    print(f"wrote {OUTPUT.relative_to(ROOT)} ({OUTPUT.stat().st_size // 1024} KB)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
