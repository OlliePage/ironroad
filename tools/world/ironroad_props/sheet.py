"""The sheet a person judges by: each model at the size the phone's camera shows
it, on the scene's own ground, with the nearest thing in the approved picture
beside it at the same size."""
from __future__ import annotations

import pickle
from pathlib import Path

import numpy as np

from . import png, props, view
from .bake import Model

ROOT = Path(__file__).resolve().parents[3]
APPROVED = ROOT / "design" / "style" / "map-framing.png"
#: What in the approved picture each model answers to: left, top, right, bottom.
LIKE = {
    "cairn": (420, 1300, 560, 1440), "milestone": (90, 820, 230, 960), "campfire": (48, 1320, 188, 1480),
    "field_gate": (610, 680, 826, 860), "stile": (48, 780, 350, 960), "drystone_wall": (48, 780, 350, 960),
    "bothy": (560, 300, 826, 500), "lantern_post": (450, 600, 570, 780), "spruce_full": (240, 1230, 540, 1590),
    "spruce_wind": (690, 850, 826, 1150), "boulder_dome": (560, 1470, 740, 1590), "boulder_pair": (150, 690, 360, 810),
    "boulder_ledge": (150, 690, 360, 810),
}
#: How tall the scene stands each, in metres (`WorldThingSize`), and which way it is turned to be looked at.
STANDS = {
    "cairn": (1.10, 180), "milestone": (0.70, 160), "campfire": (0.80, 180), "field_gate": (1.45, 162), "stile": (1.60, 158),
    "drystone_wall": (1.25, 160), "bothy": (3.25, 155), "lantern_post": (2.05, 150), "spruce_full": (3.0, 180),
    "spruce_wind": (3.0, 180), "boulder_dome": (0.78, 200), "boulder_pair": (0.78, 170), "boulder_ledge": (0.78, 165),
}


def alone(name: str, model: Model, scale: float = view.PICTURE, fine: int = 3) -> np.ndarray:
    tall, facing = STANDS[name]
    reach = model.reach * tall / model.height
    # A metre is 64 points where the traveller stands, and looks four fifths as tall from above.
    wide, high = max(84, (2 * reach + 0.9) * 64), max(80, (tall * 0.79 + reach * 1.25 + 0.6) * 64)
    return view.picture([view.Placed(model, (0, 0), facing, tall)],
                        window=(183.5 - wide / 2, 362 - (tall * 0.79 + reach * 0.62 + 0.25) * 64, wide, high), scale=scale, fine=fine)


def _beside(pictures: list[np.ndarray], gap: int = 8, ground: int = 24) -> np.ndarray:
    high = max(p.shape[0] for p in pictures)
    return np.concatenate([np.pad(p, ((0, high - p.shape[0]), (0, gap), (0, 0)), constant_values=ground) for p in pictures], axis=1)


def _under(rows: list[np.ndarray], gap: int = 14, ground: int = 24) -> np.ndarray:
    wide = max(r.shape[1] for r in rows)
    return np.concatenate([np.pad(r, ((0, gap), (0, wide - r.shape[1]), (0, 0)), constant_values=ground) for r in rows], axis=0)


def sheet(models: Path, wide: int = 1600) -> bytes:
    approved = png.read(APPROVED)
    rows, row = [], []
    for prop in props.PROPS:
        path = models / f"{prop.name}.model"
        if not path.exists():
            continue
        left, top, right, bottom = LIKE[prop.name]
        pair = _beside([approved[top:bottom, left:right], alone(prop.name, pickle.loads(path.read_bytes()))], gap=2)
        pair = np.pad(pair, ((0, 0), (0, 14), (0, 0)), constant_values=24)
        if row and sum(p.shape[1] for p in row) + pair.shape[1] > wide:
            rows.append(_beside(row, gap=0))
            row = []
        row.append(pair)
    rows.append(_beside(row, gap=0))
    return png.encode(_under(rows))
