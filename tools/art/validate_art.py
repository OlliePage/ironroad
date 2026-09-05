"""Conformance checks for the art pipeline contract (docs/art/art-pipeline-contract.md §8).

Run:  python tools/art/validate_art.py [repo_root]
Exit status is non-zero when any row fails. Each check returns a list of
breach strings; an empty list is a pass.
"""
from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

ORIGINS = {"USER", "AI"}
STATUSES = {"in build", "proposed", "rejected", "anchor"}
SUPERSEDED = re.compile(r"^superseded by (AD-\d{3})$")
ROW_ID = re.compile(r"^AD-(\d{3})$")
DATE = re.compile(r"^\d{4}-\d{2}-\d{2}$")
OUT_HEADER = re.compile(r"^#\s*out:\s*(\S.*?)\s*$", re.MULTILINE)
SCORE_ROW = re.compile(r"^\|\s*(\d+)\s*\|\s*([^|]+?)\s*\|(.*)$")
RENDER_SUFFIXES = {".png", ".jpg", ".jpeg", ".webp"}


def _rel(root: Path, path: Path) -> str:
    return path.relative_to(root).as_posix()


def check_concept_sidecars(root: Path) -> list[str]:
    """T-ART-01: every concept PNG has a prompt sidecar whose references exist."""
    breaches: list[str] = []
    concepts = root / "design" / "concepts"
    if not concepts.exists():
        return breaches
    for png in sorted(concepts.rglob("*.png")):
        sidecar = png.with_suffix(".prompt.txt")
        if not sidecar.exists():
            breaches.append(f"T-ART-01 {_rel(root, png)}: no {sidecar.name} sidecar")
            continue
        text = sidecar.read_text(encoding="utf-8")
        if not re.search(r"^prompt:\s*\S", text, re.MULTILINE | re.IGNORECASE):
            breaches.append(f"T-ART-01 {_rel(root, sidecar)}: no 'prompt:' line")
        for m in re.finditer(r"^(?:image|reference)\s*\d*:\s*(\S.*?)\s*$", text, re.MULTILINE | re.IGNORECASE):
            ref = m.group(1)
            if not (root / ref).exists():
                breaches.append(f"T-ART-01 {_rel(root, sidecar)}: reference {ref} does not exist")
    return breaches


def check_blender_scripts(root: Path) -> list[str]:
    """T-ART-02: every Blender script declares '# out:' and its output exists."""
    breaches: list[str] = []
    for script in sorted(root.glob("tools/*/blender/*.py")):
        if script.name.startswith("_") or script.name == "conftest.py":
            continue
        text = script.read_text(encoding="utf-8")
        outs = OUT_HEADER.findall(text)
        if not outs:
            breaches.append(f"T-ART-02 {_rel(root, script)}: no '# out:' header")
            continue
        for out in outs:
            if not (root / out).exists():
                breaches.append(f"T-ART-02 {_rel(root, script)}: declared output {out} does not exist")
    return breaches


def parse_decision_log(text: str) -> list[dict[str, str]]:
    rows: list[dict[str, str]] = []
    for line in text.splitlines():
        if not line.startswith("| AD-"):
            continue
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if len(cells) != 6:
            rows.append({"id": cells[0] if cells else "?", "malformed": line})
            continue
        rows.append(dict(zip(("id", "date", "decision", "origin", "status", "evidence"), cells)))
    return rows


def check_decision_log(root: Path) -> list[str]:
    """T-ART-03: ids in sequence, dates, origins and statuses valid, supersessions resolvable."""
    breaches: list[str] = []
    log = root / "docs" / "art" / "decision-log.md"
    if not log.exists():
        return ["T-ART-03 docs/art/decision-log.md is missing"]
    rows = parse_decision_log(log.read_text(encoding="utf-8"))
    if not rows:
        return ["T-ART-03 decision log has no rows"]
    ids: list[str] = []
    for row in rows:
        rid = row["id"]
        if "malformed" in row:
            breaches.append(f"T-ART-03 {rid}: row does not have six cells")
            continue
        ids.append(rid)
        if not ROW_ID.match(rid):
            breaches.append(f"T-ART-03 {rid}: id is not AD-nnn")
        if not DATE.match(row["date"]):
            breaches.append(f"T-ART-03 {rid}: date {row['date']!r} is not YYYY-MM-DD")
        if row["origin"] not in ORIGINS:
            breaches.append(f"T-ART-03 {rid}: origin {row['origin']!r} is not USER or AI")
        status = row["status"]
        if status not in STATUSES and not SUPERSEDED.match(status):
            breaches.append(f"T-ART-03 {rid}: status {status!r} is not in the §2.6 list")
        if not row["decision"]:
            breaches.append(f"T-ART-03 {rid}: empty decision")
    for n, rid in enumerate(ids, start=1):
        m = ROW_ID.match(rid)
        if m and int(m.group(1)) != n:
            breaches.append(f"T-ART-03 {rid}: expected AD-{n:03d} at position {n}")
    known = set(ids)
    for row in rows:
        m = SUPERSEDED.match(row.get("status", ""))
        if m and m.group(1) not in known:
            breaches.append(f"T-ART-03 {row['id']}: superseded by unknown {m.group(1)}")
        if m and m.group(1) == row["id"]:
            breaches.append(f"T-ART-03 {row['id']}: supersedes itself")
    return breaches


def parse_score_sheet(text: str) -> list[tuple[int, str, list[int]]]:
    """Return (number, attribute, scores) for every score row of a critique."""
    rows: list[tuple[int, str, list[int]]] = []
    for line in text.splitlines():
        m = SCORE_ROW.match(line.strip())
        if not m:
            continue
        rest = [c.strip() for c in m.group(3).strip().strip("|").split("|")]
        scores: list[int] = []
        for cell in rest:
            if re.fullmatch(r"\d+", cell):
                scores.append(int(cell))
            else:
                break
        if scores:
            rows.append((int(m.group(1)), m.group(2), scores))
    return rows


def rubric_attributes(root: Path, cls: str) -> list[str]:
    rubric = (root / "docs" / "art" / "critique-rubric.md").read_text(encoding="utf-8")
    headings = {"character": "## Character", "world": "## World", "icon": "## Icon"}
    start = rubric.find(headings[cls])
    if start < 0:
        return []
    end = rubric.find("\n## ", start + 1)
    section = rubric[start:end if end > 0 else None]
    names: list[str] = []
    for line in section.splitlines():
        m = re.match(r"^\|\s*(\d+)\s*\|\s*([^|]+?)\s*\|", line)
        if m:
            names.append(m.group(2))
    return names


def check_reviews(root: Path) -> list[str]:
    """T-ART-04: a critique sits beside in-game renders and scores every rubric attribute 0–10."""
    breaches: list[str] = []
    reviews = root / "design" / "reviews"
    if not reviews.exists():
        return breaches
    for critique in sorted(reviews.glob("*/critique.md")):
        folder = critique.parent
        renders = [p for p in folder.iterdir() if p.suffix.lower() in RENDER_SUFFIXES]
        if not renders:
            breaches.append(f"T-ART-04 {_rel(root, folder)}: critique without an in-game render")
        text = critique.read_text(encoding="utf-8")
        m = re.search(r"^Class:\s*(character|world|icon)\b", text, re.MULTILINE | re.IGNORECASE)
        if not m:
            breaches.append(f"T-ART-04 {_rel(root, critique)}: no 'Class:' line naming character, world or icon")
            continue
        expected = rubric_attributes(root, m.group(1).lower())
        rows = parse_score_sheet(text)
        got = [name for _, name, _ in rows]
        if got != expected:
            breaches.append(
                f"T-ART-04 {_rel(root, critique)}: attributes {got} do not match the rubric {expected}"
            )
        for number, name, scores in rows:
            for s in scores:
                if not 0 <= s <= 10:
                    breaches.append(f"T-ART-04 {_rel(root, critique)}: #{number} {name} score {s} outside 0–10")
    return breaches


def check_no_blend_files(root: Path) -> list[str]:
    """T-ART-05: no tracked .blend file."""
    try:
        out = subprocess.run(
            ["git", "-C", str(root), "ls-files", "--", "*.blend", "*.blend1"],
            check=True, capture_output=True, text=True,
        ).stdout
    except (subprocess.CalledProcessError, FileNotFoundError):
        tracked = [p for p in root.rglob("*.blend") if ".git" not in p.parts]
        return [f"T-ART-05 {_rel(root, p)}: .blend file in the tree" for p in tracked]
    return [f"T-ART-05 {line}: tracked .blend file" for line in out.splitlines() if line]


CHECKS = (
    check_concept_sidecars,
    check_blender_scripts,
    check_decision_log,
    check_reviews,
    check_no_blend_files,
)


def validate(root: Path) -> list[str]:
    breaches: list[str] = []
    for check in CHECKS:
        breaches.extend(check(root))
    return breaches


def main(argv: list[str]) -> int:
    root = Path(argv[1]).resolve() if len(argv) > 1 else Path(__file__).resolve().parents[2]
    breaches = validate(root)
    for b in breaches:
        print(b)
    print(f"{len(breaches)} breach(es)" if breaches else "art pipeline: all rows pass")
    return 1 if breaches else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
