"""Conformance checks for the art pipeline contract (docs/art/art-pipeline-contract.md §8).

Run:  python tools/art/validate_art.py [repo_root]
Exit status is non-zero when any row fails. Each check returns a list of
breach strings; an empty list is a pass.
"""
from __future__ import annotations

import csv
from contextlib import closing
import hashlib
import json
import re
import sqlite3
import subprocess
import sys
from pathlib import Path

import wardrobe_coverage

ORIGINS = {"USER", "AI"}
STATUSES = {"in build", "proposed", "rejected", "anchor"}
SUPERSEDED = re.compile(r"^superseded by (AD-\d{3})$")
ROW_ID = re.compile(r"^AD-(\d{3})$")
DATE = re.compile(r"^\d{4}-\d{2}-\d{2}$")
OUT_HEADER = re.compile(r"^#\s*out:\s*(\S.*?)\s*$", re.MULTILINE)
IN_HEADER = re.compile(r"^#\s*in:\s*(\S.*?)\s*$", re.MULTILINE)
PROVENANCE_FIELDS = ("tool", "licence", "date")
SCORE_ROW = re.compile(r"^\|\s*(\d+)\s*\|\s*([^|]+?)\s*\|(.*)$")
RENDER_SUFFIXES = {".png", ".jpg", ".jpeg", ".webp"}
HISTORICAL_PROMPT_MANIFEST = "design/style/historical-prompt-exceptions.json"
HISTORICAL_PROMPT_PINS = {
    "design/concepts/coin-pouch/coins-pile.png": (
        "f9364102d58abe3d80804531f83a89d785ba073a041c27da1e6047f72d0b31eb",
        "243b2baa1a7963a7991602b3abe4c01a427bd24e",
    ),
    "design/concepts/coin-pouch/coins-three.png": (
        "a68e4506e08ae3bb70905922c68a0bd4ec5217bb0ebd38fef70a96024b17c8d2",
        "243b2baa1a7963a7991602b3abe4c01a427bd24e",
    ),
    "design/concepts/coin-pouch/pouch-full.png": (
        "679749b3e9cfef1389854e6448e05e915ac2bb9d05cf9bf9c20a83bc170bcc88",
        "243b2baa1a7963a7991602b3abe4c01a427bd24e",
    ),
    "design/concepts/coin-pouch/pouch-light.png": (
        "b8c5788000184f7114580fca75eaefc0bfa418142cfabef129fefd569a1dfb78",
        "243b2baa1a7963a7991602b3abe4c01a427bd24e",
    ),
    "design/concepts/coin-pouch/pouch-overflowing.png": (
        "f7f065a13ac516f2626f17807301c3576a6e8f0e1a63a55c9c78e2fe776e771d",
        "243b2baa1a7963a7991602b3abe4c01a427bd24e",
    ),
    "design/concepts/coin-pouch/pouch-overflowing-v2.png": (
        "cc0aad1dc595ac61b79e18bee32fa0632f3669c0a6b67cf6162fbbb036dee1d6",
        "243b2baa1a7963a7991602b3abe4c01a427bd24e",
    ),
    "design/concepts/navigation/2026-09-08-tab-panels.png": (
        "ac3c2dd145e488b6176ef2387c526ee336ca96955c27a945611a8afac9570efc",
        "07a9da1b959e3271d0d674004a2b49bedee9cd24",
    ),
    "design/concepts/navigation/2026-09-08-tab-panels-v2.png": (
        "80b951664b9060b067b51635c2aa69f0920609a349755c14bb9d4f75cf5f7ec1",
        "07a9da1b959e3271d0d674004a2b49bedee9cd24",
    ),
}
HISTORICAL_PROMPT_PATHS = frozenset(HISTORICAL_PROMPT_PINS)
VISUAL_MANIFEST = "design/style/approved-visuals.json"
VISUAL_STANDARD = "docs/art/visual-standard.md"
INTENT_STANDARD = "docs/product/2026-09-08-intent-only-combat.md"
VISUAL_CONSUMERS = (
    "docs/handover.md", "AGENTS.md", "docs/ironroad-app-spec.md",
    "docs/art/art-pipeline-contract.md", "docs/art/handover.md", "docs/art/critique-rubric.md",
    "docs/character/avatar-handover.md", "docs/character/character-contract.md",
    "docs/world/world-contract.md", "docs/research/art/ironroad-art-brief.md",
    "design/fight/fight-screen-reference-addendum.md", "design/world/README.md",
)


def _rel(root: Path, path: Path) -> str:
    return path.relative_to(root).as_posix()


def historical_prompt_exceptions(root: Path) -> tuple[set[str], list[str]]:
    """Only Ollie's eight approved historical images may lack original prompts."""
    manifest = root / HISTORICAL_PROMPT_MANIFEST
    if not manifest.exists():
        return set(), []
    try:
        data = json.loads(manifest.read_text(encoding="utf-8"))
        if (data.get("version") != 1 or data.get("approvedOn") != "2026-09-15"
                or data.get("approvedBy") != "Ollie Page"
                or not isinstance(data.get("reason"), str) or not data["reason"].strip()):
            raise ValueError("missing historical user approval")
        assets = data.get("assets")
        if not isinstance(assets, list) or len(assets) != 8:
            raise ValueError("historical exception must contain exactly eight images")
        paths = [asset["path"] for asset in assets]
        if len(set(paths)) != 8 or set(paths) != HISTORICAL_PROMPT_PATHS:
            raise ValueError("historical paths differ from the approved eight-image scope")
        for asset in assets:
            if (asset.get("sha256"), asset.get("sourceCommit")) != HISTORICAL_PROMPT_PINS[asset["path"]]:
                raise ValueError(f"{asset['path']}: manifest differs from code-pinned historical content")
            image = (root / asset["path"]).resolve()
            if not image.is_relative_to(root.resolve()):
                raise ValueError("historical image escapes repository")
            if not re.fullmatch(r"[0-9a-f]{40}", asset.get("sourceCommit", "")):
                raise ValueError("historical image lacks immutable source commit")
            if hashlib.sha256(image.read_bytes()).hexdigest() != asset.get("sha256"):
                raise ValueError(f"{asset['path']}: historical image hash differs")
        return set(paths), []
    except (OSError, ValueError, TypeError, KeyError, AttributeError) as exc:
        return set(), [f"T-ART-01 {HISTORICAL_PROMPT_MANIFEST}: {exc}"]


def check_concept_sidecars(root: Path) -> list[str]:
    """T-ART-01: every concept PNG has a prompt sidecar whose references exist."""
    historical, breaches = historical_prompt_exceptions(root)
    concepts = root / "design" / "concepts"
    if not concepts.exists():
        return breaches
    for png in sorted(concepts.rglob("*.png")):
        sidecar = png.with_suffix(".prompt.txt")
        if not sidecar.exists():
            breaches.append(f"T-ART-01 {_rel(root, png)}: no {sidecar.name} sidecar")
            continue
        text = sidecar.read_text(encoding="utf-8")
        origin = re.search(r"^origin:\s*(user-provided|capture|generated)\s*$", text, re.MULTILINE)
        source = re.search(r"^source:\s*(\S.*?)\s*$", text, re.MULTILINE)
        if origin and origin.group(1) in {"user-provided", "capture"}:
            if not source or not (root / source.group(1)).is_file():
                breaches.append(f"T-ART-01 {_rel(root, sidecar)}: missing source evidence {source.group(1) if source else 'path'}")
        elif _rel(root, png) not in historical and not re.search(r"^prompt:\s*\S", text, re.MULTILINE | re.IGNORECASE):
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


def _blender_scripts(root: Path) -> list[Path]:
    return [s for s in sorted(root.glob("tools/*/blender/*.py")) if not s.name.startswith("_") and s.name != "conftest.py"]


def check_raw_inputs(root: Path) -> list[str]:
    """T-ART-08: every raw input has provenance and is declared by a script's '# in:'."""
    breaches: list[str] = []
    declared: set[str] = set()
    for script in _blender_scripts(root):
        for ref in IN_HEADER.findall(script.read_text(encoding="utf-8")):
            declared.add(ref)
            if not (root / ref).exists():
                breaches.append(f"T-ART-08 {_rel(root, script)}: declared input {ref} does not exist")
    for top in ("design",):
        base = root / top
        if not base.exists():
            continue
        for raw_dir in sorted(base.rglob("raw")):
            if not raw_dir.is_dir():
                continue
            for item in sorted(raw_dir.iterdir()):
                if not item.is_file() or item.name.startswith(".") or item.name.endswith(".provenance.txt"):
                    continue
                rel = _rel(root, item)
                sidecar = item.with_name(item.name + ".provenance.txt")
                if not sidecar.exists():
                    breaches.append(f"T-ART-08 {rel}: no {sidecar.name} sidecar")
                    continue
                text = sidecar.read_text(encoding="utf-8")
                for field in PROVENANCE_FIELDS:
                    if not re.search(rf"^{field}:\s*\S", text, re.MULTILINE | re.IGNORECASE):
                        breaches.append(f"T-ART-08 {_rel(root, sidecar)}: no '{field}:' line")
                if rel not in declared:
                    breaches.append(f"T-ART-08 {rel}: no script declares it with '# in:'")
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
    headings = {"character": "## Character", "world": "## World", "icon": "## Icon", "ui-shell": "## UI shell"}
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
        m = re.search(r"^Class:\s*(character|world|icon|ui-shell)\b", text, re.MULTILINE | re.IGNORECASE)
        if not m:
            breaches.append(f"T-ART-04 {_rel(root, critique)}: no 'Class:' line naming character, world, icon or ui-shell")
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


def check_approved_visuals(root: Path) -> list[str]:
    """T-ART-06/07: pinned USER-approved references and reachable contract authority."""
    manifest = root / VISUAL_MANIFEST
    if not manifest.exists() and not (root / "docs/art/art-pipeline-contract.md").exists():
        return []  # legacy/synthetic tree without the presentation contract
    breaches = []
    def path(value):
        if not isinstance(value, str) or not value or Path(value).is_absolute():
            raise ValueError("reference must be a repository-relative path")
        result = (root / value).resolve()
        if not result.is_relative_to(root.resolve()) or not result.is_file():
            raise ValueError(f"missing or escaping reference: {value}")
        return result
    try:
        data = json.loads(manifest.read_text(encoding="utf-8"))
        if not isinstance(data, dict) or data.get("version") != 1:
            raise ValueError("unsupported visual manifest version")
        if data.get("standard") != VISUAL_STANDARD or data.get("intent") != INTENT_STANDARD:
            raise ValueError("canonical standard/intent document changed")
        path(VISUAL_STANDARD)
        path(INTENT_STANDARD)
        anchors = data.get("anchors")
        if not isinstance(anchors, list) or len(anchors) != 3 or any(not isinstance(a, dict) for a in anchors):
            raise ValueError("expected three scoped anchors")
        if {a.get("id") for a in anchors} != {"character", "fight", "map-framing"}:
            raise ValueError("character, fight and map-framing anchors are required")
        decisions = {d["id"]: d for d in parse_decision_log(path("docs/art/decision-log.md").read_text())}
        for anchor in anchors:
            decision = decisions.get(anchor.get("decision"), {})
            if decision.get("origin") != "USER" or decision.get("status") not in {"anchor", "in build"}:
                raise ValueError(f"{anchor['id']}: no current USER approval")
            if not isinstance(anchor.get("scope"), str) or not anchor["scope"].strip():
                raise ValueError(f"{anchor['id']}: missing approval scope")
            if anchor.get("path") != f"design/style/{anchor['id']}.png":
                raise ValueError(f"{anchor['id']}: non-canonical anchor path")
            for key in ("path", "source"):
                digest = hashlib.sha256(path(anchor.get(key)).read_bytes()).hexdigest()
                if digest != anchor.get("sha256"):
                    raise ValueError(f"{anchor['id']}: {key} hash differs from approved reference")
            if not re.search(r"^prompt:\s*\S", path(anchor.get("prompt")).read_text(), re.MULTILINE | re.IGNORECASE):
                raise ValueError(f"{anchor['id']}: exact prompt sidecar missing prompt")
        # Approved runtime art that is not one of the three style anchors (the
        # canonical loot casket, AD-038): pinned files and exact prompts, so a
        # silent regeneration or swap fails here as an anchor's would.
        for asset in data.get("approvedAssets", []):
            if not isinstance(asset, dict) or not asset.get("id"):
                raise ValueError("approved asset without an id")
            decision = decisions.get(asset.get("decision"), {})
            if decision.get("origin") != "USER" or decision.get("status") not in {"anchor", "in build"}:
                raise ValueError(f"{asset['id']}: no current USER approval")
            if not isinstance(asset.get("scope"), str) or not asset["scope"].strip():
                raise ValueError(f"{asset['id']}: missing approval scope")
            path(asset.get("record"))
            files = asset.get("files")
            if not isinstance(files, list) or not files:
                raise ValueError(f"{asset['id']}: no pinned files")
            for pinned in files:
                digest = hashlib.sha256(path(pinned.get("path")).read_bytes()).hexdigest()
                if digest != pinned.get("sha256"):
                    raise ValueError(f"{asset['id']}: {pinned.get('path')} hash differs from approved file")
            prompts = asset.get("prompts")
            if not isinstance(prompts, list) or not prompts:
                raise ValueError(f"{asset['id']}: exact prompts missing")
            for prompt in prompts:
                if not re.search(r"^prompt:\s*\S", path(prompt).read_text(), re.MULTILINE | re.IGNORECASE):
                    raise ValueError(f"{asset['id']}: exact prompt file {prompt} missing prompt")
    except (OSError, ValueError, TypeError) as exc:
        breaches.append(f"T-ART-06 {exc}")
    for consumer in VISUAL_CONSUMERS:
        doc = root / consumer
        if not doc.is_file() or any(name not in doc.read_text(encoding="utf-8") for name in (VISUAL_STANDARD, INTENT_STANDARD)):
            breaches.append(f"T-ART-07 {consumer}: missing current visual/intent authority pointer")
    return breaches


def check_field_guide(root: Path) -> list[str]:
    """Keep the normal pre-build pass independent of Pillow and Swift."""
    if not (root / "app").is_dir():
        return []
    errors = []
    guide = "docs/art/field-guide.md"
    for name, pointer in (("AGENTS.md", guide), ("docs/art/visual-standard.md", "field-guide.md"),
                          (guide, "item-gallery.html")):
        if not (root / name).is_file() or pointer not in (root / name).read_text():
            errors.append(f"T-ART-09 {name}: restore the link to {pointer}")
    portraits = root / "app/sources/watchOS/WatchArt.xcassets"
    drawings = set()
    for build in ("1", "20", "40", "60", "80", "99", "Upper", "Lower"):
        name = "TravellerFront" + build
        path = portraits / f"{name}.imageset" / f"{name}.png"
        if not path.is_file():
            errors.append(f"T-ART-09 {name}: missing front portrait")
            continue
        digest = hashlib.sha256(path.read_bytes()).digest()
        if digest in drawings:
            errors.append(f"T-ART-09 {name}: repeats another build")
        drawings.add(digest)
    for plate in ("growth.jpg", "mixed.jpg"):
        path = root / "docs/images/brochure" / plate
        for page in (root / "README.md", root / "docs/art/own-body-brief.md"):
            if not path.is_file() or not page.is_file() or f"images/brochure/{plate}" not in page.read_text():
                errors.append(f"T-ART-09 {page.name}: missing front plate {plate}")
    icon = "design/branding/exports/iron-road-icon-1024.png"
    assets = "app/sources/Shared/SkillAssets.xcassets"
    pins = {
        "design/app-icon-source.png": "105c9dd5942bb8b0e463d79741f3ba082867b8e3d3d7c2ea87cb6986a05caa58",
        icon: "1e5f787355a49f10c3659dec37a0de2ca4bca96b2c92e70e9bb911513d95fad3",
    }
    for mark in ("AppIcon", "WatchAppIcon"):
        pins[f"{assets}/{mark}.appiconset/{mark}.png"] = pins[icon]
    # The Watch target excludes SkillAssets. WristBrand supplies its shipping icon.
    pins["app/sources/watchOS/WristBrand.xcassets/WatchAppIcon.appiconset/WatchAppIcon.png"] = pins[icon]
    for name, digest in pins.items():
        path = root / name
        if not path.is_file() or hashlib.sha256(path.read_bytes()).hexdigest() != digest:
            errors.append(f"T-ART-09 {name}: approved brand artwork changed")
    try:
        gaps = (root / "game/tests/Allowlists/catalogue-art-gaps.txt").read_text().splitlines()
        if [v for line in gaps if (v := line.partition("#")[0].strip())] != ["coins"]:
            errors.append("T-ART-09 Only retired coins may lack a native item picture")
        with (root / "docs/art/item-audit.csv").open() as source:
            rows = list(csv.DictReader(source))
        db = (root / "game/content/ironroad-content.sqlite").resolve()
        with closing(sqlite3.connect(db.as_uri() + "?mode=ro", uri=True)) as conn:
            expected = dict(conn.execute("SELECT id, asset_name FROM item"))
        if not rows or len(rows) != len(expected) or {r["id"]: r["asset"] for r in rows} != expected:
            errors.append("T-ART-09 Reconcile the item audit with the game catalogue")
        for row in rows:
            if row["id"] == "coins":
                continue
            for device in ("phone", "watch"):
                if not (root / row[device]).is_file():
                    errors.append(f"T-ART-09 {row['id']}: missing {device} artwork")
        coverage = list(wardrobe_coverage.coverage_rows(root))
        with (root / "docs/art/wardrobe-coverage.csv").open() as source:
            if list(csv.reader(source)) != coverage:
                errors.append("T-ART-09 Refresh the wardrobe coverage report")
        for item, slot, *cells in coverage[1:]:
            for pose, status in zip(coverage[0][2:], cells):
                if status != "drawn":
                    errors.append(f"T-ART-09 {item} ({slot}) in {pose} {status}")
    except (OSError, TypeError, KeyError, ValueError, csv.Error, sqlite3.Error) as exc:
        errors.append(f"T-ART-09 Inventory cannot be checked: {exc}")
    return errors


CHECKS = (
    check_concept_sidecars,
    check_blender_scripts,
    check_raw_inputs,
    check_decision_log,
    check_reviews,
    check_no_blend_files,
    check_approved_visuals,
    check_field_guide,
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
