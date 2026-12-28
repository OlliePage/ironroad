#!/usr/bin/env python3
"""Validate docs/roadmap/tech-tree.json and render the tech-tree page.

Standard library only. Exits non-zero, printing every finding, when the graph
is malformed, so an agent that edits the JSON cannot publish a page whose
numbers are wrong.

Outputs, neither kept in Git (every branch that moved a card clashed in both):
  docs/roadmap/index.html      the standalone page GitHub Pages serves
  docs/roadmap/tech-tree.html  the same page as an Artifact fragment (no
                               doctype/head/body; the Artifact host adds them)

    python3 tools/roadmap/build_tech_tree.py            # validate + render
    python3 tools/roadmap/build_tech_tree.py --check    # validate, write nothing

A fresh checkout has no pages, and joining master leaves yours behind the graph:
run the first command before reading or publishing one.

The published page also carries an update log (who changed the graph, in which
commit and pull request, how long ago, and what moved), computed from git:

    python3 tools/roadmap/build_tech_tree.py --history origin/master --out DIR [--root REPO] [--limit 20]

The page also carries a burn-up: finished and total size points after every
change to the graph on that ref, whose ratio is the headline percentage, so a day
that finishes work while adding scope is still visible. Its card counts give the
finished and added figures beside the percentage.

A page built in a working tree, which is what the private page shows, takes both
from the commit of master this checkout is built on, then adds its own graph as
the newest point. publish_pages.sh names master itself with --history.
"""
from __future__ import annotations

import json
import re
import subprocess
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DATA = ROOT / "docs" / "roadmap" / "tech-tree.json"
TEMPLATE = ROOT / "docs" / "roadmap" / "tech-tree.template.html"
FRAGMENT = ROOT / "docs" / "roadmap" / "tech-tree.html"
STANDALONE = ROOT / "docs" / "roadmap" / "index.html"
GRAPH_REL = "docs/roadmap/tech-tree.json"
PAGES_REL = ("docs/roadmap/index.html", "docs/roadmap/tech-tree.html")
PLACEHOLDER = "__TECH_TREE_DATA__"
BODY_START = '<div class="page">'

SIZES = {"S": 1, "M": 2, "L": 3}
# Built, whether or not a player has it yet: what later work may stand on.
SETTLED = {"live", "done", "dark", "merged", "branch"}
FINISHED = ("live", "done", "dark", "merged")  # the page's "Finished" group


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
        if status in SETTLED and not node.get("evidence"):
            findings.append(f"{nid}: a {status} node must cite evidence")
        if status == "dark" and not node.get("switchedOffBy"):
            findings.append(f"{nid}: a switched-off node must say what keeps it from players (switchedOffBy)")
        if status == "blocked" and not node.get("blocker"):
            findings.append(f"{nid}: a blocked node must name its blocker")
        if status == "active" and not node.get("session"):
            findings.append(f"{nid}: an active node must name its session")
        if status == "branch" and not node.get("branch"):
            findings.append(f"{nid}: a branch node must name its branch")
        if status == "paused":
            if not node.get("branch") or not node.get("pauseReason"):
                findings.append(f"{nid}: a paused node must name its preserved branch and next step")
            if node.get("session"):
                findings.append(f"{nid}: a paused node cannot retain an active session claim")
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

    # Full-game scope may not silently fall off every path to the shipping goal.
    # Historical/developer-only work needs an explicit, reviewable exemption.
    if tree.get("meta", {}).get("releaseCoverageRequired"):
        reachable = set()
        def upstream(nid):
            if nid in reachable or nid not in by_id:
                return
            reachable.add(nid)
            for dep in by_id[nid].get("depends", []):
                upstream(dep)
        upstream("go-prod-ready")
        for node in nodes:
            required = node.get("releaseRequired") or node.get("area") != "quality"
            if required and node.get("status") != "out" and node["id"] not in reachable:
                exempt = node.get("releaseExemption")
                if node.get("releaseRequired") or not isinstance(exempt, str) or not exempt.strip():
                    findings.append(f"{node['id']}: no path to go-prod-ready; connect the deliverable or explain releaseExemption")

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
        exact = round(100 * earned / weight, 1) if weight else 0.0
        return {"percent": pct, "exact": exact, "counts": counts, "weighted": weight, "earned": round(earned, 2)}

    areas = {}
    for area in tree["areas"]:
        ids = [n["id"] for n in tree["nodes"] if n["area"] == area["id"]]
        areas[area["id"]] = completion(ids)

    frontier = []
    for node in tree["nodes"]:
        if node["status"] not in ("designed", "open"):
            continue
        deps = node.get("depends", [])
        if all(by_id[d]["status"] in SETTLED for d in deps if d in by_id):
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


# ------------------------------------------------------------------ history

def git(root: Path, *args: str) -> str:
    try:
        p = subprocess.run(["git", "-C", str(root), *args], capture_output=True, text=True, timeout=30)
        return p.stdout if p.returncode == 0 else ""
    except Exception:
        return ""


def graph_at(root: Path, ref: str) -> dict | None:
    out = git(root, "show", f"{ref}:{GRAPH_REL}")
    if not out:
        return None
    try:
        return json.loads(out)
    except json.JSONDecodeError:
        return None


def percent_of(tree: dict | None) -> float | None:
    if not tree:
        return None
    try:
        return compute(tree)["overall"]["exact"]
    except Exception:
        return None


def diff_graph(old: dict | None, new: dict | None) -> list[dict]:
    """A reader's diff: which nodes moved, were added, claimed, released or re-blocked."""
    o = {n["id"]: n for n in (old or {}).get("nodes", [])}
    nw = {n["id"]: n for n in (new or {}).get("nodes", [])}
    changes: list[dict] = []

    def add(kind: str, node: dict, text: str) -> None:
        changes.append({"kind": kind, "id": node.get("id", ""), "title": node.get("title", node.get("id", "")), "text": text})

    for nid, b in nw.items():
        a = o.get(nid)
        if a is None:
            add("added", b, f"added as {b.get('status', '?')}")
            continue
        if a.get("status") != b.get("status"):
            add("status", b, f"{a.get('status')} → {b.get('status')}")
        if a.get("session") != b.get("session"):
            if b.get("session"):
                add("claimed", b, f"claimed: {b['session']}")
            else:
                add("released", b, "claim released")
        if a.get("blocker") != b.get("blocker"):
            if b.get("blocker"):
                add("blocker", b, f"blocker: {b['blocker']}")
            elif b.get("status") == a.get("status"):
                add("blocker", b, "blocker cleared")
        ev_a, ev_b = set(a.get("evidence", [])), set(b.get("evidence", []))
        if ev_b - ev_a:
            add("evidence", b, f"+{len(ev_b - ev_a)} evidence: " + ", ".join(sorted(ev_b - ev_a)[:3]))
        edited = [k for k in ("title", "summary", "depends", "size", "area") if a.get(k) != b.get(k)]
        if edited:
            add("edited", b, "edited: " + ", ".join(edited))
    for nid, a in o.items():
        if nid not in nw:
            add("removed", a, "removed")

    om, nm = (old or {}).get("meta", {}), (new or {}).get("meta", {})
    for key in sorted(set(om) | set(nm)):
        if key in ("asOf", "master", "note"):
            continue
        if om.get(key) != nm.get(key):
            changes.append({"kind": "meta", "id": "", "title": f"meta.{key}", "text": f"set to {nm.get(key)}" if nm.get(key) else "removed"})

    order = {"status": 0, "added": 1, "claimed": 2, "released": 3, "blocker": 4, "removed": 5, "evidence": 6, "edited": 7, "meta": 8}
    changes.sort(key=lambda c: order.get(c["kind"], 9))
    return changes


def summarise(changes: list[dict], pct_from: float | None, pct_to: float | None) -> str:
    counts = {}
    for c in changes:
        counts[c["kind"]] = counts.get(c["kind"], 0) + 1
    bits = []
    for kind, word in (("status", "moved"), ("added", "added"), ("claimed", "claimed"), ("released", "released"),
                       ("blocker", "re-blocked"), ("removed", "removed")):
        if counts.get(kind):
            bits.append(f"{counts[kind]} {word}")
    if not bits and (counts.get("evidence") or counts.get("edited") or counts.get("meta")):
        bits.append("details edited")
    if pct_from is not None and pct_to is not None and pct_from != pct_to:
        bits.append(f"{pct_from:.1f} → {pct_to:.1f} %")
    return " · ".join(bits) if bits else "no node changes"


def history(root: Path, ref: str, limit: int) -> list[dict]:
    """One entry per first-parent commit on `ref` that changed the graph."""
    fmt = "%H%x1f%h%x1f%an%x1f%aI%x1f%s%x1f%b%x1f%P%x1e"
    out = git(root, "log", "--first-parent", f"-n{limit}", f"--format={fmt}", ref, "--", GRAPH_REL)
    entries: list[dict] = []
    for record in out.split("\x1e"):
        record = record.strip("\n")
        if not record.strip():
            continue
        parts = record.split("\x1f")
        if len(parts) < 7:
            continue
        full, short, author, date, subject, body, parents = parts[:7]
        parent = parents.split()[0] if parents.split() else None
        old = graph_at(root, parent) if parent else None
        new = graph_at(root, full)
        rng = f"{parent}..{full}" if parent else full
        bodies = git(root, "log", "--format=%B%x1e", rng, "--", GRAPH_REL) if parent else body
        agents = sorted({m.strip() for m in re.findall(r"^Co-Authored-By:\s*([^<\n]+?)\s*<", bodies, re.M)})
        sessions = sorted({m for m in re.findall(r"^Claude-Session:\s*(\S+)", bodies, re.M)})
        commits = len([b for b in bodies.split("\x1e") if b.strip()]) if parent else 1
        m = re.match(r"Merge pull request #(\d+) from [^/\s]+/(\S+)", subject)
        pr = int(m.group(1)) if m else None
        branch = m.group(2) if m else None
        title = subject
        if m:
            first_body_line = next((ln.strip() for ln in body.splitlines() if ln.strip()), "")
            title = first_body_line or subject
        changes = diff_graph(old, new)
        pct_from, pct_to = percent_of(old), percent_of(new)
        entries.append({
            "hash": short, "fullHash": full, "author": author, "date": date, "title": title,
            "pr": pr, "branch": branch, "agents": agents, "sessions": sessions, "commits": commits,
            "changes": changes, "percentFrom": pct_from, "percentTo": pct_to,
            "summary": summarise(changes, pct_from, pct_to),
        })
    return entries


# ------------------------------------------------------------------ burn-up

# Every change this recent keeps its own point; older history keeps the last
# point of each hour, so the page stays small while the roadmap's history grows.
BURNUP_DETAIL = timedelta(hours=48)


def graphs_at(root: Path, refs: list[str]) -> list[dict | None]:
    """The graph at each ref, read one at a time through a single `git cat-file
    --batch` process, so only one version of the graph is held in memory."""
    graphs: list[dict | None] = []
    if not refs:
        return graphs
    try:
        with subprocess.Popen(["git", "-C", str(root), "cat-file", "--batch"], stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE, stderr=subprocess.DEVNULL) as proc:
            for ref in refs:
                proc.stdin.write(f"{ref}:{GRAPH_REL}\n".encode())
                proc.stdin.flush()
                header = proc.stdout.readline().split()
                if len(header) != 3:  # "<name> missing", or git has stopped
                    graphs.append(None)
                    continue
                body = proc.stdout.read(int(header[2]) + 1)[:-1]  # the object, then its newline
                try:
                    graphs.append(json.loads(body))
                except json.JSONDecodeError:
                    graphs.append(None)
            proc.stdin.close()
    except (OSError, ValueError):
        pass
    return graphs + [None] * (len(refs) - len(graphs))


def thin_points(points: list[dict]) -> list[dict]:
    """Keep the first point, every point within BURNUP_DETAIL of the newest, and
    before that only the last point of each hour."""
    times = [datetime.fromisoformat(p["t"]) for p in points]

    def hour(t: datetime) -> datetime:
        return t.astimezone(timezone.utc).replace(minute=0, second=0, microsecond=0)

    recent = times[-1] - BURNUP_DETAIL if times else None
    return [p for i, (p, t) in enumerate(zip(points, times))
            if i == 0 or i == len(points) - 1 or t >= recent or hour(times[i + 1]) != hour(t)]


def burnup(root: Path, ref: str) -> dict | None:
    """Finished and total size points after each first-parent change to the graph
    on `ref`, oldest first. The page's percentage is the ratio of the two. Commits
    are thinned by date before any graph is read, so publishing stays quick while
    the roadmap's history grows."""
    out = git(root, "log", "--first-parent", "--format=%H%x1f%h%x1f%cI", ref, "--", GRAPH_REL)
    commits: list[dict] = []
    previous: tuple[datetime, str] | None = None
    for line in reversed(out.splitlines()):
        if line.count("\x1f") != 2:
            continue
        full, short, date = line.split("\x1f")
        when = datetime.fromisoformat(date)
        if previous and when < previous[0]:
            when, date = previous  # a commit dated before its parent must not run the line backwards
        previous = (when, date)
        commits.append({"t": date, "full": full, "hash": short})
    commits = thin_points(commits)
    points: list[dict] = []
    for commit, tree in zip(commits, graphs_at(root, [c["full"] for c in commits])):
        if not tree:
            continue
        try:
            overall = compute(tree)["overall"]
        except Exception:
            continue
        points.append(point(commit["t"], commit["hash"], overall))
    return {"points": points} if points else None


def point(when: str, name: str, overall: dict) -> dict:
    counts = overall["counts"]
    return {"t": when, "hash": name, "total": overall["weighted"], "done": overall["earned"], "pct": overall["exact"],
            "cards": sum(n for status, n in counts.items() if status != "out"),
            "finished": sum(counts.get(status, 0) for status in FINISHED)}


def with_this_copy(series: dict | None, overall: dict) -> dict | None:
    """The burn-up up to master, then the graph in this checkout if it has moved on."""
    if not series:
        return None
    now = point(datetime.now(timezone.utc).isoformat(timespec="seconds"), "this copy", overall)
    last = series["points"][-1]
    if all(now[k] == last[k] for k in now if k not in ("t", "hash")):
        return series
    return {"points": [*series["points"], now]}


# ------------------------------------------------------------------ render

def render(tree: dict, computed: dict) -> tuple[str, str]:
    """Return (fragment, standalone). The fragment is the template with the data
    filled in; the standalone wraps it in a complete HTML document for Pages."""
    template = TEMPLATE.read_text(encoding="utf-8")
    if PLACEHOLDER not in template:
        raise SystemExit(f"template lacks {PLACEHOLDER}")
    if BODY_START not in template:
        raise SystemExit(f"template lacks {BODY_START!r}, which splits head from body")
    payload = json.dumps({"tree": tree, "computed": computed}, ensure_ascii=False)
    payload = payload.replace("</", "<\\/")  # never close the script tag early
    fragment = template.replace(PLACEHOLDER, payload)
    head, body = fragment.split(BODY_START, 1)
    standalone = (
        '<!doctype html>\n<html lang="en-GB">\n<head>\n'
        '<meta charset="utf-8">\n'
        '<meta name="viewport" content="width=device-width, initial-scale=1">\n'
        '<meta name="description" content="Ironroad production roadmap: eleven areas, nine gates, '
        'every node\'s status, branch and blocker.">\n'
        '<meta name="robots" content="noindex, nofollow">\n'
        f"{head.strip()}\n</head>\n<body>\n{BODY_START}{body.rstrip()}\n</body>\n</html>\n"
    )
    return fragment, standalone


def for_an_old_script() -> bool:
    """Is a push_roadmap_to_master.sh from before 28 December 2026 running this? It lists
    both pages in its checkout of master, builds here, then stops where Git says only
    that they are ignored. This is the last place that can tell its owner what to do.
    While master still keeps the pages, that script works."""
    listed = git(ROOT, "sparse-checkout", "list").splitlines()
    return all(f"/{page}" in listed for page in PAGES_REL) and not git(ROOT, "ls-files", "--", *PAGES_REL)


def parse_args(argv: list[str]) -> dict:
    opts = {"check": False, "history": None, "out": None, "root": ROOT, "limit": 20}
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == "--check":
            opts["check"] = True
        elif a == "--history":
            i += 1
            opts["history"] = argv[i] if i < len(argv) and not argv[i].startswith("--") else "HEAD"
            if opts["history"] == "HEAD" and (i >= len(argv) or argv[i].startswith("--")):
                i -= 1
        elif a == "--out":
            i += 1
            opts["out"] = Path(argv[i])
        elif a == "--root":
            i += 1
            opts["root"] = Path(argv[i])
        elif a == "--limit":
            i += 1
            opts["limit"] = int(argv[i])
        else:
            raise SystemExit(f"unknown argument {a}")
        i += 1
    if opts["check"] and (opts["history"] or opts["out"]):
        raise SystemExit("--check writes nothing, so it takes neither --history nor --out")
    return opts


def main(argv: list[str]) -> int:
    opts = parse_args(argv)
    if for_an_old_script():
        print("This branch was cut before the two built roadmap pages left Git, so its own script cannot reach master. "
              "Nothing was pushed. Join master, then run it again:\n"
              "  git merge origin/master\n"
              "Mend any other conflict, then:\n"
              f"  git rm -q --cached --ignore-unmatch {' '.join(PAGES_REL)} && git commit --no-edit\n"
              "More in docs/roadmap/README.md on master, under 'When two branches move cards'.", file=sys.stderr)
        return 1
    try:
        tree = load()
    except json.JSONDecodeError as error:
        print(f"tech-tree.json: not valid JSON, perhaps a join left its markers in: {error}")
        return 1
    findings = validate(tree)
    if findings:
        print(f"tech-tree.json: {len(findings)} finding(s)")
        for f in findings:
            print("  -", f)
        return 1
    # Worked out here because a date kept in the graph clashed whenever two
    # branches moved cards on different days.
    tree["meta"]["asOf"] = max(node["updated"] for node in tree["nodes"])
    computed = compute(tree)
    # Where this checkout left master: a later master would hold cards this graph lacks.
    ref = opts["history"] or (None if opts["check"] else
                              git(opts["root"], "merge-base", "HEAD", "refs/remotes/origin/master").strip() or None)
    computed["history"] = history(opts["root"], ref, opts["limit"]) if ref else []
    computed["historyRef"] = ref
    computed["burnup"] = burnup(opts["root"], ref) if ref else None
    if not opts["history"]:
        computed["burnup"] = with_this_copy(computed["burnup"], computed["overall"])
    o = computed["overall"]
    print(f"{len(tree['nodes'])} nodes, {len(tree['areas'])} areas, max depth {computed['maxDepth']}, "
          f"overall {o['exact']:.1f} %, frontier {len(computed['frontier'])}, "
          f"active {len(computed['active'])}, blocked {len(computed['blocked'])}"
          + (f", history {len(computed['history'])} update(s) from {opts['history']}" if opts["history"] else ""))
    fragment, standalone = render(tree, computed)
    if opts["check"]:
        print("the graph is valid and its pages build")
        return 0
    frag_path, page_path = FRAGMENT, STANDALONE
    if opts["out"]:
        opts["out"].mkdir(parents=True, exist_ok=True)
        frag_path, page_path = opts["out"] / "tech-tree.html", opts["out"] / "index.html"
    frag_path.write_text(fragment, encoding="utf-8")
    page_path.write_text(standalone, encoding="utf-8")
    print(f"wrote {frag_path} ({frag_path.stat().st_size // 1024} KB) and {page_path} ({page_path.stat().st_size // 1024} KB)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
