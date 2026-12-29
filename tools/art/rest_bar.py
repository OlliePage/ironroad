#!/usr/bin/env python3
"""Cuts the rest road's loaded bar into an empty bar and one picture for each plate, so the road shows the plates of the next set.

    python3 tools/art/rest_bar.py

Reads the approved `rest-phone-bar`, `rest-ipad-bar`, `pl-5` and `pl-25` in design/concepts/train/art and writes the
`RestRoad(Tall|Wide)Barbell` and `...Plate*` pictures in app/sources/iOS/TrainAssets.xcassets. Every file is nine frames, one under
another, one for each light. The drawn bars have the 20, the 10 and (on iPhone) the 1.25. The 5 and the 2.5 are the approved
plates made as small, in the light the others stand in.
"""
import json
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
ART, OUT = ROOT / "design/concepts/train/art", ROOT / "app/sources/iOS/TrainAssets.xcassets"
LIGHTS = 9
# Per painting: the drawn bar, its frame's height, the bar's rows, and on its left end the columns and rows of each drawn plate.
BARS = {
    "Tall": dict(file="rest-phone-bar", height=36, rod=(14, 17), shade=27,
                 plates={"20": (22, 28, 0, 31), "10": (16, 21, 4, 27), "125": (10, 13, 10, 20)}, made={"5": (4, 17), "25": (3, 13)}),
    "Wide": dict(file="rest-ipad-bar", height=39, rod=(17, 20), shade=30,
                 plates={"20": (26, 33, 0, 36), "10": (20, 26, 4, 32)}, made={"5": (5, 20), "25": (4, 15), "125": (3, 12)}),
}


def small(name, size):
    """An approved plate at the painting's size, its four corners half gone as the drawn ones' are."""
    drawn = Image.open(ART / f"pl-{name}.png").convert("RGBA")
    drawn = np.array(drawn.convert("RGB").resize(size, Image.Resampling.BOX)).astype(float)
    alpha = np.full((size[1], size[0], 1), 255.0)
    for y in (0, -1):
        for x in (0, -1):
            alpha[y, x] = 162
    return np.concatenate([drawn, alpha], axis=2)


def in_light(frames, plates):
    """For each light, what turns an approved plate's colours into the drawn bar's: fitted on the plates that are in both."""
    fits = []
    for frame in frames:
        given, wanted = [], []
        for name, (left, right, top, foot) in plates.items():
            given.append(small(name, (right - left, foot - top))[1:-1, :, :3].reshape(-1, 3))
            wanted.append(frame[top + 1:foot - 1, left:right, :3].reshape(-1, 3))
        given = np.concatenate(given)
        fits.append(np.linalg.lstsq(np.c_[given, np.ones(len(given))], np.concatenate(wanted), rcond=None)[0])
    return fits


def write(name, frames):
    folder = OUT / f"{name}.imageset"
    folder.mkdir(exist_ok=True)
    Image.fromarray(np.concatenate(frames).round().clip(0, 255).astype(np.uint8), "RGBA").save(folder / f"{name}.png", optimize=True)
    contents = {"images": [{"filename": f"{name}.png", "idiom": "universal", "scale": "1x"}], "info": {"author": "xcode", "version": 1}}
    (folder / "Contents.json").write_text(json.dumps(contents, indent=2) + "\n")


def main():
    for painting, bar in BARS.items():
        whole, high = np.array(Image.open(ART / f"{bar['file']}.png").convert("RGBA")).astype(float), bar["height"]
        frames = [whole[high * light:high * (light + 1)] for light in range(LIGHTS)]
        for name, (left, right, top, foot) in bar["plates"].items():
            write(f"RestRoad{painting}Plate{name}", [frame[top:foot, left:right] for frame in frames])
        fits = in_light(frames, bar["plates"])
        for name, size in bar["made"].items():
            plate = small(name, size)
            lit = []
            for fit in fits:
                colours = np.c_[plate[:, :, :3].reshape(-1, 3), np.ones(size[0] * size[1])] @ fit
                lit.append(np.concatenate([colours.reshape(size[1], size[0], 3), plate[:, :, 3:]], axis=2))
            write(f"RestRoad{painting}Plate{name}", lit)
        # The empty bar: the plates' columns get the bar's own rows and, under them, the shadow of the nearest column without a plate.
        width, bare = whole.shape[1], []
        spots = [columns for columns in range(width) if (frames[0][:bar["rod"][0], columns, 3] > 0).any()]
        clear = [column for column in range(width) if column not in spots]
        for frame in frames:
            empty = frame.copy()
            for column in spots:
                # Inwards, where the shadow is as deep or deeper.
                side = min((c for c in clear if (c > column) == (column < width / 2)), key=lambda c: abs(c - column))
                empty[:, column] = 0
                empty[slice(*bar["rod"]), column] = frame[slice(*bar["rod"]), width // 2]
                empty[bar["shade"]:, column] = frame[bar["shade"]:, side]
            bare.append(empty)
        write(f"RestRoad{painting}Barbell", bare)


if __name__ == "__main__":
    main()
