"""Verify the exports of inspect/main.swift. Requires Pillow. Never writes artwork."""
import argparse
import hashlib
import json
from collections import Counter
from itertools import product
from pathlib import Path

from PIL import Image, ImageChops


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read(path):
    with Image.open(path) as file:
        return file.convert("RGBA").convert("RGBa")


def change(a, b):
    require(a.size == b.size, f"Mismatched canvases {a.size}, {b.size}")
    return ImageChops.difference(a, b).getbbox(alpha_only=False)


def different(a, b):
    # Original 2 January audit: count a pixel if at least one channel
    # (including alpha) has changed by 13 or more on premultiplied images.
    bands = ImageChops.difference(a, b).split()
    highest = bands[0]
    for band in bands[1:]:
        highest = ImageChops.lighter(highest, band)
    return round(sum(highest.histogram()[13:]) / (a.width * a.height), 5)


def area(im):
    alpha = im.getchannel("a")
    return sum(i*n for i, n in enumerate(alpha.crop((0, 88, im.width, im.height)).histogram())) / 255


def continuity(paths):
    rows = []
    for role in ("player", "rook"):
        for level in (5, 40, 99):
            for before, after in (("vest", "abbey"), ("abbey", "changed")):
                a, b = (read(paths["cases"] / f"{level}-{item}-{role}.png") for item in (before, after))
                head = (120, 0, 430, 180)
                fraction = different(a.crop(head), b.crop(head))
                rows.append(dict(who=role, level=level, change=before+"-"+after,
                                 headRegionDiff=fraction, reject=fraction > .01))
        for stage in range(2, 21):
            a, b = (read(paths["native"] / f"{i}-plain-{role}.png") for i in (stage-1, stage))
            gain = area(b)/area(a) - 1
            rows.append(dict(who=role, level=stage*5-4, change="linen",
                             areaChange=round(gain, 5), reject=abs(gain) > .1))
    require(len(rows) == 50, "Incomplete original audit")
    return rows


def controls(paths):
    """Hide the kit in each pose. Then compare with a separate empty loadout."""
    results = []
    for role, stage in product(("player", "rook"), range(1, 21)):
        undressed = read(paths["native"] / f"{stage}-plain-{role}.png")
        ring = read(paths["native"] / f"{stage}-ring-{role}.png")
        delta = change(undressed, ring)
        require(delta and delta[0] >= 404 and delta[2] <= 436 and delta[1] >= 424 and delta[3] <= 456,
                f"Ring changed another region at {stage}, {role}: {delta}")
        for pose in ("axe", "lift"):
            name = f"{stage}-{pose}"
            held, unarmed, hidden = (read(paths["controls"] / f"{name}{s}-{role}.png")
                                     for s in ("", "-bare", "-hidden"))
            require(change(unarmed, hidden) is None, f"Kit affected underlying character {name} {role}")
            bounds = change(held, unarmed)
            require(bounds and bounds[3] <= 505, f"Grip changed legs or weapon missing {name} {role}")
            if pose == "axe":
                require(bounds[2] <= 260 and bounds[1] >= 220, f"Axe changed the wearer {bounds}")
            else:
                require(change(held, read(paths["native"] / f"{stage}-lift-{role}.png")) is None,
                        f"Barbell differs from progression {name} {role}")
            results.append(dict(role=role, stage=stage, pose=pose, weaponBounds=bounds, ring=delta,
                                bodyArea=round(area(unarmed), 3)))
    for role, pose in product(("player", "rook"), ("axe", "lift")):
        series = [r["bodyArea"] for r in results if r["role"] == role and r["pose"] == pose]
        require(len(series) == 20 and all(1 < b/a <= 1.10 for a, b in zip(series, series[1:])),
                f"Uneven growth in {role} {pose}: {series}")
    return results


def matrix(folder):
    builds = [(k, k) for k in (1, 20, 40, 60, 80, 99)] + [(80, 20), (20, 80)]
    codes = {"".join(map(str, digits)) for base in (1, 2, 3) for digits in product((base, base+1), repeat=5)}
    expected = {f"{code}-{upper}-{lower}-{pose}-{who}.png"
                for code, (upper, lower), pose, who in product(codes, builds, ("one", "two"), ("player", "rook"))}
    records = json.loads((folder / "manifest.json").read_text())
    require(len(records) == len(expected) == 3008 and {r["file"] for r in records} == expected,
            "Wrong combinations, poses, builds or roles")
    counts = Counter()
    mapping = {}
    identities = {}
    hashes = {}
    for player, rook in zip(records[::2], records[1::2]):
        name = player["file"]
        code, upper, lower, pose, role = name.split("-")
        require(role == "player.png" and rook["file"] == name.replace("-player", "-rook"), name)
        require(not player["rival"] and rook["rival"] and all(player[k] == rook[k] for k in
                ("levels", "equipment", "width", "height", "pose")), name)
        kit = player["equipment"]
        require(len(kit) == 6 and kit["weapon"] == {"one":"wood_axe", "two":"ironbound_barbell"}[pose], name)
        for grade, slot in zip(code, ("head", "body", "legs", "hands", "feet")):
            require(mapping.setdefault((slot, grade), kit[slot]) == kit[slot], name)
        require(len(player["levels"]) == 11, name)
        for skill, value in player["levels"].items():
            leg = skill in ("glutes", "hamstrings", "quads", "calves")
            require(value == int(lower if leg else upper), name)
        pair = []
        for row in (player, rook):
            path = folder / row["file"]
            im = read(path)
            require(im.size == (720 if pose == "one" else 640, 805), name)
            require(im.getbbox() and all(q > 0 for q in im.getbbox()[:2])
                    and im.getbbox()[2] < im.width and im.getbbox()[3] < im.height, f"Clipping in {path.name}")
            digest = hashlib.sha256(im.tobytes()).hexdigest()
            require(digest not in identities or identities[digest] == name, f"Indistinguishable fits {path.name}")
            identities[digest] = name
            hashes[path.name] = hashlib.sha256(path.read_bytes()).hexdigest()
            counts[row["pose"]] += 1
            pair.append(im)
        face = change(*pair)
        require((face and face[3] <= 165) or (not face and code[0] in "34"), f"Identity mismatch {name}: {face}")
    require(len(counts) == 16 and set(counts.values()) == {188}, str(counts))
    require(len(mapping) == len(set(mapping.values())) == 20, "Incomplete item coverage")
    return dict(poses=counts, sha256=hashes)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("folder", type=Path, help="Parent of the cases, native, controls and matrix export folders")
    parser.add_argument("--prefix", default="")
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    paths = {k: args.folder / (args.prefix+k) for k in ("cases", "native", "controls", "matrix")}
    rows = continuity(paths)
    result = dict(continuity=rows, controls=controls(paths), matrix=matrix(paths["matrix"]))
    with args.out.open("x") as evidence:
        json.dump(result, evidence, indent=1)
    require(not any(r["reject"] for r in rows), "Failed original continuity audit")
    print("50 original checks, 80 same-stage controls and 3,008 wardrobe portraits checked. Inspect the artwork.")


if __name__ == "__main__":
    main()
