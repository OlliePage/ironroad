"""Writes the outlines of the inked map's drawings for the app, from the proof's pieces.json.

    python3 tools/art/inked_map_shapes.py           # writes MapDrawingShapes.swift
    python3 tools/art/inked_map_shapes.py --check   # says whether it is up to date

Standard library only.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PIECES = ROOT / "design/concepts/train/map-proof/pieces.json"
SWIFT = ROOT / "game/sources/IronroadCore/Train/MapDrawingShapes.swift"


def _numbers(points) -> str:
    return " ".join(f"{value:g}" for point in points for value in point)


def swift() -> str:
    pieces = json.loads(PIECES.read_text())["pieces"]
    lines = [f'{name}|{piece["kind"]}|{" ".join(map(str, piece["box"]))}|{_numbers(piece["outline"])}|{_numbers(piece.get("base", []))}'
             for name, piece in pieces.items()]
    return ('// Written by tools/art/inked_map_shapes.py from design/concepts/train/map-proof/pieces.json. Do not edit.\n\n'
            '/// A line for each drawing: its name, its kind, its box, its outline and the foot of its rock, in dots of the painted world map.\n'
            'let mapDrawingShapes = """\n' + "\n".join(lines) + '\n"""\n')


def main() -> int:
    if "--check" in sys.argv:
        same = SWIFT.exists() and SWIFT.read_text() == swift()
        print("the map's shapes are up to date" if same else f"run python3 {Path(__file__).relative_to(ROOT)}")
        return 0 if same else 1
    SWIFT.write_text(swift())
    print(SWIFT)
    return 0


if __name__ == "__main__":
    sys.exit(main())
