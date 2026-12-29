#!/usr/bin/env python3
"""Deterministic derivation of four visually-distinct lamp grades.

Lesser and standard are derived from RoadwardenLampStandard.png (existing
approved lamp silhouette/pose). Greater and radiant are derived from their
OWN original ornate masters (domed teardrop-finial / fluted tall-finial
lids) recovered from the durable library and from git history at commit
6a6f2702 (the last commit before the first lamp-distinctness pass), per
Ollie's 27 Sep 17:45 UTC review: "Keep fancier shapes for the top two" — a
recolour of one shared silhouette is not acceptable for those two grades.

Each grade gets an independent recolour (body + flame via separate HSV
targets), a non-uniform scale/aspect change (silhouette size/proportion, not
just tint), and a grade-specific light treatment (halo glow, radiating rays).
Output goes to a dated durable source folder plus straight into the xcasset
imagesets and regenerated 48/96/144 icons, mirroring
tools/art/roadwarden/export.py's own icon convention (alpha bbox crop, 84%
content fraction).

Usage: python3 tools/art/roadwarden/make_lamps.py [durable-library-output-dir] [--only grade,grade,...]
Defaults the durable output to
/Volumes/2TB_SSD_Storage/MacOffload/Libraries/Ironroad/Art/2026-09-27-roadwarden-lamp-distinct/art
--only restricts which grades are (re)generated, e.g. --only=greater,radiant
"""

import hashlib
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

ROOT = Path(__file__).resolve().parents[3]
STANDARD_MASTER = (
    ROOT
    / "app/sources/iOS/RoadwardenAssets.xcassets/RoadwardenLampStandard.imageset/RoadwardenLampStandard.png"
)
# The original (pre-distinctness-pass) ornate greater/radiant masters, kept
# by Ollie's 27 Sep decision instead of the shared-silhouette standard master.
# Verified by sha256 against both the durable generation library and the
# xcasset blob at git commit 6a6f2702 (see README/manifest for both hashes).
ORIGINAL_MASTERS_DIR = Path(
    "/Volumes/2TB_SSD_Storage/MacOffload/Libraries/Ironroad/Art/2026-09-24-roadwarden-finish/art"
)
GRADE_MASTERS = {
    "lesser": STANDARD_MASTER,
    "standard": STANDARD_MASTER,
    "greater": ORIGINAL_MASTERS_DIR / "lamp-greater.png",
    "radiant": ORIGINAL_MASTERS_DIR / "lamp-radiant.png",
}
CATALOG = ROOT / "app/sources/iOS/RoadwardenAssets.xcassets"
DEFAULT_LIBRARY_OUT = Path(
    "/Volumes/2TB_SSD_Storage/MacOffload/Libraries/Ironroad/Art/2026-09-27-roadwarden-lamp-distinct/art"
)
_positional = [a for a in sys.argv[1:] if not a.startswith("--")]
LIBRARY_OUT = Path(_positional[0]) if _positional else DEFAULT_LIBRARY_OUT
_only_arg = next((a for a in sys.argv[1:] if a.startswith("--only")), None)
ONLY_GRADES = (
    set(_only_arg.split("=", 1)[1].split(","))
    if _only_arg and "=" in _only_arg
    else None
)
CANVAS = 1254

# Flame region in the 1254px master, hand-located from a crop inspection
# (flame-crop2.png in the review scratch dir): tip near (145,245), wick
# base near (145,485). Soft elliptical weight, not a hard mask.
FLAME_CX, FLAME_CY = 145, 365
FLAME_RX, FLAME_RY = 115, 145


def rgb_to_hsv(rgb):
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    maxc = np.max(rgb, axis=-1)
    minc = np.min(rgb, axis=-1)
    v = maxc
    delta = maxc - minc
    s = np.where(maxc == 0, 0, delta / np.where(maxc == 0, 1, maxc))
    rc = np.where(delta == 0, 0, (maxc - r) / np.where(delta == 0, 1, delta))
    gc = np.where(delta == 0, 0, (maxc - g) / np.where(delta == 0, 1, delta))
    bc = np.where(delta == 0, 0, (maxc - b) / np.where(delta == 0, 1, delta))
    h = np.zeros_like(maxc)
    h = np.where(maxc == r, (bc - gc), h)
    h = np.where(maxc == g, 2.0 + rc - bc, h)
    h = np.where(maxc == b, 4.0 + gc - rc, h)
    h = (h / 6.0) % 1.0
    h = np.where(delta == 0, 0, h)
    return np.stack([h, s, v], axis=-1)


def hsv_to_rgb(hsv):
    h, s, v = hsv[..., 0], hsv[..., 1], hsv[..., 2]
    i = np.floor(h * 6.0)
    f = h * 6.0 - i
    p = v * (1.0 - s)
    q = v * (1.0 - f * s)
    t = v * (1.0 - (1.0 - f) * s)
    i = i.astype(int) % 6
    conds = [i == k for k in range(6)]
    r = np.select(conds, [v, q, p, p, t, v])
    g = np.select(conds, [t, v, v, q, p, p])
    b = np.select(conds, [p, p, t, v, v, q])
    return np.stack([r, g, b], axis=-1)


def recolor(rgb01, hue, sat_scale, sat_floor, val_scale, val_gain=1.0):
    hsv = rgb_to_hsv(rgb01)
    h = np.full_like(hsv[..., 0], hue)
    s = np.clip(hsv[..., 1] * sat_scale + sat_floor, 0, 1)
    v = np.clip(hsv[..., 2] * val_scale * val_gain, 0, 1)
    return hsv_to_rgb(np.stack([h, s, v], axis=-1))


def flame_weight(w, h):
    yy, xx = np.mgrid[0:h, 0:w]
    d = ((xx - FLAME_CX) / FLAME_RX) ** 2 + ((yy - FLAME_CY) / FLAME_RY) ** 2
    weight = np.clip(1.0 - d, 0, 1) ** 1.5
    return weight


def resize_canvas(rgba, content_scale, aspect_y):
    """Crop to alpha bbox, apply non-uniform resize, re-centre on a fresh canvas."""
    alpha = rgba.getchannel("A")
    box = alpha.getbbox()
    crop = rgba.crop(box)
    bw, bh = crop.size
    target_w = int(CANVAS * content_scale)
    target_h = int(CANVAS * content_scale * aspect_y * (bh / bw))
    # keep target within canvas with an 8% margin, matching the icon convention
    max_dim = int(CANVAS * 0.92)
    if target_w > max_dim:
        scale = max_dim / target_w
        target_w = int(target_w * scale)
        target_h = int(target_h * scale)
    if target_h > max_dim:
        scale = max_dim / target_h
        target_w = int(target_w * scale)
        target_h = int(target_h * scale)
    resized = crop.resize(
        (max(1, target_w), max(1, target_h)), Image.Resampling.LANCZOS
    )
    canvas = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    ox = (CANVAS - resized.width) // 2
    # ground the lamp slightly below centre, like the original composition (foot near bottom third)
    oy = int(CANVAS * 0.56) - int(resized.height * 0.62)
    canvas.alpha_composite(resized, (ox, oy))
    return canvas


def add_glow(canvas, tint, radius, opacity):
    alpha = canvas.getchannel("A")
    glow_alpha = alpha.filter(ImageFilter.GaussianBlur(radius))
    glow_arr = np.array(glow_alpha).astype(np.float32) / 255.0
    glow_arr = np.clip(glow_arr * opacity, 0, 1)
    glow_rgba = np.zeros((CANVAS, CANVAS, 4), dtype=np.float32)
    glow_rgba[..., 0] = tint[0]
    glow_rgba[..., 1] = tint[1]
    glow_rgba[..., 2] = tint[2]
    glow_rgba[..., 3] = glow_arr
    glow_img = Image.fromarray((glow_rgba * 255).astype(np.uint8), "RGBA")
    base = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    base.alpha_composite(glow_img)
    base.alpha_composite(canvas)
    return base


def add_rays(canvas, cx, cy, tint, count=8, length=560, width_deg=5.5, opacity=0.35):
    yy, xx = np.mgrid[0:CANVAS, 0:CANVAS].astype(np.float32)
    dx = xx - cx
    dy = yy - cy
    dist = np.sqrt(dx * dx + dy * dy)
    ang = (np.degrees(np.arctan2(dy, dx)) + 360) % 360
    ray_alpha = np.zeros((CANVAS, CANVAS), dtype=np.float32)
    for k in range(count):
        center_ang = (k * 360.0 / count + 12) % 360
        diff = np.abs(((ang - center_ang + 180) % 360) - 180)
        band = np.clip(1.0 - diff / width_deg, 0, 1)
        falloff = np.clip(1.0 - dist / length, 0, 1) ** 1.3
        ray_alpha = np.maximum(ray_alpha, band * falloff)
    ray_alpha = np.clip(ray_alpha * opacity, 0, 1)
    rays_rgba = np.zeros((CANVAS, CANVAS, 4), dtype=np.float32)
    rays_rgba[..., 0] = tint[0]
    rays_rgba[..., 1] = tint[1]
    rays_rgba[..., 2] = tint[2]
    rays_rgba[..., 3] = ray_alpha
    rays_img = Image.fromarray((rays_rgba * 255).astype(np.uint8), "RGBA")
    rays_img = rays_img.filter(ImageFilter.GaussianBlur(6))
    base = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    base.alpha_composite(rays_img)
    base.alpha_composite(canvas)
    return base


GRADES = {
    "lesser": dict(
        body_hue=0.58,
        body_sat_scale=0.35,
        body_sat_floor=0.08,
        body_val_scale=0.72,
        flame_hue=0.06,
        flame_sat_scale=0.75,
        flame_sat_floor=0.05,
        flame_val_scale=0.62,
        content_scale=0.60,
        aspect_y=0.90,
        glow=None,
        rays=None,
    ),
    "standard": dict(
        body_hue=0.08,
        body_sat_scale=0.85,
        body_sat_floor=0.10,
        body_val_scale=0.92,
        flame_hue=0.10,
        flame_sat_scale=0.95,
        flame_sat_floor=0.0,
        flame_val_scale=1.0,
        content_scale=0.76,
        aspect_y=1.0,
        glow=None,
        rays=None,
    ),
    "greater": dict(
        body_hue=0.58,
        body_sat_scale=0.22,
        body_sat_floor=0.05,
        body_val_scale=1.08,
        flame_hue=0.56,
        flame_sat_scale=0.55,
        flame_sat_floor=0.10,
        flame_val_scale=1.18,
        content_scale=0.90,
        aspect_y=1.08,
        glow=dict(tint=(0.55, 0.72, 1.0), radius=42, opacity=0.55),
        rays=None,
    ),
    "radiant": dict(
        body_hue=0.12,
        body_sat_scale=1.05,
        body_sat_floor=0.12,
        body_val_scale=1.15,
        flame_hue=0.13,
        flame_sat_scale=0.9,
        flame_sat_floor=0.08,
        flame_val_scale=1.35,
        content_scale=1.0,
        aspect_y=1.16,
        glow=dict(tint=(1.0, 0.85, 0.35), radius=55, opacity=0.75),
        rays=dict(tint=(1.0, 0.92, 0.55), count=8, length=600, opacity=0.4),
    ),
}


def make_grade(name, params, master_rgba):
    arr = np.array(master_rgba).astype(np.float32) / 255.0
    rgb, alpha = arr[..., :3], arr[..., 3]
    h, w = alpha.shape
    fw = flame_weight(w, h)

    body_rgb = recolor(
        rgb,
        params["body_hue"],
        params["body_sat_scale"],
        params["body_sat_floor"],
        params["body_val_scale"],
    )
    flame_rgb = recolor(
        rgb,
        params["flame_hue"],
        params["flame_sat_scale"],
        params["flame_sat_floor"],
        params["flame_val_scale"],
    )

    fw3 = fw[..., None]
    out_rgb = body_rgb * (1 - fw3) + flame_rgb * fw3
    out = np.dstack([out_rgb, alpha])
    out = np.clip(out * 255, 0, 255).astype(np.uint8)
    recoloured = Image.fromarray(out, "RGBA")

    shaped = resize_canvas(recoloured, params["content_scale"], params["aspect_y"])

    result = shaped
    if params["glow"]:
        g = params["glow"]
        result = add_glow(result, g["tint"], g["radius"], g["opacity"])
    if params["rays"]:
        ry = params["rays"]
        # flame now sits roughly where resize_canvas grounded it; approximate its centre
        cx, cy = (
            CANVAS // 2,
            int(CANVAS * 0.56) - int(shaped.height * 0.30)
            if False
            else CANVAS // 2 - 10,
        )
        result = add_rays(
            result,
            CANVAS // 2,
            int(CANVAS * 0.30),
            ry["tint"],
            ry["count"],
            ry["length"],
            opacity=ry["opacity"],
        )

    return result


def sha256_bytes(b):
    return hashlib.sha256(b).hexdigest()


def write_icon(catalog, name, im):
    iconname = name + "Icon"
    iconfolder = catalog / f"{iconname}.imageset"
    iconfolder.mkdir(parents=True, exist_ok=True)
    box = im.getchannel("A").getbbox()
    crop = im.crop(box)
    variants = []
    for scale in [1, 2, 3]:
        px = 48 * scale
        content = crop.copy()
        content.thumbnail(
            (round(px * 0.84), round(px * 0.84)), Image.Resampling.LANCZOS
        )
        canvas = Image.new("RGBA", (px, px))
        canvas.alpha_composite(
            content, ((px - content.width) // 2, (px - content.height) // 2)
        )
        filename = f"{iconname}@{scale}x.png"
        canvas.save(iconfolder / filename, optimize=True)
        variants.append(
            {"filename": filename, "idiom": "universal", "scale": f"{scale}x"}
        )
    (iconfolder / "Contents.json").write_text(
        json.dumps(
            {"images": variants, "info": {"author": "xcode", "version": 1}}, indent=2
        )
        + "\n"
    )
    return {
        "asset": iconname,
        "sizes": [48, 96, 144],
        "alpha_bounds": list(box),
        "content_fraction": 0.84,
    }


def main():
    LIBRARY_OUT.mkdir(parents=True, exist_ok=True)
    manifest_path = LIBRARY_OUT.parent / "lamp-distinct-manifest.json"
    existing = json.loads(manifest_path.read_text()) if manifest_path.exists() else None
    entries_by_asset = {e["asset"]: e for e in existing["entries"]} if existing else {}

    master_cache = {}
    for grade, params in GRADES.items():
        if ONLY_GRADES is not None and grade not in ONLY_GRADES:
            continue
        master_path = GRADE_MASTERS[grade]
        if master_path not in master_cache:
            master_cache[master_path] = (
                Image.open(master_path).convert("RGBA"),
                sha256_bytes(master_path.read_bytes()),
            )
        master_rgba, master_sha = master_cache[master_path]

        result = make_grade(grade, params, master_rgba)

        source_path = LIBRARY_OUT / f"lamp-{grade}.png"
        result.save(source_path, optimize=True)
        source_sha = sha256_bytes(source_path.read_bytes())

        asset_name = f"RoadwardenLamp{grade.title()}"
        folder = CATALOG / f"{asset_name}.imageset"
        folder.mkdir(parents=True, exist_ok=True)
        result.save(folder / f"{asset_name}.png", optimize=True)
        (folder / "Contents.json").write_text(
            json.dumps(
                {
                    "images": [{"filename": f"{asset_name}.png", "idiom": "universal"}],
                    "info": {"author": "xcode", "version": 1},
                    "properties": {"preserves-vector-representation": False},
                },
                indent=2,
            )
            + "\n"
        )
        export_sha = sha256_bytes((folder / f"{asset_name}.png").read_bytes())

        icon_entry = write_icon(CATALOG, asset_name, result)

        is_original_ornate = master_path != STANDARD_MASTER
        entries_by_asset[asset_name] = {
            "asset": asset_name,
            "source": str(source_path),
            "source_sha256": source_sha,
            "derived_from_master": str(master_path),
            "master_sha256": master_sha,
            "pixels": list(result.size),
            "color_space": "sRGB",
            "profile_rule": (
                "Derived deterministically from the grade's own original ornate"
                " lamp master (kept per Ollie's 27 Sep 2026 review) by"
                " tools/art/roadwarden/make_lamps.py (recolour + non-uniform"
                " scale + glow/rays); no new illustration"
                if is_original_ornate
                else "Derived deterministically from the approved standard-grade lamp master by tools/art/roadwarden/make_lamps.py (recolour + non-uniform scale + glow/rays); no new illustration"
            ),
            "export_sha256": export_sha,
            "icon": icon_entry,
        }
        print(
            f"{grade}: {result.size} master={master_path} source={source_path} export_sha256={export_sha[:16]}..."
        )

    manifest_path.write_text(
        json.dumps(
            {
                "version": 2,
                "date": "2026-09-27",
                "reason": (
                    "Owner review 27 Sep 2026 17:45 UTC: lamps too similar to"
                    " each other; keep fancier shapes for greater/radiant"
                    " (their own original ornate masters), lesser/standard"
                    " unchanged from the first pass"
                ),
                "script": "tools/art/roadwarden/make_lamps.py",
                "grade_masters": {g: str(p) for g, p in GRADE_MASTERS.items()},
                "entries": list(entries_by_asset.values()),
            },
            indent=2,
        )
        + "\n"
    )
    print("manifest ->", manifest_path)


if __name__ == "__main__":
    main()
