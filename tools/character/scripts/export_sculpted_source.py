"""Round-trips the committed procedural body into the §11.3 sculpted-source
shape an artist's Blender export would carry: reads
`design/assets/character/body/base_body.glb` and writes a source `.glb` with its
positions, skin (skeleton, joints, weights, `_IR_REGION`), the three plain
keys as they ship, and the two corner shapes recombined from their linear
and corrective parts (§11.3: "the linear sum plus the corrective is the
built body's own corner shape").

    .venv/bin/python tools/character/scripts/export_sculpted_source.py [--out PATH]

`source_from_body(body_doc)` is the reusable part -- `tests/test_body_build.py`
calls it directly, on a body already built in memory, for P2's round-trip
acceptance test; this script is the thin CLI around it, for producing a real
file to hand an artist or a build spec.
"""
from __future__ import annotations

import argparse
import sys
import tempfile
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools" / "character"))

from ironroad_character import contract, gltf  # noqa: E402

_DEFAULT_OUT = Path(tempfile.gettempdir()) / "ironroad-sculpted-source" / "base_body.source.glb"


def source_from_body(body_doc: gltf.Document) -> gltf.Document:
    """The built body's own corner shapes, keys and skin, re-packaged as a
    §11.3 sculpted source: round-tripping it through `body.sculpted_body`
    must build back the identical body (P2's acceptance test)."""
    prim = body_doc.primitives[0]
    targets = prim.targets
    delta_upper = np.asarray(targets["ir_mass_upper"], dtype=np.float64)
    delta_lower = np.asarray(targets["ir_mass_lower"], dtype=np.float64)
    delta_lean = np.asarray(targets["ir_lean"], dtype=np.float64)
    delta_corr_upper = np.asarray(targets["ir_mass_upper_x_lean"], dtype=np.float64)
    delta_corr_lower = np.asarray(targets["ir_mass_lower_x_lean"], dtype=np.float64)

    source_targets = {
        "ir_mass_upper": delta_upper,
        "ir_mass_lower": delta_lower,
        "ir_lean": delta_lean,
        # §11.3: "the two corner shapes ... (the linear sum plus the
        # corrective is the built body's own corner shape)".
        "src_corner_upper_lean": delta_upper + delta_lean + delta_corr_upper,
        "src_corner_lower_lean": delta_lower + delta_lean + delta_corr_lower,
    }

    source_prim = gltf.Primitive(
        name="body",
        positions=np.asarray(prim.positions, dtype=np.float64),
        indices=np.asarray(prim.indices, dtype=np.int64),
        normals=np.asarray(prim.normals, dtype=np.float64) if prim.normals is not None else None,
        texcoords=prim.texcoords,
        joints=np.asarray(prim.joints, dtype=np.int64),
        weights=np.asarray(prim.weights, dtype=np.float64),
        targets=source_targets,
        region=np.asarray(prim.region, dtype=np.uint8) if prim.region is not None else None,
        material=prim.material,
        extras={},
    )

    return gltf.Document(
        primitives=[source_prim],
        skeleton=body_doc.skeleton,
        sockets=[],
        clips=[],
        extras={"contract": contract.CONTRACT_VERSION, "kind": "body_source", "id": "base_body"},
        materials={name: dict(entry) for name, entry in body_doc.materials.items()},
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=_DEFAULT_OUT)
    args = parser.parse_args()

    body_doc = gltf.read_glb(ROOT / "design" / "assets" / "character" / "body" / "base_body.glb")
    source_doc = source_from_body(body_doc)

    args.out.parent.mkdir(parents=True, exist_ok=True)
    gltf.write_glb(source_doc, args.out)
    print("wrote", args.out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
