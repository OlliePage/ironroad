"""Export what the live traveller must agree with the bake about.

The app reads the built `.glb` files itself and grows, dresses and poses the
traveller in Swift (`Apps/Shared/Orchestration/Traveller/`). This writes the
bake's own answers for a handful of appearances and moments to
`Tests/Fixtures/avatar/live-traveller.json`, which the Swift tests read
(`ch-realitykit`, decision 37: one mesh, two treatments).

Run from the checkout root, after any change to `tools/character` or to a model:

    PYTHONPATH=tools/character python3 tools/character/scripts/export_live_traveller.py

Channels are the displayed ones (contract 9.2, "before use, each channel is
quantised"), and the marks of the weather are taken from the resting skin, so
that they do not crawl over a body that moves.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np

_ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(_ROOT / "tools" / "character"))
sys.path.insert(0, str(_ROOT / "tools" / "character" / "scripts"))

from export_golden_vectors import (  # noqa: E402
    APPENDIX_A_LEVELS,
    LEVEL_1_EVERYWHERE,
    LEVEL_99_EVERYWHERE,
    RANDOM_LOOKING_B,
)
from ironroad_bake import compose  # noqa: E402
from ironroad_character import appearance, contract, geometry, morph, occlusion  # noqa: E402

OUT = _ROOT / "Tests" / "Fixtures" / "avatar" / "live-traveller.json"

APPEARANCES = [
    ("beginner", LEVEL_1_EVERYWHERE, {}),
    ("appendix_a", APPENDIX_A_LEVELS, {"body": "cuirass_iron", "weapon": "spear_ash"}),
    ("uneven", RANDOM_LOOKING_B, {"body": "tunic_linen"}),
    ("finished", LEVEL_99_EVERYWHERE, {"body": "brigandine_leather", "weapon": "spear_ash"}),
]
MOMENTS = [("walk", 0), ("walk", 11), ("idle_stand", 47), ("sit_down", 30), ("idle_seated", 60), ("make_camp", 71)]
SOCKETS = ["socket_weapon", "socket_halo", "socket_pet", "socket_pack", "socket_ground"]


def _n(values) -> list:
    return np.round(np.asarray(values, dtype=np.float64), 7).tolist()


def _sample(count: int) -> list[int]:
    return sorted({int(i) for i in np.linspace(0, count - 1, 24)})


def _appearance(name: str, levels: dict, worn: dict) -> dict:
    channels = {k: appearance.display(v) for k, v in appearance.channels_from_levels(levels).items()}
    mu, ml, le, b = (channels[k] / 1000.0 for k in ("mass_upper", "mass_lower", "lean", "bearing"))
    weathering = channels["weathering"] / 1000.0
    assets = compose.load_assets(_ROOT, worn)
    rig = compose.build_rig(assets.body)
    body = assets.body.primitives[0]
    hidden = compose.apply_occlusion(assets, 0, "standing")["hidden_vertices"]
    kept = compose._drop_hidden_triangles(np.asarray(body.indices, dtype=np.int64), hidden)
    marked = compose._speckle_mask(np.asarray(body.positions, dtype=np.float64), kept, weathering)

    pieces = [("body", body)]
    pieces += [(slot, p) for slot, doc in assets.worn.items() if doc for p in doc.primitives if p.joints is not None]
    shapes = []
    for owner, prim in pieces:
        grown = morph.evaluate(prim, mu, ml, le)
        normals = geometry.vertex_normals(grown, np.asarray(prim.indices, dtype=np.int64))
        corners = _sample(len(grown))
        shapes.append({
            "owner": owner, "name": prim.name, "corners": corners,
            "positions": _n(grown[corners]), "normals": _n(normals[corners]),
        })

    moments = []
    for clip, frame in MOMENTS:
        turns, places = compose.pose_body(assets.clips, clip, frame, mu, ml, le, b, rig.skel, carrying="weapon" in worn)
        skinned = []
        for owner, prim in pieces:
            corners = _sample(len(prim.positions))
            posed = compose.skin_primitive(prim, mu, ml, le, turns, places, rig.inv_bind)
            skinned.append({"owner": owner, "name": prim.name, "positions": _n(posed[corners])})
        moments.append({
            "movement": clip, "frame": frame, "turns": _n(turns), "places": _n(places), "skinned": skinned,
            "sockets": {s: _n(compose._posed_socket_position(s, turns, places, rig.joint_index)) for s in SOCKETS},
        })

    stride = {c: contract.clip_by_name(c).root_motion_z for c in ("walk", "walk_heavy", "walk_light")}
    heavy = (6 * mu + 4 * ml) / 10
    light = le * (1 - heavy)
    return {
        "name": name, "levels": dict(levels), "worn": worn, "bodyTriangles": int(len(kept)),
        "markedTriangles": int(marked.sum()),
        "stride": round(stride["walk"] + heavy * (stride["walk_heavy"] - stride["walk"])
                        + light * (stride["walk_light"] - stride["walk"]), 7),
        "shapes": shapes, "moments": moments,
    }


def _camp() -> dict:
    """For every movement, the frames where what can be seen changes, and what is seen from there."""
    out: dict = {}
    for clip in contract.CLIPS:
        runs: list = []
        for frame in range(clip.frames):
            worn_pack, ground = compose.props_for_frame(clip.name, frame)
            seen = (["pack_worn"] if worn_pack else []) + list(ground)
            hidden = occlusion.resolve({}, 0, compose.camp_state_for_clip(clip.name, frame))["hidden_props"]
            seen += [s for s in ("weapon", "shield") if s not in hidden]
            if not runs or runs[-1][1] != sorted(seen):
                runs.append([frame, sorted(seen)])
        out[clip.name] = [{"from": frame, "seen": seen} for frame, seen in runs]
    return out


def main() -> None:
    body = compose.load_assets(_ROOT, {}).body
    out = {
        "contract": contract.CONTRACT_VERSION,
        "joints": [{"name": j.name, "parent": j.parent, "rest": _n(j.position)} for j in contract.JOINTS],
        "sockets": [{"name": s.name, "joint": s.parent, "rest": _n(s.position)} for s in contract.SOCKETS],
        "movements": {c.name: c.frames for c in contract.CLIPS},
        "standsOut": {s.id: s.depth_mm for s in contract.SLOTS},
        "camp": _camp(),
        "corners": len(body.primitives[0].positions),
        "appearances": [_appearance(*a) for a in APPEARANCES],
    }
    OUT.write_text(json.dumps(out, separators=(",", ":")) + "\n")
    print(f"{OUT.relative_to(_ROOT)}: {OUT.stat().st_size} bytes")


if __name__ == "__main__":
    main()
