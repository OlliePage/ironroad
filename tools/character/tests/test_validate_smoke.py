"""Smoke test (Task 9): run the validators against the committed assets under
`design/assets/character` and assert no MUST-level (§12) row has failed.

This is deliberately not the full one-test-per-§12-id suite (that is
`tests/test_*.py`'s job, one function per contract id, against the full
channel-grid/corner/frame matrices) -- it is the pipeline's own smoke check
that whatever is actually committed still conforms when re-validated fresh
from disk, the same way `cli.py validate <asset>` does. If a committed
asset is missing, its checks are skipped rather than failing the whole
module, so this file also runs cleanly against a partial checkout.
"""

from __future__ import annotations

import json
from pathlib import Path

import pytest

from ironroad_character import gltf, validate

_ASSETS = Path(__file__).resolve().parents[3] / "design" / "assets" / "character"
_BODY_GLB = _ASSETS / "body" / "base_body.glb"
_CLIPS_GLB = _ASSETS / "body" / "clips.glb"


def _load_spec(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def _assert_no_failed_must(findings: list[validate.Finding], label: str) -> None:
    failed = [f for f in findings if not f.ok]
    assert not failed, f"{label}: {len(failed)} failed MUST row(s): " + "; ".join(
        f"{f.id} (measured={f.measured!r}, threshold={f.threshold!r}): {f.message}" for f in failed
    )


@pytest.mark.skipif(not _BODY_GLB.exists(), reason="base_body.glb not committed")
def test_body_smoke():
    doc = gltf.read_glb(_BODY_GLB)
    clips_doc = gltf.read_glb(_CLIPS_GLB) if _CLIPS_GLB.exists() else None
    findings = validate.validate_body(doc, clips_doc=clips_doc)
    _assert_no_failed_must(findings, "base_body.glb")


@pytest.mark.skipif(not _CLIPS_GLB.exists(), reason="clips.glb not committed")
def test_clips_smoke():
    doc = gltf.read_glb(_CLIPS_GLB)
    findings = validate.validate_clips(doc)
    _assert_no_failed_must(findings, "clips.glb")


def _ids_in(specs_dir: Path) -> list[str]:
    if not specs_dir.exists():
        return []
    return sorted(p.name[: -len(".spec.json")] for p in specs_dir.glob("*.spec.json"))


def _garment_ids() -> list[str]:
    return _ids_in(_ASSETS / "specs" / "garments")


def _prop_ids() -> list[str]:
    return _ids_in(_ASSETS / "specs" / "props")


@pytest.mark.parametrize("garment_id", _garment_ids())
def test_garment_smoke(garment_id: str):
    spec_path = _ASSETS / "specs" / "garments" / f"{garment_id}.spec.json"
    spec = _load_spec(spec_path)
    glb_path = Path(__file__).resolve().parents[3] / spec["outputs"]["glb"]
    if not glb_path.exists():
        pytest.skip(f"{garment_id}.glb not committed")
    doc = gltf.read_glb(glb_path)
    body_doc = gltf.read_glb(_BODY_GLB) if _BODY_GLB.exists() else None
    clips_doc = gltf.read_glb(_CLIPS_GLB) if _CLIPS_GLB.exists() else None
    source_path = Path(__file__).resolve().parents[3] / spec["source"]
    source_doc = gltf.read_glb(source_path) if source_path.exists() else None
    findings = validate.validate_garment(doc, body_doc=body_doc, clips_doc=clips_doc, spec=spec, source_doc=source_doc)
    _assert_no_failed_must(findings, f"{garment_id}.glb")


@pytest.mark.parametrize("prop_id", _prop_ids())
def test_prop_smoke(prop_id: str):
    spec_path = _ASSETS / "specs" / "props" / f"{prop_id}.spec.json"
    spec = _load_spec(spec_path)
    glb_path = Path(__file__).resolve().parents[3] / spec["outputs"]["glb"]
    if not glb_path.exists():
        pytest.skip(f"{prop_id}.glb not committed")
    doc = gltf.read_glb(glb_path)
    source_path = Path(__file__).resolve().parents[3] / spec["source"]
    source_doc = gltf.read_glb(source_path) if source_path.exists() else None
    body_doc = gltf.read_glb(_BODY_GLB) if _BODY_GLB.exists() else None
    clips_doc = gltf.read_glb(_CLIPS_GLB) if _CLIPS_GLB.exists() else None
    findings = validate.validate_prop(doc, spec=spec, source_doc=source_doc, body_doc=body_doc, clips_doc=clips_doc)
    _assert_no_failed_must(findings, f"{prop_id}.glb")


def test_manifests_verify():
    """T-MAN-01/02 smoke: every committed manifest's hashes and fingerprint
    recompute, and the toolchain matches the pin."""
    from ironroad_character import manifest

    findings = manifest.verify_all(_ASSETS)
    if not findings:
        pytest.skip("no manifests committed yet")
    _assert_no_failed_must(findings, "design/assets/character manifests")
