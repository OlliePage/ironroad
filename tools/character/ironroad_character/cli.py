"""The pipeline entry points (§11.3): `build`, `validate`, `verify`, `preview`.

```
python -m ironroad_character build    <spec.json>
python -m ironroad_character validate <asset.glb>
python -m ironroad_character verify
python -m ironroad_character preview  <asset.glb> [output.png]
```

`build` always ends by running `validate` on what it built and refuses to
write the `.glb`/manifest if it does not conform (§11.3: "an asset that
fails validation is never committed").
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

from . import animation as animation_mod
from . import body as body_mod
from . import garment as garment_mod
from . import geometry
from . import gltf
from . import manifest
from . import render
from . import validate

__all__ = ["main"]

REPO_ROOT = manifest.REPO_ROOT

_BAKE_YAWS = (180, 225, 270, 315, 0, 45, 90, 135)  # Appendix E default profile
_BAKE_ELEVATION = 20.0
_BAKE_PPM = 64.0


def _resolve(path_str) -> Path:
    p = Path(path_str)
    return p if p.is_absolute() else (REPO_ROOT / p)


def _rel(path: Path) -> str:
    return path.resolve().relative_to(REPO_ROOT).as_posix()


def _load_spec(path) -> dict:
    return json.loads(Path(path).read_text(encoding="utf-8"))


def _print_findings(findings: list[validate.Finding]) -> bool:
    ok = True
    for f in findings:
        status = "PASS" if f.ok else "FAIL"
        if not f.ok:
            ok = False
        print(f"  [{status}] {f.id}: measured={f.measured!r} threshold={f.threshold!r} -- {f.message}")
    return ok


_PREVIEW_COLOR = (120, 95, 80)  # a mid tone -- visible on both a light and a dark viewer chrome
_PREVIEW_BACKGROUND = (235, 235, 235, 255)  # opaque light grey, not white, so a white mesh still reads


def _render_contact_sheet(doc: gltf.Document):
    V, F, _region = validate._concat(doc.primitives, lambda p: p.positions)
    if F.shape[0] == 0:
        return None
    # Garment pieces are built without normals (`garment._build_piece` writes
    # none) and a prop keeps only whatever its source carried, so the proof
    # renderer derives them from the concatenated mesh every time.
    N = geometry.vertex_normals(V, F)
    images = [render.render_orthographic(V, F, yaw, _BAKE_ELEVATION, _BAKE_PPM, color=_PREVIEW_COLOR, normals=N) for yaw in _BAKE_YAWS]
    return render.contact_sheet(images, columns=4, background=_PREVIEW_BACKGROUND)


def _write_preview(doc: gltf.Document, previews_value: str, asset_id: str) -> list[Path]:
    sheet = _render_contact_sheet(doc)
    if sheet is None:
        return []
    target = _resolve(previews_value)
    if target.suffix.lower() == ".png":
        out_path = target
        out_path.parent.mkdir(parents=True, exist_ok=True)
    else:
        target.mkdir(parents=True, exist_ok=True)
        out_path = target / f"{asset_id}_contact_sheet.png"
    render.write_png(str(out_path), sheet)
    return [out_path]


def _infer_kind_and_id(path: Path) -> tuple[str, str]:
    """Best-effort (spec §11.1 layout): infer an asset's kind and id from its path alone."""
    parts = path.parts
    if path.name == "base_body.glb":
        return "body", "base_body"
    if path.name == "clips.glb":
        return "clips", "clips"
    if "garments" in parts:
        return "garment", path.stem
    if "props" in parts:
        return "prop", path.stem
    raise ValueError(f"cannot infer asset kind from path: {path}")


def cmd_build(spec_path: str) -> int:
    spec_file = _resolve(spec_path)
    spec = _load_spec(spec_file)
    kind = spec["kind"]
    outputs = spec["outputs"]
    glb_path = _resolve(outputs["glb"])
    asset_id = spec.get("id", spec_file.stem)

    body_doc = None
    clips_doc = None
    source_doc = None
    conformance: dict = {}

    if kind == "body":
        doc = body_mod.build_body(spec)
        findings = validate.validate_body(doc)
    elif kind == "clips":
        doc = animation_mod.build_clips(spec)
        findings = validate.validate_clips(doc)
    elif kind == "garment":
        body_doc = gltf.read_glb(_resolve(spec["body"]))
        clips_doc = gltf.read_glb(_resolve(spec["clips"]))
        source_doc = gltf.read_glb(_resolve(spec["source"]))
        build_spec = dict(spec)
        build_spec["body"] = body_doc
        build_spec["source"] = source_doc
        doc = garment_mod.build_garment(build_spec)
        findings = validate.validate_garment(doc, body_doc=body_doc, clips_doc=clips_doc, spec=spec, source_doc=source_doc)
        anm07 = next((f for f in findings if f.id == "T-ANM-07"), None)
        conformance["T-ANM-07"] = "pass" if (anm07 is not None and anm07.ok) else "fail"
    elif kind == "prop":
        source_doc = gltf.read_glb(_resolve(spec["source"]))
        build_spec = dict(spec)
        build_spec["source"] = source_doc
        doc = garment_mod.build_prop(build_spec)
        body_path = REPO_ROOT / "design" / "assets" / "character" / "body" / "base_body.glb"
        clips_path = REPO_ROOT / "design" / "assets" / "character" / "body" / "clips.glb"
        if body_path.exists():
            body_doc = gltf.read_glb(body_path)
        if clips_path.exists():
            clips_doc = gltf.read_glb(clips_path)
        findings = validate.validate_prop(doc, spec=spec, source_doc=source_doc, body_doc=body_doc, clips_doc=clips_doc)
    else:
        print(f"error: unknown spec kind {kind!r}", file=sys.stderr)
        return 2

    print(f"validating {asset_id} ({kind}) before commit:")
    ok = _print_findings(findings)
    if not ok:
        print(f"BUILD FAILED: {spec_path} did not pass validation; outputs not written.")
        return 1

    glb_path.parent.mkdir(parents=True, exist_ok=True)
    gltf.write_glb(doc, glb_path)

    preview_paths: list[Path] = []
    if "previews" in outputs:
        preview_paths = _write_preview(doc, outputs["previews"], asset_id)

    source_paths = [_resolve(spec["source"])] if spec.get("source") else []
    m = manifest.build_manifest(
        kind=kind,
        spec_path=spec_file,
        source_paths=source_paths,
        output_paths=[glb_path],
        preview_paths=preview_paths,
        include_body=kind in ("garment", "prop", "clips"),
        include_clips=kind in ("garment", "prop"),
        conformance=conformance,
    )
    manifest_path = _resolve(outputs["manifest"])
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    manifest.write_manifest(m, manifest_path)

    print(f"built {_rel(glb_path)}")
    print(f"wrote {_rel(manifest_path)}")
    return 0


def cmd_validate(asset_path: str) -> int:
    path = _resolve(asset_path)
    doc = gltf.read_glb(path)
    kind, asset_id = _infer_kind_and_id(path)

    body_doc = clips_doc = source_doc = spec = None
    body_path = REPO_ROOT / "design" / "assets" / "character" / "body" / "base_body.glb"
    clips_path = REPO_ROOT / "design" / "assets" / "character" / "body" / "clips.glb"

    if kind == "garment":
        spec_path = REPO_ROOT / "design" / "assets" / "character" / "specs" / "garments" / f"{asset_id}.spec.json"
        if spec_path.exists():
            spec = _load_spec(spec_path)
        source_path = path.parent / f"{asset_id}.source.glb"
        if source_path.exists():
            source_doc = gltf.read_glb(source_path)
        if body_path.exists():
            body_doc = gltf.read_glb(body_path)
        if clips_path.exists():
            clips_doc = gltf.read_glb(clips_path)
        findings = validate.validate_garment(doc, body_doc=body_doc, clips_doc=clips_doc, spec=spec, source_doc=source_doc)
    elif kind == "prop":
        spec_path = REPO_ROOT / "design" / "assets" / "character" / "specs" / "props" / f"{asset_id}.spec.json"
        if spec_path.exists():
            spec = _load_spec(spec_path)
        source_path = path.parent / f"{asset_id}.source.glb"
        if source_path.exists():
            source_doc = gltf.read_glb(source_path)
        if body_path.exists():
            body_doc = gltf.read_glb(body_path)
        if clips_path.exists():
            clips_doc = gltf.read_glb(clips_path)
        findings = validate.validate_prop(doc, spec=spec, source_doc=source_doc, body_doc=body_doc, clips_doc=clips_doc)
    elif kind == "body":
        if clips_path.exists() and path != clips_path:
            clips_doc = gltf.read_glb(clips_path)
        findings = validate.validate_body(doc, clips_doc=clips_doc, glb_path=path)
    elif kind == "clips":
        findings = validate.validate_clips(doc)
    else:
        print(f"error: cannot validate {asset_path}: unknown kind", file=sys.stderr)
        return 2

    print(f"validating {asset_id} ({kind}):")
    ok = _print_findings(findings)
    return 0 if ok else 1


def cmd_verify() -> int:
    findings = manifest.verify_all()
    if not findings:
        print("no manifests found under design/assets/character")
        return 0
    ok = _print_findings(findings)
    return 0 if ok else 1


def cmd_preview(asset_path: str, out: str | None = None) -> int:
    path = _resolve(asset_path)
    doc = gltf.read_glb(path)
    sheet = _render_contact_sheet(doc)
    if sheet is None:
        print(f"error: {asset_path} has no triangles to preview", file=sys.stderr)
        return 1
    out_path = _resolve(out) if out else path.with_name(path.stem + "_preview.png")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    render.write_png(str(out_path), sheet)
    print(f"wrote {out_path}")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="ironroad_character")
    sub = parser.add_subparsers(dest="command", required=True)

    p_build = sub.add_parser("build", help="build a spec into its committed asset")
    p_build.add_argument("spec")

    p_validate = sub.add_parser("validate", help="validate a built .glb against the contract")
    p_validate.add_argument("asset")

    sub.add_parser("verify", help="recompute every manifest's hashes and fingerprint")

    p_preview = sub.add_parser("preview", help="write a contact-sheet PNG of a built .glb")
    p_preview.add_argument("asset")
    p_preview.add_argument("output", nargs="?", default=None)

    args = parser.parse_args(argv)

    if args.command == "build":
        return cmd_build(args.spec)
    if args.command == "validate":
        return cmd_validate(args.asset)
    if args.command == "verify":
        return cmd_verify()
    if args.command == "preview":
        return cmd_preview(args.asset, args.output)
    parser.error(f"unknown command {args.command!r}")
    return 2
