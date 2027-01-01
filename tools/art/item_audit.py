"""Reconcile inventory art with both bag renderers and the approved Armoury.

Run with --write after a catalogue or art change. Use --check to validate both
reports without writing. Paths identify packaged source candidates, not proof
of an installed release. The poses column counts book entries, not frames.
"""
from __future__ import annotations

import argparse
from collections import Counter, defaultdict
from contextlib import closing
import csv
import hashlib
import io
import json
from pathlib import Path
import re
import sqlite3
import sys

from PIL import Image

from wardrobe_coverage import SHARED_FITS

ROOT = Path(__file__).resolve().parents[2]
SHARED = Path("app/sources/Shared/SkillAssets.xcassets")
PHONE = Path("app/sources/iOS/RoadwardenAssets.xcassets")
PACKS = Path("design/items/approved")
GUIDE = Path("design/items/candidates/field-guide-v1")
RUNTIME = PACKS / "armoury-runtime-v1"
ALLOW = Path("game/tests/Allowlists")
ITEMS = Path("docs/art/item-audit.csv")
EXPORTS = Path("docs/art/item-exports.csv")


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def listed(path):
    rows = [line.split("#", 1)[0].strip() for line in path.read_text().splitlines()]
    values = [r.split()[0] for r in rows if r]
    require(len(values) == len(set(values)), f"Repeated entry in {path}")
    return set(values)


def reconcile(label, actual, expected):
    require(actual == expected, f"{label}: unexpected {sorted(actual - expected)}, missing {sorted(expected - actual)}")


def inspect_set(folder, base=256):
    """Read all renditions. Phone Roadwarden assets use a single unscaled illustration."""
    records = json.loads((folder / "Contents.json").read_text())["images"]
    scales = {None: None} if base is None else {f"{k}x": k * base for k in (1, 2, 3)}
    images = {}
    for record in records:
        scale = record.get("scale")
        require(scale in scales and scale not in images, f"Bad or duplicate scale in {folder}")
        filename = record["filename"]
        require(Path(filename).name == filename and filename.endswith(".png"), f"Invalid filename in {folder}")
        path = folder / filename
        with Image.open(path) as png:
            require(png.format == "PNG" and png.mode == "RGBA", f"Expected RGBA PNG in {path}")
            size = scales[scale] or png.width
            require(png.size == (size, size), f"Incorrect dimensions {png.size} in {path}")
            alpha = png.getchannel("A")
            # High-quality CoreGraphics resampling can round full opacity to 254.
            low, high = alpha.getextrema()
            require(low == 0 and high >= 254, f"Missing solid art or transparency in {path}")
        images[scale] = path
    require(images.keys() == scales.keys(), f"Incomplete scale set in {folder}")
    reconcile(str(folder), set(folder.glob("*.png")), set(images.values()))
    return images["3x" if base is not None else None]


def artwork_names(root):
    # Read the same exceptions the native catalogue checker uses and compare
    # them to the shared bag. WatchBagArt substitutes five compact icons.
    checker = (root / "game/sources/IronroadContent/CatalogueArt.swift").read_text()
    block = re.search(r"let drawnInsteadOfRowName:[^=]+=\s*\[([^\]]+)\]", checker)
    require(block, "Missing alias dictionary in CatalogueArt")
    names = dict(re.findall(r'"(\w+)":\s*"(\w+)"', block.group(1)))
    swift = (root / "app/sources/Shared/ItemArtwork.swift").read_text()
    actual = dict(re.findall(r'case "(\w+)":\s*name = "(\w+)"', swift))
    require(names and names == actual, "Reconcile CatalogueArt with ItemArtworkAsset")
    # Unlike the literal aliases, the pendant is selected via EquipmentArtAsset.
    require('case "road_amulet": name = EquipmentArtAsset.roadAmulet.assetName' in swift
            and 'self == .roadAmulet ? "Item_road_amulet_compact"' in swift,
            "Review the compact amulet lookup")
    watch = (root / "app/sources/watchOS/WatchEquipmentScreens.swift").read_text()
    require(r'"RoadwardenLamp\(grade.rawValue.capitalized)Icon"' in watch
            and '"RoadwardenBootsIcon"' in watch, "Review Watch-specific inventory lookups")
    return names


def catalogue(root):
    db = (root / "game/content/ironroad-content.sqlite").as_uri()
    with closing(sqlite3.connect(db + "?mode=ro", uri=True)) as content:
        content.row_factory = sqlite3.Row
        return [dict(row) for row in content.execute(
            "SELECT id, name, kind, coalesce(slot, '') AS slot, asset_name AS asset FROM item ORDER BY position, id"
        )]


def guide_assets(root):
    """Pin each compact export to a single cell and the item named in the original prompt."""
    pack = root / GUIDE
    manifest = json.loads((pack / "manifest.json").read_text())
    checksums = {}
    names = set()
    for entry in manifest["assets"]:
        key, source, index = entry["asset_id"], pack / entry["source"], entry["cell"]
        if source not in checksums:
            checksums[source] = hashlib.sha256(source.read_bytes()).hexdigest()
        require(checksums[source] == entry["source_sha256"], f"Source changed for {key}")
        order = re.search(r"^cells: (.+)$", source.with_suffix(".prompt.txt").read_text(), re.M)
        require(order and len(order[1].split()) == 6 and 0 <= index < 6 and order[1].split()[index] == key,
                f"Check field guide cell for {key}")
        require(entry["asset_name"] == "Item_" + key and key not in names, f"Check export name for {key}")
        names.add(key)
    receipts = json.loads((pack / "runtime-exports.json").read_text())["exports"]
    expected = {(key, scale) for key in names for scale in (1, 2, 3)}
    for export in receipts:
        key, scale = export["asset_id"], export["scale"]
        require((key, scale) in expected, f"Unexpected field guide export for {key} @{scale}x")
        expected.remove((key, scale))
        name = "Item_" + key
        file = name + ("" if scale == 1 else f"@{scale}x") + ".png"
        data = (root / SHARED / "Items" / (name + ".imageset") / file).read_bytes()
        require(file == export["file"] and hashlib.sha256(data).hexdigest() == export["sha256"],
                f"Re-export {file} with swift tools/design/export_equipment_pilot.swift --field-guide")
    require(not expected, f"Incomplete field guide exports: {sorted(expected)}")
    return names


def origins(root):
    result = dict.fromkeys(guide_assets(root), GUIDE.name)
    for pack in ("equipment-pilot-v2", "reward-potions-v1", "reward-fragments-v1", "armoury-runtime-v1"):
        manifest = json.loads((root / PACKS / pack / "manifest.json").read_text())
        for record in manifest["assets"]:
            result[record["asset_id"]] = record.get("source_pack", pack)
    # Recipes documented in design/items/{approved/lifting-outfits-v1,composed-v1}
    # and tools/art/visitor_art.py. The compact amulet replaced the AD-033 master.
    for pack, ids in {
        "lifting-outfits-v1": "leather_jerkin leather_leggings plate_helm plate_greaves plate_gauntlets plate_sabatons",
        "composed-v1": "knurled_tabard twinbell_bracers chalked_cape mile_eaters_leggings summit_hood "
                       "tidewater_amulet stoker_gauntlets tattered_cape strength_draught hawkeye_tonic "
                       "stoneskin_draught lotus_band bread stew pie",
        "visitor": "quarryman_ring ironbelly_sash llama_wool_scarf willow_wreath",
        "roadwarden": "roadwarden_boots lamp_lesser lamp_standard lamp_greater lamp_radiant",
        "ironbound-barbell": "ironbound_barbell",
        "road-amulet-compact": "road_amulet",
        "smith-wager": "silver_stag_cuirass golden_stag_cuirass",
        "rook-visitor": "rook_plum_knot rook_missing_page rook_last_laugh",
    }.items():
        result.update(dict.fromkeys(ids.split(), pack))
    return result


def drawables(root, aliases, packs=None):
    packs = origins(root) if packs is None else packs
    shared, phone = {}, {}
    for folder in sorted((root / SHARED / "Items").rglob("*.imageset")):
        key = folder.stem
        require(key not in shared, f"Duplicate item set {key}")
        small = key.startswith("Roadwarden") and key.endswith("Icon")
        compact = packs.get(key.removeprefix("Item_")) in (GUIDE.name, "rook-visitor")
        shared[key] = inspect_set(folder, 48 if small else 160 if compact else 256).relative_to(root)
    barbell = root / SHARED / "EquipmentIronboundBarbell.imageset"
    shared[barbell.stem] = inspect_set(barbell).relative_to(root)
    for key in aliases.values():
        if key.startswith("Roadwarden"):
            phone[key] = inspect_set(root / PHONE / f"{key}.imageset", None).relative_to(root)
    return shared, phone


def audit(root):
    rows = catalogue(root)
    aliases = artwork_names(root)
    packs = origins(root)
    shared, full = drawables(root, aliases, packs)
    book = json.loads((root / "design/assets/own-body/book.json").read_text())
    pictures = book["pictures"]
    poses = Counter(item for layers in pictures.values()
                    for item in {s for layer in layers for s in layer.get("items", [])})
    ids = {row["id"] for row in rows}
    for item, drawing in SHARED_FITS.items():
        require(drawing in poses and item not in poses, f"Check the shared fit for {item}")
        poses[item] = poses[drawing]
    require(not (aliases.keys() - ids), f"Unknown aliases in CatalogueArt: {aliases.keys() - ids}")
    require(not (poses.keys() - ids), f"Unknown kit in the wardrobe book: {poses.keys() - ids}")
    owners = defaultdict(list)
    for row in rows:
        owners[row["asset"]].append(row["id"])
    gaps, used = set(), set()
    for row in rows:
        key, asset = row["id"], row["asset"]
        name = aliases.get(key, asset)
        if key == "road_amulet":
            require(asset == "Item_road_amulet_compact", "Reconcile the pendant with its catalogue row")
        watch = name + "Icon" if name in full else name
        phone_path, watch_path = full.get(name, shared.get(name)), shared.get(watch)
        require(bool(phone_path) == bool(watch_path), f"Only one bag has {key}")
        notes = []
        if not phone_path:
            gaps.add(key)
            if key == "coins":
                origin = "retired"
                notes.append("Currency uses the Kinetics pouch")
            else:
                origin = "missing"
                notes.append("Bronze box fallback")
        else:
            used.add(watch)
            origin = packs.get(key, packs.get(asset.removeprefix("Item_")))
            require(origin, f"Record the source of {key} in origins()")
            if key in aliases:
                notes.append(f"Bag alias {name}" + (f", Watch {watch}" if name != watch else ""))
            if key == "road_amulet" and "Item_road_amulet" in shared:
                notes.append("Compact pendant replaces Item_road_amulet, retained as the original")
            others = [other for other in owners[asset] if other != key]
            if others:
                notes.append("Shares art with " + ", ".join(others))
        row.update(phone=str(phone_path or ""), watch=str(watch_path or ""),
                   poses=poses[key], origin=origin, notes=". ".join(notes))
    reconcile("Catalogue gaps", gaps, listed(root / ALLOW / "catalogue-art-gaps.txt"))
    # AD-034 switched the release renderer to the compact pendant.
    reconcile("Unclaimed item sets", set(shared) - used - {"Item_road_amulet"}, set())
    return rows


def exports(root, rows):
    """An empty game_item_id may still match an item by asset_id."""
    store = root / RUNTIME
    manifest = json.loads((store / "manifest.json").read_text())
    by_id = {row["id"]: row for row in rows}
    report, pending = [], set()
    for rec in manifest["assets"]:
        key, asset = rec["asset_id"], rec["asset_name"]
        item = by_id.get(rec["game_item_id"] or key)
        source = (store / rec["source"]).resolve()
        require(hashlib.sha256(source.read_bytes()).hexdigest() == rec["source_sha256"], f"Changed source {source}")
        folder = store / "imagesets" / f"{asset}.imageset"
        best = inspect_set(folder)
        if item:
            require(item["asset"] == asset and item["phone"], f"Unexpected registration for {key}")
            shipped = (root / item["phone"]).parent
            for file in [folder / "Contents.json", *folder.glob("*.png")]:
                require(file.read_bytes() == (shipped / file.name).read_bytes(), f"Export differs from app: {file}")
        else:
            pending.add(key)
        report.append(dict(id=key, name=rec["name"], approval=rec["approval_id"],
                           source=source.relative_to(root), export=best.relative_to(root),
                           item=item["id"] if item else "", status="in app" if item else "deferred"))
    reconcile("Deferred armoury", pending, listed(root / ALLOW / "armoury-v1-deferred.txt"))
    reconcile("Approved sets", {p.stem for p in (store / "imagesets").glob("*.imageset")},
              {entry["asset_name"] for entry in manifest["assets"]})
    return report


def publish(path, records, write):
    out = io.StringIO()
    writer = csv.DictWriter(out, fieldnames=list(records[0]), lineterminator="\n")
    writer.writeheader()
    writer.writerows(records)
    data = out.getvalue().encode()
    if write:
        path.write_bytes(data)
    else:
        require(path.is_file() and path.read_bytes() == data, f"Stale {path}. Run item_audit.py --write")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--check", action="store_true")
    mode.add_argument("--write", action="store_true")
    args = parser.parse_args()
    rows = audit(ROOT)
    approved = exports(ROOT, rows)
    publish(ROOT / ITEMS, rows, args.write)
    publish(ROOT / EXPORTS, approved, args.write)
    print(f"{len(rows)} items, {sum(bool(r['phone']) for r in rows)} with bag art, "
          f"{sum(r['origin'] == 'missing' for r in rows)} missing, "
          f"{sum(r['origin'] == 'retired' for r in rows)} retired. "
          f"{len(approved)} approved Armoury exports, {sum(not r['item'] for r in approved)} deferred.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, IndexError, sqlite3.Error) as exc:
        sys.exit(f"Item audit failed: {exc}")
