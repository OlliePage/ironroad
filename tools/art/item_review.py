#!/usr/bin/env python3
"""Print an item-specific Markdown review card from the catalogue and exported art.

The card deliberately starts unreviewed. File checks cannot approve a visual fit.
"""
import argparse
import csv
import json
import re
import sqlite3
from contextlib import closing
from pathlib import Path

import wardrobe_coverage as motion

ROOT = Path(__file__).resolve().parents[2]
BUILDS = ("1", "20", "40", "60", "80", "99", "Upper", "Lower")
FRONTS = tuple("TravellerFront" + build for build in BUILDS)
REGIONS = ("shoulders", "chest", "core", "upper", "forearms", "legs")
SLOTS = (*motion.SLOTS, "weapon", "shield", "ring", "none")


def catalogue(root):
    path = root / "game/content/ironroad-content.sqlite"
    return closing(sqlite3.connect(path.resolve().as_uri() + "?mode=ro", uri=True))


def slot_for(root, item, requested):
    if not re.fullmatch(r"[a-z][a-z0-9_]*", item):
        raise ValueError("Use a catalogue ID in lower case.")
    with catalogue(root) as db:
        row = db.execute("SELECT slot FROM item WHERE id = ?", (item,)).fetchone()
    if row is None:
        if requested is None:
            raise ValueError("Unknown item. Supply --slot to plan a proposed ID.")
        return requested, "proposed"
    slot = row[0] or "none"
    if requested and requested != slot:
        raise ValueError(f"The catalogue has {item} in {slot}, not {requested}.")
    if slot not in SLOTS:
        raise ValueError(f"Add review rules for the new slot {slot}.")
    return slot, "in the catalogue"


def grip_checks(root, book, item, slot, entry, exists):
    # Count against the independent rig and catalogue, never against the
    # exported handles. A missing angle or glove must stay in the denominator.
    rig = json.loads((root / "tools/art/wardrobe/rig-config.json").read_text())["one"]
    if slot == "hands":
        materials = [item]
        angles = rig["handles"]
    else:
        angle = entry.get("handle")
        weapon = rig["weapons"].get(item)
        if not angle or angle not in rig["handles"]:
            yield "Handle", "missing or unregistered one-hand angle", False
            return
        if not weapon or angle != str(180 + weapon["heading"]):
            yield "Handle", f"{angle}° does not match the weapon rig", False
        with catalogue(root) as db:
            materials = ["bare"] + [row[0] for row in db.execute(
                "SELECT id FROM item WHERE slot = 'hands' ORDER BY id")]
        angles = [angle]
    for angle in angles:
        grips = {name: book.get("handles", {}).get(name, {}).get(angle, {}) for name in materials}
        complete = True
        parts = []
        for field, label in (("palm", "palm"), ("fingers", "curl")):
            missing = [name for name, grip in grips.items() if not exists(grip.get(field))]
            complete = complete and not missing
            count = len(materials) - len(missing)
            detail = f" (missing {', '.join(missing)})" if missing else ""
            parts.append(f"{label} {count}/{len(materials)}{detail}")
        yield f"Grip at {angle}°", ", ".join(parts), complete


def portrait_rows(root, item, slot):
    gear = root / "design/assets/PortraitGear"
    book = json.loads((gear / "index.json").read_text())
    portraits = book["items"]

    def exists(layer):
        return bool(layer and layer.get("file")
                    and all(isinstance(layer.get(k), int) for k in ("x", "y", "width", "height"))
                    and layer["width"] > 0 and layer["height"] > 0
                    and (gear / (layer["file"] + ".png")).is_file())

    # An empty kit is the relaxed pose, even on a two-handed weapon's card.
    empty = sum(exists(book["poses"].get("one-" + figure, {}).get("rival")) for figure in FRONTS)
    yield "Rook, empty kit", f"base {empty}/{len(FRONTS)} in one-hand pose"

    entry = portraits.get(item, {})
    if entry.get("slot") != slot:
        entry = {}
    poses = ("one", "two")
    weapon_present = grips_present = True
    if slot == "weapon":
        with catalogue(root) as db:
            row = db.execute("SELECT two_handed FROM item WHERE id = ?", (item,)).fetchone()
        two = bool(row[0]) if row else entry.get("twoHanded")
        if two is not None:
            poses = ("two",) if two else ("one",)
        stance = two is not None and entry.get("twoHanded") is two
        if not stance:
            yield "Weapon stance", "missing or incorrect handedness"
        canvas = exists(entry.get("weapon"))
        weapon_present = stance and canvas
        yield "Weapon", "canvas present" if canvas else "missing weapon"
    if slot == "hands" or (slot == "weapon" and "one" in poses):
        for label, detail, complete in grip_checks(root, book, item, slot, entry, exists):
            grips_present = grips_present and complete
            yield label, detail
    for pose in poses:
        if slot == "shield" and pose == "two":
            yield "Two hands", "shield blocked by grip, verify removal"
            continue
        keys = [f"{pose}-{figure}" for figure in FRONTS]
        frames = [book["poses"].get(key, {}) for key in keys]
        fits = [entry.get("fits", {}).get(key, {}) for key in keys]
        definitions = [frame.get("definition", {}) for frame in frames]
        yield f"Definition, {pose}-hand pose", ", ".join(
            f"{region} {sum(exists(d.get(region)) for d in definitions)}/{len(keys)}"
            for region in REGIONS)
        fields = [] if slot == "weapon" else ["layer"]
        # A cloak closes on the chest. The sash crosses it directly, and
        # only the off-hand book has a separate carrying strap.
        fastening = (slot == "cape" and item != "ironbelly_sash") or item == "book_of_the_dead"
        if slot == "hands" or fastening or any("over" in fit for fit in fits):
            fields.append("over")
        for field in ("erase", "belt", "withGreaves", "withTallBoots"):
            required = field == "belt" and item in ("plate_greaves", "blackiron_greaves")
            if required or any(field in fit for fit in fits):
                fields.append(field)
        for label, base in (("Traveller", "base"), ("Rook", "rival")):
            parts = []
            for layer in ("base", "forearm", "fingers"):
                field = base if layer == "base" else layer
                count = sum(exists(frame.get(field, {})) for frame in frames)
                parts.append(f"{layer} {count}/{len(keys)}")
            for field in fields:
                lining = label == "Rook" and slot == "head" and field == "layer"
                count = sum(exists(fit.get("rival", fit.get(field)) if lining else fit.get(field))
                            for fit in fits)
                parts.append(f"item {field} {count}/{len(keys)}")
            yield f"{label}, {pose}-hand pose", ", ".join(parts)
        # WidgetKit compiles reduced player copies, stripping every rival key.
        # These are the input registrations, not evidence of an installed widget.
        present = sum(
            all(exists(frame.get(k)) for k in ("base", "forearm", "fingers"))
            and all(exists(definition.get(k)) for k in REGIONS)
            and all(exists(fit.get(k)) for k in fields)
            and weapon_present and (pose == "two" or grips_present)
            for frame, definition, fit in zip(frames, definitions, fits))
        yield f"Large widget, {pose}-hand pose", (
            f"PortraitGear player source {present}/{len(keys)}, verify installed export")
        if slot == "weapon":
            continue
        check = "verify joins in complete and partial sets"
        if fastening:
            check = "verify fastening and depth against the wearer"
        elif slot == "neck":
            check = "verify contact with collar, chin and raised arm"
        elif slot == "ring":
            check = "visible on bare, Twin Bell and linen fingers, covered by other gloves"
        yield f"Fitted suits, {pose}-hand pose", check


def motion_rows(root, item):
    counts, _ = motion.app_table(root / "game/sources/IronroadCore/Train/OwnBody.swift")
    rows = iter(motion.coverage_rows(root))
    poses = next(rows)[2:]
    values = next((row[2:] for row in rows if row[0] == item), ())
    coverage = dict(zip(poses, values))
    for pose, count in counts.items():
        state = coverage.get(pose, "outside register")
        if item in motion.SHARED_FITS:
            state += " via " + motion.SHARED_FITS[item]
        yield f"{pose} × {count}", state


def card(root, item, requested=None):
    slot, status = slot_for(root, item, requested)
    with (root / "docs/art/item-audit.csv").open(newline="") as source:
        audit = next((r for r in csv.DictReader(source) if r["id"] == item), {})
    rows = []
    for device in ("phone", "watch"):
        exists = (root / audit.get(device, "")).is_file()
        rows.append((f"Inventory on {device}", "image present" if exists else "missing image"))
    rows.append(("Collection, reward and detail", "inspect badges and silhouette"))
    lines = [f"# Item review · {item}", "", f"Slot **{slot}** · {status} · **Unreviewed**", "",
             "Record the revision, source master, distinguishing details and nearest competing item.",
             "Use the decisions in docs/art/item-intake.md. Fill every blank with evidence or a reason.", ""]
    if slot != "none":
        rows.extend(portrait_rows(root, item, slot))
        rows.extend([("Friends list and profile", "check player and Rook separately"),
                     ("Rook with a single find", "compare face, shoulders, waist, wrists and empty hand"),
                     ("Rook changing grips", "empty, accessory, axe, barbell, full suit, empty"),
                     ("Skills and Combat", "check gear shown and hidden"),
                     ("Camp, map and fight", "record each view separately")])
        rows.extend(motion_rows(root, item))
        lines += ["Each row below needs the painted contact studies and the rendered comparison.",
                  "Check both identities at each build, including upper 80/20 and lower 20/80. "
                  "Check local muscle extremes too.", "",
                  "| Build | Contact study | Individual and mixed outfit | Motion and rest |",
                  "|---|---|---|---|"]
        lines += [f"| {build} | | | |" for build in BUILDS]
        lines.append("")
    lines += ["| Surface or pose | Current file evidence | Decision and reason | Capture or clip |",
              "|---|---|---|---|"]
    lines += [f"| {view} | {finding} | | |" for view, finding in rows]
    lines += ["", "## Review and delivery", "",
              "- [ ] Verify the catalogue, icon exports, registers and gallery."]
    if slot != "none":
        lines += ["- [ ] Compare the same loadout across devices, transitions and the loop seam.",
                  "- [ ] Verify both motion catalogues or record why neither changed.",
                  "- [ ] Check first download, cached use, missing data and player switching."]
    lines += ["- [ ] Author records the revision, defects, corrections and final verdict.",
              "- [ ] Independent reviewer checks that revision and records a separate verdict.",
              "- [ ] Record the archive, delivery result and any remaining device limitations."]
    return "\n".join(lines) + "\n"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("item")
    parser.add_argument("--slot", choices=SLOTS, help="required before the catalogue row exists")
    args = parser.parse_args()
    try:
        print(card(ROOT, args.item, args.slot), end="")
    except ValueError as error:
        parser.error(str(error))
