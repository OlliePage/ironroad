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
FRONTS = {"TravellerFront" + build for build in BUILDS}
SLOTS = (*motion.SLOTS, "weapon", "shield", "ring", "none")


def slot_for(root, item, requested):
    if not re.fullmatch(r"[a-z][a-z0-9_]*", item):
        raise ValueError("Use a catalogue ID in lower case.")
    path = root / "game/content/ironroad-content.sqlite"
    with closing(sqlite3.connect(path.resolve().as_uri() + "?mode=ro", uri=True)) as db:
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


def portrait_rows(root, item, slot):
    gear = root / "design/assets/PortraitGear"
    book = json.loads((gear / "index.json").read_text())
    portraits = book["items"]
    extras = json.loads((gear / "armour/extras.json").read_text())
    widget = root / "design/assets/WidgetGear"
    front = json.loads((widget / "index.json").read_text()).get(item, {})
    offsets = FRONTS.intersection(front.get("offsets", {}))
    present = front.get("slot") == slot and (widget / (item + ".png")).is_file()
    yield "Large widget", f"{len(offsets)}/8 offsets" if present else "missing strip"

    def exists(layer):
        return bool(layer.get("file")) and (gear / (layer["file"] + ".png")).is_file()

    empty = sum(exists(book.get("rival", {}).get(figure, {})) for figure in FRONTS)
    yield "Rook, empty kit", f"base {empty}/{len(FRONTS)}"

    entry = portraits.get(item, {})
    if entry.get("slot") != slot:
        entry = {}
    poses = ("one", "two")
    if slot == "weapon":
        if "twoHanded" in entry:
            poses = ("two",) if entry["twoHanded"] else ("one",)
        yield "Weapon", "canvas present" if exists(entry.get("weapon", {})) else "missing weapon"
    for pose in poses:
        if slot == "shield" and pose == "two":
            yield "Two hands", "shield blocked by grip, verify removal"
            continue
        keys = [f"{pose}-{figure}" for figure in FRONTS]
        frames = [book["poses"].get(key, {}) for key in keys]
        fits = [entry.get("fits", {}).get(key, {}) for key in keys]
        for label, base in (("Traveller", "base"), ("Rook", "rival")):
            parts = []
            for layer in ("base", "forearm", "fingers"):
                field = base if layer == "base" else layer
                count = sum(exists(frame.get(field, {})) for frame in frames)
                parts.append(f"{layer} {count}/{len(keys)}")
            if slot != "weapon":
                # Only a head fit can replace the shared layer with Rook's lining.
                if label == "Rook" and slot == "head":
                    count = sum(exists(fit.get("rival", fit.get("layer", {}))) for fit in fits)
                else:
                    count = sum(exists(fit.get("layer", {})) for fit in fits)
                parts.append(f"item layer {count}/{len(keys)}")
                if slot == "hands":
                    count = sum(exists(fit.get("over", {})) for fit in fits)
                    parts.append(f"item over {count}/{len(keys)}")
            yield f"{label}, {pose}-hand pose", ", ".join(parts)
        if slot == "weapon":
            continue
        if slot in ("neck", "cape", "shield", "ring"):
            found = exists(extras.get(f"{pose}-{item}", {}))
            yield f"Fitted suits, {pose}-hand pose", "extra layer" if found else "no dedicated extra"
        else:
            yield f"Fitted suits, {pose}-hand pose", "verify suit selection and joins"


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
