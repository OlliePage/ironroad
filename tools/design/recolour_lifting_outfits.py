#!/usr/bin/env python3
"""Make the six Leather and Plate pictures that had none, by recolouring approved ones.

Each keeps its approved source's drawing pixel for pixel. Only the colours change, to
those of an approved piece of the same outfit: Leather takes Leather Hood's browns and
Plate takes Plate Cuirass's steel.

    python3 tools/design/recolour_lifting_outfits.py            write the six image sets
    python3 tools/design/recolour_lifting_outfits.py --check    prove they match their sources

Needs numpy and Pillow. See design/items/approved/lifting-outfits-v1/README.md.
"""
import argparse
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
APPROVED = ROOT / "design/items/approved/armoury-runtime-v1/imagesets"
SHIPPED = ROOT / "app/sources/Shared/SkillAssets.xcassets/Items"
SCALES = {"": "1x", "@2x": "2x", "@3x": "3x"}
LEATHER = {"leather_jerkin": "fellrunners_vest", "leather_leggings": "fellrunners_breeches"}
PLATE = {"plate_helm": "blackiron_helm", "plate_greaves": "blackiron_greaves",
         "plate_gauntlets": "blackiron_gauntlets", "plate_sabatons": "blackiron_sabatons"}
STEPS = 64

# Oklab: L is lightness as the eye sees it, a and b are the colour. Working there lets a
# colour change without the shading moving. https://bottosson.github.io/posts/oklab/
TO_CONE = np.array([[.4122214708, .5363325363, .0514459929],
                    [.2119034982, .6806995451, .1073969566],
                    [.0883024619, .2817188376, .6299787005]])
TO_LAB = np.array([[.2104542553, .7936177850, -.0040720468],
                   [1.9779984951, -2.4285922050, .4505937099],
                   [.0259040371, .7827717662, -.8086757660]])


def image_path(folder, item, scale):
    return folder / f"Item_{item}.imageset" / f"Item_{item}{scale}.png"


def load(folder, item, scale):
    return np.asarray(Image.open(image_path(folder, item, scale)).convert("RGBA")).astype(np.float64) / 255


def to_lab(rgb):
    linear = np.where(rgb <= .04045, rgb / 12.92, ((rgb + .055) / 1.055) ** 2.4)
    return np.cbrt(linear @ TO_CONE.T) @ TO_LAB.T


def to_rgb(lab):
    linear = np.clip((lab @ np.linalg.inv(TO_LAB).T) ** 3 @ np.linalg.inv(TO_CONE).T, 0, 1)
    return np.where(linear <= .0031308, linear * 12.92, 1.055 * linear ** (1 / 2.4) - .055)


def hue(lab):
    return np.degrees(np.arctan2(lab[..., 2], lab[..., 1])) % 360


def chroma(lab):
    return np.hypot(lab[..., 1], lab[..., 2])


def rise(x, start, end):
    """0 below `start`, 1 above `end`, smooth between."""
    t = np.clip((x - start) / (end - start), 0, 1)
    return t * t * (3 - 2 * t)


def between(hues, start, end, soft):
    return rise(hues, start - soft, start + soft) * (1 - rise(hues, end - soft, end + soft))


def blend(lab, new, weight):
    return lab * (1 - weight[..., None]) + new * weight[..., None]


def ramp(lab, mask):
    """The masked colours from dark to light: the median colour of each of 64 equal shares."""
    colours = lab[mask]
    return np.array([np.median(share, 0) for share in np.array_split(colours[np.argsort(colours[:, 0])], STEPS)])


def along(ramp_, position):
    """The ramp's colour at each position, where 0 is its darkest and 1 its lightest."""
    p = np.clip(position, 0, 1) * (STEPS - 1)
    low = np.floor(p).astype(int)
    part = (p - low)[..., None]
    return ramp_[low] * (1 - part) + ramp_[np.minimum(low + 1, STEPS - 1)] * part


def shade(lab, where, darkest, lightest):
    """How light each pixel is, from 0 to 1, within the shading of the part `where` picks."""
    low, high = np.percentile(lab[..., 0][where], [darkest, lightest])
    return np.clip((lab[..., 0] - low) / (high - low), 0, 1)


def leather(item, scale, brown):
    """Green cloth becomes hood leather, purple cloth a darker cut of it, the trim darkens."""
    source = load(APPROVED, item, scale)
    lab, seen = to_lab(source[..., :3]), source[..., 3] > .02
    hues, strength, light = hue(lab), chroma(lab), lab[..., 0]
    dyed = rise(strength, .006, .016)
    # Dull yellow-green is cloth in shadow; the same hue when vivid or bright is stitching.
    dull = between(hues, 62, 140, 4) * dyed * (1 - rise(strength, .056, .066)) * (1 - rise(light, .58, .66))
    green = np.maximum(between(hues, 84, 140, 8) * dyed, dull) * seen
    purple = between(hues, 300, 352, 8) * dyed * seen
    trim = between(hues, 25, 72, 8) * rise(strength, .02, .04) * seen * (1 - green)
    out = blend(lab, along(brown, shade(lab, green > .5, 1, 99)), green)
    out = blend(out, along(brown, shade(lab, purple > .5, 1, 99) * .62), purple)
    out = blend(out, lab * np.array([.80, .86, .86]), trim)
    return np.dstack([to_rgb(out), source[..., 3]])


def plate(item, scale, brown, steel):
    """Blue-black metal and bronze edging become steel; black lining becomes brown leather."""
    source = load(APPROVED, item, scale)
    lab, seen = to_lab(source[..., :3]), source[..., 3] > .02
    hues, light = hue(lab), lab[..., 0]
    vivid = rise(chroma(lab), .022, .04) * seen
    bronze = between(hues, 57, 110, 5) * vivid
    metal = (1 - np.maximum(bronze, between(hues, 20, 57, 5) * vivid)) * seen
    lining = np.zeros_like(metal)
    if item != "blackiron_helm":  # it shows no lining, only a dark slot
        blueness = chroma(lab) * np.cos(np.radians(hues - 255))
        lining = metal * (1 - rise(blueness, .003, .009)) * (1 - rise(light, .33, .42)) * rise(light, .10, .17)
        # Keep filled areas, not the odd dark pixel in the metal.
        blurred = Image.fromarray((lining * 255).astype(np.uint8)).filter(
            ImageFilter.GaussianBlur(source.shape[0] * 7 / 768))
        lining = rise(np.asarray(blurred) / 255, .38, .62) * (1 - rise(light, .34, .46)) * metal
    if item == "blackiron_sabatons":  # the toes are metal however dark they are
        y, x = np.mgrid[0:source.shape[0], 0:source.shape[1]] / source.shape[0]
        lining = lining * (y < .40 + .30 * x)
    shine = shade(lab, (metal > .5) & (lining < .3), 2, 99.3)
    lifted = rise(shine, .06, .26)  # lighten the middle, leave the outlines dark
    out = blend(lab, along(steel, shine * (1 - lifted) + shine ** .54 * lifted), metal * (1 - lining))
    by_light = brown[np.argsort(brown[:, 0])]
    leathered = np.dstack([light] + [np.interp(light, by_light[:, 0], by_light[:, k]) for k in (1, 2)])
    out = blend(out, leathered, lining)
    out = blend(out, along(steel, .34 + .70 * shade(lab, bronze > .5, 1, 99)), bronze)
    return np.dstack([to_rgb(out), source[..., 3]])


def pictures(scale):
    """The six pictures at one size, as 8-bit RGBA."""
    hood, cuirass = load(SHIPPED, "leather_hood", scale), load(SHIPPED, "plate_cuirass", scale)
    hood_lab, cuirass_lab = to_lab(hood[..., :3]), to_lab(cuirass[..., :3])
    brown = ramp(hood_lab, (hood[..., 3] > .95) & (chroma(hood_lab) > .02) & (hue(hood_lab) > 25) & (hue(hood_lab) < 75))
    steel = ramp(cuirass_lab, (cuirass[..., 3] > .95) & (chroma(cuirass_lab) < .02))
    made = {item: leather(source, scale, brown) for item, source in LEATHER.items()}
    made |= {item: plate(source, scale, brown, steel) for item, source in PLATE.items()}
    return {item: (np.clip(picture, 0, 1) * 255 + .5).astype(np.uint8) for item, picture in made.items()}


def contents(item):
    images = [{"filename": f"Item_{item}{scale}.png", "idiom": "universal", "scale": name} for scale, name in SCALES.items()]
    text = json.dumps({"images": images, "info": {"author": "xcode", "version": 1}}, indent=2, separators=(",", " : "))
    return text + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--check", action="store_true", help="compare with the committed pictures instead of writing them")
    check, wrong = parser.parse_args().check, []
    for scale in SCALES:
        for item, picture in pictures(scale).items():
            path = image_path(SHIPPED, item, scale)
            listing = path.parent / "Contents.json"
            if not check:
                path.parent.mkdir(exist_ok=True)
                Image.fromarray(picture, "RGBA").save(path, optimize=True)
                listing.write_text(contents(item))
                continue
            shipped = np.asarray(Image.open(path)) if path.exists() else None
            # Another maths library may round the last bit differently; nobody can see one step in 255.
            same = shipped is not None and shipped.shape == picture.shape and np.abs(
                shipped.astype(int) - picture.astype(int)).max() <= 1
            if not same or listing.read_text() != contents(item):
                wrong.append(str(path.relative_to(ROOT)))
    if wrong:
        sys.exit("These no longer match their approved sources:\n  " + "\n  ".join(wrong))
    print(f"{'Checked' if check else 'Wrote'} {len(LEATHER) + len(PLATE)} pictures at {len(SCALES)} sizes.")


if __name__ == "__main__":
    main()
