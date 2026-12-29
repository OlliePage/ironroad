#!/usr/bin/env python3
"""The equipment ladder's rows (`it-equipment-ladder`), put into both copies of the content.

    python3 tools/content/rows/equipment_ladder.py             writes the rows
    python3 tools/content/rows/equipment_ladder.py --check     says what a run would change, and changes nothing

Git cannot merge game/content/ironroad-content.sqlite, so when another branch's copy of
that file is kept, take its BuiltInContent.swift with it and run this again. It can run
any number of times. It writes the compiled copy in the exact text the content tool
writes, and stops if it cannot first reproduce the copy that is there. It compiles
nothing: `python3 tools/content/content.py check` still has the last word.

The numbers are Ollie's from September 2026, in
design/concepts/items/2026-09-23-armoury/items.json, and for the three capes, which that
list only names, in the approved Armoury catalogue. This file holds every row to them
before it writes one. Why each price and rate is what it is:
docs/superpowers/specs/2026-12-29-equipment-ladder-design.md
"""
import json
import re
import sqlite3
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SWIFT = ROOT / "game/sources/IronroadCore/Content/BuiltInContent.swift"
DB = ROOT / "game/content/ironroad-content.sqlite"
DRAFT = ROOT / "design/concepts/items/2026-09-23-armoury/items.json"
APPROVED = ROOT / "design/items/approved/armoury-v1/balance-draft/catalogue.json"
HEAD = ("// Generated from game/content/ironroad-content.sqlite by the content check\n"
        "// (python3 tools/content/content.py check). Do not edit by hand.\n"
        "enum BuiltInContent {\n    static let json = ##\"\"\"\n")
TAIL = "\n    \"\"\"##\n}\n"

SHOP, FOUND = 1, 0
CRUSH, EDGE = "back|shoulders", "forearms|triceps"

# id, skill, level, two hands, (first move, power), (second move, power, stagger), type, muscles behind it, shop
WEAPONS = [
    ("sandbag_cosh", "core", 1, 0, ("Thump", 8), ("Wallop", 10, 0), "crush", CRUSH, SHOP),
    ("chalked_hatchet", "shoulders", 10, 0, ("Chop", 10), ("Hack", 12, 0), "slash", CRUSH, SHOP),
    ("skipping_rope_lash", "calves", 20, 0, ("Lash", 13), ("Crack", 16, 0), "slash", EDGE, FOUND),
    ("hex_bar_halberd", "hamstrings", 40, 1, ("Hook", 18), ("Sweep", 22, 20), "slash", EDGE, FOUND),
    ("larch_caber", "back", 45, 1, ("Topple", 21), ("Toss", 25, 25), "crush", CRUSH, FOUND),
    ("tidewrack_greatsword", "back", 70, 1, ("Undertow", 30), ("Breaker", 35, 25), "slash", EDGE, FOUND),
    ("wheelwrights_axle", "quads", 75, 1, ("Roll Out", 32), ("Axlebreak", 38, 35), "crush", CRUSH, FOUND),
    ("blued_steel_barbell", "chest", 25, 1, ("Press", 15), ("Slam", 18, 15), "crush", CRUSH, FOUND),
    ("star_iron_barbell", "quads", 50, 1, ("Press", 23), ("Slam", 27, 25), "crush", CRUSH, FOUND),
    ("lodestone_barbell", "back", 75, 1, ("Press", 31), ("Groundshaker", 36, 30), "crush", CRUSH, FOUND),
]
# id, slot, skill, level, defence, shop
ARMOUR = [
    ("linen_vest", "body", "endurance", 1, 3, SHOP),
    ("hobnailed_boots", "feet", "endurance", 5, 2, SHOP),
    ("linen_wrist_wraps", "hands", "flexibility", 1, 1, SHOP),
    ("bumper_plate_buckler", "shield", "endurance", 10, 5, FOUND),
    ("iron_plate_targe", "shield", "endurance", 30, 10, FOUND),
    ("basalt_tower_shield", "shield", "endurance", 60, 18, SHOP),
    ("heather_kilt", "legs", "flexibility", 10, 5, FOUND),
    ("cape_of_the_iron_bar", "cape", "chest", 99, 3, FOUND),
    ("cape_of_the_long_road", "cape", "endurance", 99, 3, FOUND),
    ("cape_of_the_still_hour", "cape", "prayer", 99, 3, FOUND),
]
LOOKS = [("belted_plaid", "cape"), ("gilded_laurel", "head")]
FOOD = [("mug_of_raw_eggs", 8, FOUND), ("bowl_of_porridge", 18, SHOP), ("kipper", 22, SHOP),
        ("roast_hen_and_barley", 40, SHOP), ("fell_haggis", 75, FOUND)]
POTIONS = [("oxblood_draught", "strength", 30)]
JUNK = ["bent_collar_clip", "frayed_skipping_rope", "cracked_iron_plate", "sweat_stained_towel", "odd_glove",
        "empty_shaker_flask", "bog_iron_lump", "wolf_chewed_boot", "drowned_hymnal"]

# Found in workouts or given for them. Everything else comes from the road.
WORKOUTS = {"blued_steel_barbell", "star_iron_barbell", "lodestone_barbell", "gilded_laurel",
            "cape_of_the_iron_bar", "cape_of_the_long_road", "cape_of_the_still_hour"}
# What anybody can have today, so the item log shows its slot. The rest wait there
# until they are found.
OPEN_TODAY = {"blued_steel_barbell", "cape_of_the_iron_bar", "cape_of_the_long_road", "cape_of_the_still_hour"}
# Only a thing with a picture is found in a workout.
GEAR_DROPS = {"blued_steel_barbell": 400.0}
FIRST_POSITION = 700

# What the shop pays, in thousandths of a Kinetic: the settled 2, 4 and 8 for gear, by
# the level it asks for, and a quarter, a half or one for the rest, by rarity. The
# strongest grade, the capes and the rarest looks have no price, as Blackiron has none.
GEAR_PRICES = [(1, 2_000), (20, 4_000), (45, 8_000), (70, None)]
JUNK_PRICES = {"common": 250, "uncommon": 500, "rare": 1_000}
# Pieces already in the game that only lacked a price (question 30).
PRICE_SETS = ("abbey", "still_hour", "fellrunner", "tidewalker")
PRICE_ALSO = ("night_divers_goggles",)


def gear_price(level):
    return [price for first, price in GEAR_PRICES if first <= level][-1]


def dump(value, depth=0):
    """Foundation's prettyPrinted, sortedKeys and withoutEscapingSlashes."""
    pad, inner = "  " * depth, "  " * (depth + 1)
    if isinstance(value, dict):
        body = ",\n".join(f"{inner}{json.dumps(k, ensure_ascii=False)} : {dump(value[k], depth + 1)}" for k in sorted(value))
        return "{\n" + body + "\n" + pad + "}"
    if isinstance(value, list):
        return "[\n" + ",\n".join(inner + dump(v, depth + 1) for v in value) + "\n" + pad + "]"
    if isinstance(value, float) and value.is_integer():
        return str(int(value))
    return json.dumps(value, ensure_ascii=False)


def swift(document):
    return HEAD + "\n".join("    " + line for line in dump(document).split("\n")) + TAIL


def read_compiled():
    text = SWIFT.read_text(encoding="utf-8")
    assert text.startswith(HEAD) and text.endswith(TAIL), "BuiltInContent.swift has another shape now"
    document = json.loads("\n".join(line[4:] for line in text[len(HEAD):-len(TAIL)].split("\n")))
    assert swift(document) == text, "the compiled copy could not be reproduced, so nothing was written"
    return document, text


def words(path, name):
    """One of the game's own lists of words, read out of its Swift."""
    source = (ROOT / path).read_text(encoding="utf-8")
    body = source.split(f"static let {name}: Set<String>", 1)[1].split("]\n", 1)[0]
    return set(re.findall(r'"([^"]+)"', re.sub(r"//.*", "", body)))


def refused(text, banned):
    """`CopyTokeniser.violations`, in Python."""
    tokens = [re.sub(r"('s|')$", "", t) for t in re.findall(r"[^\W\d_]+(?:'[^\W\d_]*)*", text.lower().replace("\u2019", "'"))]
    joined = f" {' '.join(tokens)} "
    return sorted(w for w in banned if (f" {w} " in joined if " " in w else w in tokens))


def the_rows():
    """Every row, each held to September's list."""
    raw = json.loads(DRAFT.read_text(encoding="utf-8"))
    draft = {i["id"]: i for i in (raw["items"] if isinstance(raw, dict) else raw)}
    for item in json.loads(APPROVED.read_text(encoding="utf-8"))["items"]:
        if draft.get(item["asset_id"], {}).get("kind") == "award":
            draft[item["asset_id"]].update(kind=item["kind"], defence=item["defence"])
    rows, moves, wrong = [], [], []

    def add(id, kind, slot=None, skill=None, level=None, defence=0, heals=0, potion=None, percent=0,
            two=0, shop=0, muscles=None):
        d = draft[id]
        ours = (kind, slot, [skill, level] if skill else None, defence, heals, bool(two))
        theirs = (d["kind"], d.get("slot"), d.get("req"), d.get("defence") or 0, d.get("heals") or 0, bool(d.get("twoHanded")))
        if ours != theirs or shop != ("shop" in (d.get("sources") or [])):
            wrong.append(f"{id}: {ours}, shop {shop}, and September has {theirs}, {d.get('sources')}")
        # September's list gives junk a rarity of its own. The game's five have none for it.
        rarity = "common" if kind == "junk" else d["rarity"]
        price = gear_price(level) if kind in ("weapon", "armour") else JUNK_PRICES.get(rarity)
        rows.append({
            "id": id, "position": FIRST_POSITION + len(rows), "name": d["name"], "kind": kind, "slot": slot,
            "requirement_skill": skill, "requirement_level": level, "set_id": None, "defence": defence, "heals": heals,
            "potion": potion, "potion_percent": percent, "sell_price": d.get("sell") or 0, "ledger_side": 0,
            "two_handed": two, "sold_in_shop": shop, "asset_name": f"Item_{id}", "damage_skills": muscles,
            "log_group": "workouts" if id in WORKOUTS else "monsters", "log_when_found": 0 if id in OPEN_TODAY else 1,
            "examine": d["lore"], "rarity": rarity, "sell_thousandths": price,
        })

    for id, skill, level, two, first, second, kind, muscles, shop in WEAPONS:
        add(id, "weapon", "weapon", skill, level, two=two, shop=shop, muscles=muscles)
        ours = [[first[0], first[1], 1, 0], [second[0], second[1], 2, second[2]]]
        if ours != draft[id]["moves"] or kind != draft[id]["dmg"]:
            wrong.append(f"{id}: {ours} {kind}, and September has {draft[id]['moves']} {draft[id]['dmg']}")
        for place, (name, power, cost, stagger) in enumerate(ours, 1):
            moves.append({"item_id": id, "position": place, "name": name, "power": power, "damage_type": kind,
                          "stamina_cost": cost, "stagger_percent": stagger})
    for id, slot, skill, level, defence, shop in ARMOUR:
        add(id, "armour", slot, skill, level, defence=defence, shop=shop)
    for id, slot in LOOKS:
        add(id, "cosmetic", slot)
    for id, heals, shop in FOOD:
        add(id, "food", heals=heals, shop=shop)
    for id, effect, percent in POTIONS:
        add(id, "potion", potion=effect, percent=percent)
    for id in JUNK:
        add(id, "junk")

    policy, style = "game/sources/IronroadCore/DisplayCopyPolicy.swift", "game/sources/IronroadCore/FightSurfaceStyle.swift"
    anywhere = set().union(*(words(policy, n) for n in ("exercises", "loads", "counts", "schedules")))
    skills = set(re.findall(r"case (\w+)$", (ROOT / "game/sources/IronroadCore/Skill.swift").read_text(encoding="utf-8").split("{", 1)[1], re.M))
    in_fights = anywhere | words(style, "bannedWords") | skills
    for row in rows:
        wrong += [f"{row['id']} name: {w}" for w in refused(row["name"], in_fights)]
        wrong += [f"{row['id']} words: {w}" for w in refused(row["examine"], anywhere)]
    for move in moves:
        wrong += [f"{move['item_id']} {move['name']}: {w}" for w in refused(move["name"], in_fights)]
    return rows, moves, wrong


CAMEL = {"requirement_skill": "requirementSkill", "requirement_level": "requirementLevel", "set_id": "setID",
         "potion_percent": "potionPercent", "sell_price": "sellPrice", "ledger_side": "ledgerSide", "two_handed": "twoHanded",
         "sold_in_shop": "soldInShop", "asset_name": "assetName", "damage_skills": "damageSkills", "log_group": "logGroup",
         "log_when_found": "logWhenFound", "sell_thousandths": "sellThousandths", "item_id": "itemID", "damage_type": "damageType",
         "stamina_cost": "staminaCost", "stagger_percent": "staggerPercent", "one_in": "oneIn"}
FLAGS = {"ledger_side", "two_handed", "sold_in_shop", "log_when_found"}


def compiled(row):
    return {CAMEL.get(k, k): bool(v) if k in FLAGS else v for k, v in row.items() if v is not None}


def main():
    check = "--check" in sys.argv
    rows, moves, wrong = the_rows()
    if wrong:
        sys.exit("\n".join(wrong))
    document, before = read_compiled()
    for table, key in (("items", lambda i: (i["position"], i["id"])), ("itemMoves", lambda m: (m["itemID"], m["position"])),
                       ("gearDrops", lambda d: d["itemID"])):
        assert document[table] == sorted(document[table], key=key), f"{table} is in another order now"
    ids = {row["id"] for row in rows}
    taken = {i["position"] for i in document["items"] if i["id"] not in ids}
    clash = sorted(taken & {row["position"] for row in rows})
    assert not clash, f"positions {clash} are taken; move FIRST_POSITION"

    document["items"] = [i for i in document["items"] if i["id"] not in ids] + [compiled(r) for r in rows]
    document["itemMoves"] = [m for m in document["itemMoves"] if m["itemID"] not in ids] + [compiled(m) for m in moves]
    document["gearDrops"] = ([d for d in document["gearDrops"] if d["itemID"] not in ids]
                             + [{"itemID": i, "oneIn": n} for i, n in GEAR_DROPS.items()])
    prices = {}
    for item in document["items"]:
        if item["id"] not in ids and (item.get("setID") in PRICE_SETS or item["id"] in PRICE_ALSO) and "sellThousandths" not in item:
            prices[item["id"]] = item["sellThousandths"] = gear_price(item["requirementLevel"])
    document["items"].sort(key=lambda i: (i["position"], i["id"]))
    document["itemMoves"].sort(key=lambda m: (m["itemID"], m["position"]))
    document["gearDrops"].sort(key=lambda d: d["itemID"])
    after = swift(document)

    db = sqlite3.connect(f"file:{DB}?mode={'ro' if check else 'rw'}", uri=True)
    if check:
        copy = sqlite3.connect(":memory:")
        db.backup(copy)
        db.close()
        db = copy
    everything = "SELECT * FROM {} ORDER BY 1, 2"
    tables = ("item", "item_move", "gear_drop")
    was = {t: db.execute(everything.format(t)).fetchall() for t in tables}
    with db:
        marks = ",".join("?" * len(ids))
        for table, column in (("gear_drop", "item_id"), ("item_move", "item_id"), ("item", "id")):
            db.execute(f"DELETE FROM {table} WHERE {column} IN ({marks})", sorted(ids))
        for table, some in (("item", rows), ("item_move", moves)):
            names = list(some[0])
            db.executemany(f"INSERT INTO {table} ({','.join(names)}) VALUES ({','.join(':' + n for n in names)})", some)
        db.executemany("INSERT INTO gear_drop (item_id, one_in) VALUES (?, ?)", GEAR_DROPS.items())
        db.executemany("UPDATE item SET sell_thousandths = ? WHERE id = ?", [(p, i) for i, p in prices.items()])
        now = {t: db.execute(everything.format(t)).fetchall() for t in tables}
        columns = [c[1] for c in db.execute("PRAGMA table_info(item)")]
        stored = [compiled(dict(zip(columns, r))) for r in db.execute("SELECT * FROM item ORDER BY position, id")]
        assert stored == document["items"], "the file and the compiled copy would disagree"
    db.close()
    changes = after != before or was != now
    if not check and after != before:
        SWIFT.write_text(after, encoding="utf-8")
    print(f"{len(rows)} items, {len(moves)} moves, {len(prices)} prices filled in: "
          + ("nothing to change" if not changes else "would be written" if check else "written"))
    return 1 if check and changes else 0


if __name__ == "__main__":
    sys.exit(main())
