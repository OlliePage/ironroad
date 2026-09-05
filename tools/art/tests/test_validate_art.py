"""Tests for tools/art/validate_art.py against synthetic trees and the real repository."""
from __future__ import annotations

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
    (b / "body.py").write_text("# out: assets/character/sources/body.glb\nimport bpy\n")
    assert any("does not exist" in x for x in va.check_blender_scripts(root))
    (root / "assets" / "character" / "sources").mkdir(parents=True)
    (root / "assets" / "character" / "sources" / "body.glb").write_bytes(b"glTF")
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


def test_real_repository_passes():
    assert va.validate(REPO) == []
