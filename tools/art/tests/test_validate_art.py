"""Tests for tools/art/validate_art.py against synthetic trees and the real repository."""
from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path

import pytest

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import validate_art as va  # noqa: E402

REPO = HERE.parents[2]

RUBRIC = """# rubric
## Character
| # | Attribute | 10 | 4 |
|---|---|---|---|
| 1 | Silhouette | a | b |
| 2 | Fit | a | b |
## World plate
| # | Attribute |
|---|---|
| 1 | Terrain |
## Icon
| # | Attribute |
|---|---|
| 1 | Size |
"""

LOG_OK = """# log
| Id | Date | Decision | Origin | Status | Evidence |
|---|---|---|---|---|---|
| AD-001 | 2026-09-01 | first | USER | anchor | x |
| AD-002 | 2026-09-02 | second | AI | proposed | x |
| AD-003 | 2026-09-03 | third | AI | superseded by AD-002 | x |
"""


def make_tree(tmp_path: Path, log: str = LOG_OK) -> Path:
    (tmp_path / "docs" / "art").mkdir(parents=True)
    (tmp_path / "docs" / "art" / "decision-log.md").write_text(log)
    (tmp_path / "docs" / "art" / "critique-rubric.md").write_text(RUBRIC)
    return tmp_path


def test_clean_tree_passes(tmp_path):
    assert va.validate(make_tree(tmp_path)) == []


def approved_tree(tmp_path):
    root = make_tree(tmp_path)
    for name in (*va.VISUAL_CONSUMERS, va.VISUAL_STANDARD, va.INTENT_STANDARD):
        file = root / name
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(va.VISUAL_STANDARD + "\n" + va.INTENT_STANDARD)
    anchors = []
    for name in ("character", "fight", "map-framing"):
        anchor = {"id": name, "path": f"design/style/{name}.png",
                  "source": f"design/concepts/{name}.png", "prompt": f"design/concepts/{name}.prompt.txt",
                  "decision": "AD-001", "scope": "scope", "sha256": hashlib.sha256(b"png").hexdigest()}
        for key in ("path", "source", "prompt"):
            file = root / anchor[key]
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_bytes(b"prompt: exact submitted prompt" if key == "prompt" else b"png")
        anchors.append(anchor)
    manifest = {"version": 1, "standard": va.VISUAL_STANDARD, "intent": va.INTENT_STANDARD, "anchors": anchors}
    (root / va.VISUAL_MANIFEST).write_text(json.dumps(manifest))
    return root, manifest


def test_approved_visuals_require_hashes_and_consumer_links(tmp_path):
    root, _ = approved_tree(tmp_path)
    assert va.check_approved_visuals(root) == []
    (root / "design/style/fight.png").write_bytes(b"silent replacement")
    assert any("hash differs" in b for b in va.check_approved_visuals(root))
    (root / "docs/handover.md").parent.mkdir(exist_ok=True); (root / "docs/handover.md").write_text("old authority")
    assert any("T-ART-07 docs/handover" in b for b in va.check_approved_visuals(root))


@pytest.mark.parametrize("change,expected", [
    (lambda m: m.update(version=2), "version"),
    (lambda m: m["anchors"].pop(), "three scoped"),
    (lambda m: m["anchors"][0].update(source="../../outside.png"), "escaping"),
    (lambda m: m["anchors"][0].update(decision="AD-002"), "USER approval"),
    (lambda m: m["anchors"][0].update(scope=""), "scope"),
    (lambda m: m["anchors"][0].update(prompt="missing.txt"), "missing"),
])
def test_manifest_rejects_drift(tmp_path, change, expected):
    root, manifest = approved_tree(tmp_path)
    change(manifest)
    (root / va.VISUAL_MANIFEST).write_text(json.dumps(manifest))
    assert any(expected in b for b in va.check_approved_visuals(root))


def test_manifest_missing_or_malformed_fails(tmp_path):
    root, _ = approved_tree(tmp_path)
    manifest = root / va.VISUAL_MANIFEST
    manifest.write_text("bad json")
    assert any("T-ART-06" in b for b in va.check_approved_visuals(root))
    manifest.unlink()
    assert any("T-ART-06" in b for b in va.check_approved_visuals(root))


def test_concept_without_sidecar_is_a_breach(tmp_path):
    root = make_tree(tmp_path)
    c = root / "design" / "concepts" / "character"
    c.mkdir(parents=True)
    (c / "2026-09-05-a.png").write_bytes(b"png")
    breaches = va.check_concept_sidecars(root)
    assert len(breaches) == 1 and "no 2026-09-05-a.prompt.txt sidecar" in breaches[0]
    (c / "2026-09-05-a.prompt.txt").write_text("prompt: a warrior\nimage 1: design/style/missing.png\n")
    breaches = va.check_concept_sidecars(root)
    assert len(breaches) == 1 and "design/style/missing.png does not exist" in breaches[0]
    (root / "design" / "style").mkdir()
    (root / "design" / "style" / "missing.png").write_bytes(b"png")
    assert va.check_concept_sidecars(root) == []


def test_sidecar_needs_a_prompt_line(tmp_path):
    root = make_tree(tmp_path)
    c = root / "design" / "concepts" / "x"
    c.mkdir(parents=True)
    (c / "a.png").write_bytes(b"png")
    (c / "a.prompt.txt").write_text("notes only\n")
    assert any("no 'prompt:' line" in b for b in va.check_concept_sidecars(root))


def test_blender_script_declares_existing_output(tmp_path):
    root = make_tree(tmp_path)
    b = root / "tools" / "character" / "blender"
    b.mkdir(parents=True)
    (b / "body.py").write_text("import bpy\n")
    assert any("no '# out:' header" in x for x in va.check_blender_scripts(root))
    (b / "body.py").write_text("# out: design/assets/character/sources/body.glb\nimport bpy\n")
    assert any("does not exist" in x for x in va.check_blender_scripts(root))
    (root / "design" / "assets" / "character" / "sources").mkdir(parents=True)
    (root / "design" / "assets" / "character" / "sources" / "body.glb").write_bytes(b"glTF")
    assert va.check_blender_scripts(root) == []
    (b / "_helpers.py").write_text("x = 1\n")
    assert va.check_blender_scripts(root) == []


@pytest.mark.parametrize(
    "row, fragment",
    [
        ("| AD-004 | 2026-9-4 | d | USER | in build | x |", "not YYYY-MM-DD"),
        ("| AD-004 | 2026-09-04 | d | HUMAN | in build | x |", "not USER or AI"),
        ("| AD-004 | 2026-09-04 | d | AI | shipped | x |", "not in the §2.6 list"),
        ("| AD-004 | 2026-09-04 | d | AI | superseded by AD-099 | x |", "unknown AD-099"),
        ("| AD-004 | 2026-09-04 | d | AI | superseded by AD-004 | x |", "supersedes itself"),
        ("| AD-006 | 2026-09-04 | d | AI | proposed | x |", "expected AD-004"),
        ("| AD-004 | 2026-09-04 | d | AI | proposed |", "six cells"),
    ],
)
def test_decision_log_rows(tmp_path, row, fragment):
    root = make_tree(tmp_path, LOG_OK + row + "\n")
    breaches = va.check_decision_log(root)
    assert any(fragment in b for b in breaches), breaches


def test_decision_log_missing_or_empty(tmp_path):
    root = make_tree(tmp_path, "# nothing\n")
    assert va.check_decision_log(root) == ["T-ART-03 decision log has no rows"]
    (root / "docs" / "art" / "decision-log.md").unlink()
    assert "missing" in va.check_decision_log(root)[0]


def _review(root: Path, name: str, critique: str, with_render: bool = True) -> Path:
    d = root / "design" / "reviews" / name
    d.mkdir(parents=True)
    if with_render:
        (d / "journey-l4.png").write_bytes(b"png")
    (d / "critique.md").write_text(critique)
    return d


GOOD_CRITIQUE = """# Critique
Class: character
| # | Attribute | A | B | Prefer | Evidence |
|---|---|---|---|---|---|
| 1 | Silhouette | 6 | 8 | B | b |
| 2 | Fit | 7 | 9 | B | b |
"""


def test_review_checks(tmp_path):
    root = make_tree(tmp_path)
    _review(root, "2026-09-05-a", GOOD_CRITIQUE)
    assert va.check_reviews(root) == []
    _review(root, "2026-09-05-b", GOOD_CRITIQUE, with_render=False)
    assert any("without an in-game render" in b for b in va.check_reviews(root))
    _review(root, "2026-09-05-c", GOOD_CRITIQUE.replace("| 2 | Fit | 7 | 9 | B | b |\n", ""))
    assert any("do not match the rubric" in b for b in va.check_reviews(root))
    _review(root, "2026-09-05-d", GOOD_CRITIQUE.replace("| 6 | 8 |", "| 6 | 11 |"))
    assert any("outside 0–10" in b for b in va.check_reviews(root))
    _review(root, "2026-09-05-e", GOOD_CRITIQUE.replace("Class: character\n", ""))
    assert any("no 'Class:' line" in b for b in va.check_reviews(root))


def test_parse_score_sheet_stops_at_first_non_score_cell():
    rows = va.parse_score_sheet("| 1 | Silhouette | 6 | 8 | B | evidence |\n| 2 | Fit | 7 | - | | |\n")
    assert rows == [(1, "Silhouette", [6, 8]), (2, "Fit", [7])]


def test_blend_files_in_untracked_tree(tmp_path):
    root = make_tree(tmp_path)
    (root / "scene.blend").write_bytes(b"BLENDER")
    assert any("scene.blend" in b for b in va.check_no_blend_files(root))


def _raw(root: Path, name: str = "warden.glb") -> Path:
    raw = root / "design" / "assets" / "world" / "bosses" / "warden" / "raw"
    raw.mkdir(parents=True, exist_ok=True)
    mesh = raw / name
    mesh.write_bytes(b"glTF stub")
    return mesh


def _script(root: Path, body: str, name: str = "warden.py") -> Path:
    b = root / "tools" / "world" / "blender"
    b.mkdir(parents=True, exist_ok=True)
    script = b / name
    script.write_text(body)
    return script


PROV_OK = "tool: Meshy 5\nsource: design/concepts/warden/a.png\nlicence: Meshy Pro, commercial\ndate: 2026-09-07\n"


def test_raw_input_without_provenance_is_a_breach(tmp_path):
    root = make_tree(tmp_path)
    _raw(root)
    breaches = va.check_raw_inputs(root)
    assert len(breaches) == 1
    assert "no warden.glb.provenance.txt sidecar" in breaches[0]


def test_provenance_needs_tool_licence_and_date(tmp_path):
    root = make_tree(tmp_path)
    mesh = _raw(root)
    _script(root, "# in: design/assets/world/bosses/warden/raw/warden.glb\n# out: x\n")
    mesh.with_name(mesh.name + ".provenance.txt").write_text("source: a.png\n")
    breaches = va.check_raw_inputs(root)
    assert any("no 'tool:' line" in b for b in breaches)
    assert any("no 'licence:' line" in b for b in breaches)
    assert any("no 'date:' line" in b for b in breaches)


def test_raw_input_no_script_consumes_it_is_a_breach(tmp_path):
    root = make_tree(tmp_path)
    mesh = _raw(root)
    mesh.with_name(mesh.name + ".provenance.txt").write_text(PROV_OK)
    breaches = va.check_raw_inputs(root)
    assert len(breaches) == 1
    assert "no script declares it with '# in:'" in breaches[0]


def test_declared_raw_input_with_provenance_passes(tmp_path):
    root = make_tree(tmp_path)
    mesh = _raw(root)
    mesh.with_name(mesh.name + ".provenance.txt").write_text(PROV_OK)
    _script(root, "# in: design/assets/world/bosses/warden/raw/warden.glb\n# out: x\nimport bpy\n")
    assert va.check_raw_inputs(root) == []


def test_in_header_naming_a_missing_input_is_a_breach(tmp_path):
    root = make_tree(tmp_path)
    _script(root, "# in: design/assets/world/bosses/ghost/raw/ghost.glb\n# out: x\n")
    breaches = va.check_raw_inputs(root)
    assert len(breaches) == 1
    assert "declared input" in breaches[0] and "does not exist" in breaches[0]


def test_provenance_sidecar_is_not_itself_a_raw_input(tmp_path):
    root = make_tree(tmp_path)
    mesh = _raw(root)
    mesh.with_name(mesh.name + ".provenance.txt").write_text(PROV_OK)
    _script(root, "# in: design/assets/world/bosses/warden/raw/warden.glb\n# out: x\n")
    assert va.check_raw_inputs(root) == []


def test_hidden_file_in_raw_directory_is_ignored(tmp_path):
    root = make_tree(tmp_path)
    _raw(root)
    (root / "design" / "assets" / "world" / "bosses" / "warden" / "raw" / ".DS_Store").write_bytes(b"junk")
    (root / "design" / "assets" / "world" / "bosses" / "warden" / "raw" / "warden.glb.provenance.txt").write_text(PROV_OK)
    _script(root, "# in: design/assets/world/bosses/warden/raw/warden.glb\n# out: x\n")
    assert va.check_raw_inputs(root) == []


def test_real_repository_passes():
    assert va.validate(REPO) == []


@pytest.mark.parametrize('origin', ['user-provided', 'capture'])
def test_non_generated_concept_requires_existing_source(tmp_path, origin):
    root = make_tree(tmp_path)
    folder = root / 'design/concepts'
    folder.mkdir(parents=True)
    (folder / 'reference.png').write_bytes(b'png')
    (folder / 'reference.prompt.txt').write_text(f'origin: {origin}\nsource: evidence.md\n')
    assert any('evidence.md' in b for b in va.check_concept_sidecars(root))
    (root / 'evidence.md').write_text('Recorded capture or supplied reference origin.')
    assert va.check_concept_sidecars(root) == []


def test_generated_concept_cannot_replace_prompt_with_source(tmp_path):
    root = make_tree(tmp_path)
    folder = root / 'design/concepts'
    folder.mkdir(parents=True)
    (folder / 'art.png').write_bytes(b'png')
    (folder / 'art.prompt.txt').write_text('origin: generated\nsource: evidence.md\nprompt-status: unavailable\n')
    (root / 'evidence.md').write_text('Source image receipt exists, original prompt lost.')
    assert any("no 'prompt:'" in b for b in va.check_concept_sidecars(root))


def test_ui_shell_review_has_its_own_complete_rubric(tmp_path):
    root = make_tree(tmp_path)
    rubric = root / 'docs/art/critique-rubric.md'
    rubric.write_text(RUBRIC + '\n## UI shell\n| 1 | UI legibility |\n')
    folder = root / 'design/reviews/shell'
    folder.mkdir(parents=True)
    (folder / 'screen.png').write_bytes(b'png')
    critique = folder / 'critique.md'
    critique.write_text('Class: ui-shell\n| 1 | UI legibility | 8 |\n')
    assert va.check_reviews(root) == []
    critique.write_text('Class: ui-shell\n')
    assert any('do not match' in b for b in va.check_reviews(root))


def historical_fixture(root, monkeypatch):
    assets = []
    for name in va.HISTORICAL_PROMPT_PATHS:
        image = root / name
        image.parent.mkdir(parents=True, exist_ok=True)
        image.write_bytes(b'historical-image')
        image.with_suffix('.prompt.txt').write_text('origin: generated\nprompt-status: unavailable\n')
        assets.append({'path': name, 'sha256': hashlib.sha256(image.read_bytes()).hexdigest(),
                       'sourceCommit': 'a' * 40})
    monkeypatch.setattr(va, "HISTORICAL_PROMPT_PINS", {a["path"]: (a["sha256"], a["sourceCommit"]) for a in assets})
    manifest = {'version': 1, 'approvedOn': '2026-09-15', 'approvedBy': 'Ollie Page',
                'reason': 'Original prompts missing from historical generation records.', 'assets': assets}
    path = root / va.HISTORICAL_PROMPT_MANIFEST
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(manifest))
    return path, manifest


def test_historical_exception_is_exactly_eight_hash_pinned_images(tmp_path, monkeypatch):
    root = make_tree(tmp_path)
    historical_fixture(root, monkeypatch)
    assert len(va.HISTORICAL_PROMPT_PATHS) == 8
    assert va.check_concept_sidecars(root) == []
    image = root / sorted(va.HISTORICAL_PROMPT_PATHS)[0]
    image.write_bytes(b'changed')
    assert any('hash' in b for b in va.check_concept_sidecars(root))


def test_historical_exception_cannot_cover_new_missing_prompt(tmp_path, monkeypatch):
    root = make_tree(tmp_path)
    historical_fixture(root, monkeypatch)
    (root / 'design/concepts/new.png').write_bytes(b'new')
    assert any('new.png' in b for b in va.check_concept_sidecars(root))


@pytest.mark.parametrize('change', ['traversal', 'extra', 'missing', 'source'])
def test_historical_exception_rejects_invalid_scope(tmp_path, monkeypatch, change):
    root = make_tree(tmp_path)
    path, manifest = historical_fixture(root, monkeypatch)
    if change == 'traversal':
        manifest['assets'][0]['path'] = '../outside.png'
    elif change == 'extra':
        manifest['assets'].append({'path': 'design/concepts/new.png', 'sha256': '0' * 64, 'sourceCommit': 'a' * 40})
    elif change == 'missing':
        manifest['assets'].pop()
    else:
        manifest['assets'][0]['sourceCommit'] = 'unknown'
    path.write_text(json.dumps(manifest))
    assert va.check_concept_sidecars(root)


def test_historical_exception_rejects_image_and_manifest_hash_replacement(tmp_path, monkeypatch):
    root = make_tree(tmp_path)
    path, manifest = historical_fixture(root, monkeypatch)
    asset = manifest['assets'][0]
    (root / asset['path']).write_bytes(b'replacement-image')
    asset['sha256'] = hashlib.sha256(b'replacement-image').hexdigest()
    path.write_text(json.dumps(manifest))
    assert any('pinned' in b for b in va.check_concept_sidecars(root))


def with_approved_asset(root):
    (root / "design/approved").mkdir(parents=True)
    (root / "design/approved/master.png").write_bytes(b"master")
    (root / "design/approved/prompt.txt").write_text("prompt: exact submitted prompt")
    (root / "design/approved/manifest.json").write_text("{}")
    manifest = json.loads((root / va.VISUAL_MANIFEST).read_text())
    manifest["approvedAssets"] = [{
        "id": "loot-casket", "decision": "AD-001", "scope": "scope",
        "record": "design/approved/manifest.json", "prompts": ["design/approved/prompt.txt"],
        "files": [{"path": "design/approved/master.png", "sha256": hashlib.sha256(b"master").hexdigest()}],
    }]
    (root / va.VISUAL_MANIFEST).write_text(json.dumps(manifest))
    return manifest


def test_approved_asset_pins_its_files(tmp_path):
    root, _ = approved_tree(tmp_path)
    with_approved_asset(root)
    assert va.check_approved_visuals(root) == []
    (root / "design/approved/master.png").write_bytes(b"silently regenerated")
    assert any("hash differs from approved file" in b for b in va.check_approved_visuals(root))


@pytest.mark.parametrize("change,expected", [
    (lambda a: a.update(decision="AD-002"), "USER approval"),
    (lambda a: a.update(scope=" "), "scope"),
    (lambda a: a.update(record="design/approved/missing.json"), "missing"),
    (lambda a: a.update(files=[]), "no pinned files"),
    (lambda a: a.update(prompts=[]), "exact prompts missing"),
])
def test_approved_asset_rejects_drift(tmp_path, change, expected):
    root, _ = approved_tree(tmp_path)
    manifest = with_approved_asset(root)
    change(manifest["approvedAssets"][0])
    (root / va.VISUAL_MANIFEST).write_text(json.dumps(manifest))
    assert any(expected in b for b in va.check_approved_visuals(root))


def test_guide_rejects_missing_images_and_drift(monkeypatch):
    assert va.check_field_guide(REPO) == []
    original = Path.is_file
    absent = {"field-guide.md", "Item_abbot_blade@3x.png",
              "TravellerFrontUpper.png", "mixed.jpg"}
    monkeypatch.setattr(Path, "is_file", lambda path: path.name not in absent and "WristBrand.xcassets" not in path.parts and original(path))
    errors = va.check_field_guide(REPO)
    assert any("field-guide.md" in msg for msg in errors)
    assert any("WristBrand.xcassets/WatchAppIcon.appiconset/WatchAppIcon.png" in msg for msg in errors)
    assert any("abbot_blade: missing phone" in msg for msg in errors)
    assert any("abbot_blade: missing watch" in msg for msg in errors)
    assert any("TravellerFrontUpper: missing front portrait" in msg for msg in errors)
    assert any("README.md: missing front plate mixed.jpg" in msg for msg in errors)
