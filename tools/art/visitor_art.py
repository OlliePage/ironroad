"""Put the approved visitor pictures into the app: the scenes, and the rewards cut from their backgrounds.

    uv run --no-project --with pillow python tools/art/visitor_art.py

Nothing is repainted. A scene goes in as it is. A reward was painted on flat cream inside a dark outline, so the cream is
filled away from the edges and from the holes named below, and the outline's soft edge is kept. The scarf and the wreath
come with a clear background already. Each file that an image model made keeps saying so (picture_label.py), and a new
source that does not say what made it stops the export. Running it again gives the same files. Needs Pillow; it is not
part of the test gate.
"""
from collections import deque
import hashlib
import json
from pathlib import Path
import struct

from PIL import Image, ImageCms

import picture_label

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "design/concepts/random-events/2026-12-28-visitor-choices"
RECORD = SOURCE / "exports.json"
SCENES = {"drystone-waller": "VisitorQuarrymanBackdrop", "gatepost": "VisitorIronbellyBackdrop",
          "floating-llama": "VisitorFloatingLlamaBackdrop", "withy": "VisitorWillowBackdrop", "stoker": "VisitorStokerBackdrop"}
# The picture, and a point inside each hole that the background shows through.
REWARDS = {
    "reward-ring": ("Item_quarryman_ring", [(539, 601)]),
    "reward-sash": ("Item_ironbelly_sash", [(410, 316), (594, 310)]),
    "reward-scarf": ("Item_llama_wool_scarf", None),        # made on a clear background by visitor_keepsakes.py
    "reward-wreath": ("Item_willow_wreath", None),
}
DRAWN = {"reward-wreath"}               # drawn by our own script, so no image model has to be named
SRGB = bytearray(ImageCms.ImageCmsProfile(ImageCms.createProfile("sRGB")).tobytes())
SRGB[24:36] = struct.pack(">6H", 2026, 12, 28, 23, 29, 11)      # one fixed date, so that running it again gives the same files
SRGB = bytes(SRGB)
NEAR = 30       # how far a pixel may be from the background and still be background
FILL = 0.80     # how much of the canvas the longer side of a reward takes, as the other items do


def far(a, b):
    return max(abs(a[0] - b[0]), abs(a[1] - b[1]), abs(a[2] - b[2]))


def cut_out(picture, holes):
    picture = picture.convert("RGB")
    wide, high = picture.size
    px = picture.load()
    paper = px[6, 6]
    clear = bytearray(wide * high)
    queue = deque()
    edge = [(x, y) for x in range(wide) for y in (0, high - 1)] + [(x, y) for y in range(high) for x in (0, wide - 1)]
    for x, y in edge + holes:
        if far(px[x, y], paper) > NEAR:
            if (x, y) in holes:
                raise SystemExit(f"{(x, y)} is not background: {px[x, y]} beside {paper}")
            continue
        if not clear[y * wide + x]:
            clear[y * wide + x] = 1
            queue.append((x, y))
    while queue:
        x, y = queue.popleft()
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if 0 <= nx < wide and 0 <= ny < high and not clear[ny * wide + nx] and far(px[nx, ny], paper) <= NEAR:
                clear[ny * wide + nx] = 1
                queue.append((nx, ny))

    out = Image.new("RGBA", (wide, high), (0, 0, 0, 0))
    to = out.load()
    for y in range(high):
        for x in range(wide):
            if clear[y * wide + x]:
                continue
            here = px[x, y]
            around = [(nx, ny) for ny in range(max(0, y - 2), min(high, y + 3)) for nx in range(max(0, x - 2), min(wide, x + 3))]
            if not any(clear[ny * wide + nx] for nx, ny in around):
                to[x, y] = here + (255,)
                continue
            # On the rim: part outline, part paper. The outline is the darkest colour beside it.
            ink = min((px[nx, ny] for nx, ny in around), key=sum)
            share = min(1.0, far(here, paper) / max(1, far(ink, paper)))
            if share > 0.02:
                to[x, y] = tuple(max(0, min(255, round((c - (1 - share) * p) / share))) for c, p in zip(here, paper)) + (round(255 * share),)
    return out


def save(image, path, source):
    path.parent.mkdir(parents=True, exist_ok=True)
    image.save(path, icc_profile=SRGB, optimize=True)
    if source.stem not in DRAWN:
        picture_label.carry(source, path)
    return {"file": str(path.relative_to(ROOT)), "pixels": list(image.size), "sha256": hashlib.sha256(path.read_bytes()).hexdigest()}


def contents(folder, images):
    value = {"images": images, "info": {"author": "xcode", "version": 1}}
    (folder / "Contents.json").write_text(json.dumps(value, indent=2) + "\n")


def export():
    record = []
    for name, asset in SCENES.items():
        source = SOURCE / f"{name}.png"
        folder = ROOT / f"app/sources/iOS/RoadwardenAssets.xcassets/{asset}.imageset"
        made = save(Image.open(source).convert("RGB"), folder / f"{asset}.png", source)
        contents(folder, [{"filename": f"{asset}.png", "idiom": "universal"}])
        record.append({"asset": asset, "source": source.name, "source_sha256": hashlib.sha256(source.read_bytes()).hexdigest(), "files": [made]})
    for name, (asset, holes) in REWARDS.items():
        source = SOURCE / f"{name}.png"
        item = Image.open(source).convert("RGBA") if holes is None else cut_out(Image.open(source), holes)
        item = item.crop(item.getchannel("A").point(lambda a: 255 if a > 16 else 0).getbbox())
        folder = ROOT / f"app/sources/Shared/SkillAssets.xcassets/Items/{asset}.imageset"
        made, images = [], []
        for scale in (1, 2, 3):
            side = 256 * scale
            size = [round(length * side * FILL / max(item.size)) for length in item.size]
            canvas = Image.new("RGBA", (side, side), (0, 0, 0, 0))
            # Premultiplied while it shrinks, so the clear pixels' colour never bleeds into the rim.
            small = item.convert("RGBa").resize(size, Image.Resampling.LANCZOS).convert("RGBA")
            canvas.paste(small, ((side - size[0]) // 2, (side - size[1]) // 2))
            file = f"{asset}{'' if scale == 1 else f'@{scale}x'}.png"
            made.append(save(canvas, folder / file, source))
            images.append({"filename": file, "idiom": "universal", "scale": f"{scale}x"})
        contents(folder, images)
        record.append({"asset": asset, "source": source.name, "source_sha256": hashlib.sha256(source.read_bytes()).hexdigest(), "files": made})
    RECORD.write_text(json.dumps({"tool": "tools/art/visitor_art.py", "exports": record}, indent=2) + "\n")


if __name__ == "__main__":
    export()
