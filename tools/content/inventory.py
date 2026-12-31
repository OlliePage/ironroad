#!/usr/bin/env python3
"""What the game names, what each thing still lacks, and whose every shipped file is.

    python3 tools/content/inventory.py            what is missing, by roadmap card
    python3 tools/content/inventory.py --check    refuses a gap or a file nobody has accounted for
    python3 tools/content/inventory.py --write    the same, and writes the table again

It reads the files the apps are built from: the content file, the Swift registries and
the asset folders. It compiles nothing. Two lists sit beside it. `inventory-gaps.json`
says which card brings each thing that is missing; a gap leaves it when it is filled.
`rights.json` says where every shipped picture, sound, font and set of words came from
and by what right; a file that no entry covers is refused, so nothing new can ship
without one. An entry may also say which terms were read ("terms"), what is still open
before the game is sold ("sale"), and that its files must say inside them that an image
model made them ("label"). The table is docs/operations/content-inventory.md.
"""

from __future__ import annotations

import argparse
import fnmatch
import functools
import hashlib
import json
import re
import sqlite3
import subprocess
import sys
from collections import Counter
from dataclasses import dataclass, field
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/art"))
import picture_label  # noqa: E402

CONTENT = "game/content/ironroad-content.sqlite"
GAPS = "tools/content/inventory-gaps.json"
RIGHTS = "tools/content/rights.json"
TABLE = "docs/operations/content-inventory.md"
GRAPH = "docs/roadmap/tech-tree.json"
CORE = "game/sources/IronroadCore"
FIGHTS = "docs/superpowers/plans/2026-09-04-fights-monsters-and-loot.md"
WORLD = "docs/world/world-contract.md"
SHIPPED = (".png", ".jpg", ".jpeg", ".pdf", ".svg", ".heic", ".webp", ".gif", ".ttf", ".otf", ".ttc",
           ".caf", ".wav", ".mp3", ".m4a", ".aac", ".aif", ".aiff", ".ogg", ".mp4", ".mov", ".usdz", ".usdc", ".glb")
ASPECTS = ("words", "numbers", "source", "picture")


class InventoryError(RuntimeError):
    """The files are not in the shape this script reads. Never a clean pass."""


@dataclass
class Thing:
    kind: str
    id: str
    name: str
    words: bool = True
    numbers: bool = True
    source: str = ""
    picture: str = ""
    also: set[str] = field(default_factory=set)

    def missing(self) -> list[str]:
        return [a for a in ASPECTS if not getattr(self, a)] + sorted(self.also)


# Reading

@functools.lru_cache(maxsize=None)
def text(path: str) -> str:
    return (ROOT / path).read_text(encoding="utf-8")


def enough(found, least: int, what: str):
    """A pattern that stopped matching must not look like a game with nothing missing."""
    if len(found) < least:
        raise InventoryError(f"Found {len(found)} {what}, and there are at least {least}. Has the file changed shape?")
    return found


def between(source: str, start: str, end: str) -> str:
    if start not in source:
        raise InventoryError(f"Could not find {start!r}.")
    return source.split(start, 1)[1].split(end, 1)[0]


def rows(sql: str) -> list[sqlite3.Row]:
    db = sqlite3.connect(f"file:{ROOT / CONTENT}?mode=ro", uri=True)
    db.row_factory = sqlite3.Row
    try:
        return db.execute(sql).fetchall()
    finally:
        db.close()


@functools.lru_cache(maxsize=None)
def tracked(*folders: str) -> tuple[str, ...]:
    done = subprocess.run(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--", *folders],
                          cwd=ROOT, check=True, capture_output=True, text=True)
    return tuple(sorted({p for p in done.stdout.split("\0") if p and (ROOT / p).is_file()}))


@functools.lru_cache(maxsize=None)
def pictures() -> frozenset[str]:
    """Every image set whose files are all there: an empty one draws nothing."""
    names = set()
    for path in tracked("app/sources"):
        if path.endswith(".imageset/Contents.json"):
            folder = Path(path).parent
            files = [i["filename"] for i in json.loads(text(path)).get("images", []) if i.get("filename")]
            if files and all((ROOT / folder / f).is_file() for f in files):
                names.add(folder.name.removesuffix(".imageset"))
    return frozenset(enough(names, 400, "pictures"))


def drawn(name: str | None) -> str:
    return name if name and name in pictures() else ""


def words_in(path: str, name: str) -> str:
    return path if name in text(path) else ""


# The game, kind by kind

# Given, never found, so nobody asks what one sells for.
GIVEN = "level 99 in its skill"
RIVAL_VISIT = "a win against a visiting rival"


def how_found() -> dict[str, str]:
    """How a player comes by each item, the ways open today first."""
    found: dict[str, str] = {}

    def add(ids, how: str) -> None:
        for one in ids:
            found.setdefault(one, how)

    drops = text(f"{CORE}/SessionDrops.swift")
    table = between(drops, "static let `default` = SessionDropTable", "])")
    add([i for i, chance in enough(re.findall(r'itemID: "(\w+)", kind: \.\w+, maximumChance: ([\d.]+)', table), 5, "session drops")
         if float(chance) > 0], "a workout")
    add([r["item_id"] for r in rows("SELECT item_id FROM gear_drop")], "a workout")
    known = {r["id"] for r in rows("SELECT id FROM item")}
    for file in ("EquipmentPilot", "Equipment", "Outfits"):
        add([i for i in re.findall(r'"(\w+)"', text(f"{CORE}/{file}.swift")) if i in known], "a workout")
    add(enough(re.findall(r'itemID: "(fragment_\w+)"', text(f"{CORE}/FragmentSets.swift")), 3, "fragment sets"), "a workout")
    add(enough(re.findall(r'static let itemID: ItemID = "(\w+)"', text(f"{CORE}/Whetstone.swift")), 1, "whetstones"), "a workout")
    add([r["output_id"] for r in rows("SELECT output_id FROM item_recipe")], "mixing")
    add([r["item_id"] for r in rows("SELECT item_id FROM diary_reward")], "a diary")
    add([v["cosmetic"] for v in visitors()], "a visitor")
    add(enough(re.findall(r'SmithGear\(productID: "(\w+)"', text(f"{CORE}/SmithArmour.swift")), 2, "smith's wager"),
        "the blacksmith’s wager")
    keepsakes = text(f"{CORE}/RookKeepsake.swift")
    add(enough(re.findall(r'case \w+ = "(rook_\w+)"', keepsakes), 3, "rival keepsakes"), RIVAL_VISIT)
    add([i for i in re.findall(r'"(\w+)"', text(f"{CORE}/SkillCapes.swift")) if i in known], GIVEN)
    add(re.findall(r'drop\("(\w+)"', text(f"{CORE}/SpeciesRegistry.swift")), "fights, still closed")
    add([i for i in re.findall(r'"(\w+)"', text(f"{CORE}/WildFinds.swift")) if i in known], "fights, still closed")
    add(re.findall(r'itemID: "(\w+)"', text(f"{CORE}/GatherTables.swift")), "the world, still closed")
    return found


NOT_FOUND = {"preservation_potion": "kept by those who have one; no longer found"}
# Taken out of the game on 24 September 2026. The row stays for old records, and nothing shows it.
GONE = {"coins"}


def items() -> list[Thing]:
    art = text("game/sources/IronroadContent/CatalogueArt.swift")
    instead = dict(re.findall(r'"(\w+)": "(\w+)"', between(art, "drawnInsteadOfRowName", "\n    ]")))
    moves = Counter(r["item_id"] for r in rows("SELECT item_id FROM item_move"))
    ways, drinks = how_found(), text(f"{CORE}/ItemDrinking.swift")
    out = []
    for r in enough(rows("SELECT * FROM item ORDER BY position"), 78, "items"):
        one, kind = r["id"], r["kind"]
        if one in GONE:
            continue
        # A shield and an amulet ask for nothing, and rope sandals are worn for their XP alone.
        numbers = {"weapon": moves[one] > 0 and bool(r["requirement_level"]),
                   "armour": r["defence"] > 0 or bool(r["requirement_level"]),
                   "food": r["heals"] > 0}.get(kind, True) and (
                       r["sell_price"] > 0 or bool(r["ledger_side"]) or ways.get(one) == GIVEN)
        # A drink with nothing to do is refused by the server rather than wasted.
        if kind == "potion" and one in NOT_FOUND:
            numbers = True
        elif kind == "potion" and not r["potion"]:
            numbers = f'"{one}"' in drinks or any(one == i["item_id"] for i in rows("SELECT item_id FROM item_recipe_input"))
        elif ways.get(one) == RIVAL_VISIT:
            # A permanent collection entry has no price, wearable slot or stock.
            numbers = (kind == "cosmetic" and not r["slot"] and r["log_group"] == "visitors"
                       and not r["sold_in_shop"] and r["sell_price"] == 0 and r["sell_thousandths"] is None)
        thing = Thing("item", one, r["name"], words=bool((r["examine"] or "").strip()), numbers=numbers,
                      source=ways.get(one) or NOT_FOUND.get(one, ""), picture=drawn(instead.get(one, r["asset_name"])))
        if not r["rarity"]:
            thing.also.add("rarity")
        out.append(thing)
    return out


def creatures() -> list[Thing]:
    out = []
    for block in enough(text(f"{CORE}/SpeciesRegistry.swift").split("        Species(")[1:], 18, "creatures"):
        def number(key: str) -> int:
            found = re.search(rf"\b{key}: (\d+)", block)
            return int(found[1]) if found else 0
        one, name, art = (re.search(rf'\b{k}: "([^"]+)"', block)[1] for k in ("id", "name", "art"))
        thing = Thing("creature", one, name, words=bool(re.search(r'tell: "[^"]+"', block)),
                      numbers=all(number(k) for k in ("maxHit", "accuracy", "defence", "hitPoints"))
                      and block.count("EnemyMove(") >= 2 and "drops:" in block,
                      source=words_in(FIGHTS, name))
        # Two drawings each: standing, and wound up to strike.
        thing.picture = art if drawn(art) and drawn(f"{art}_windup") else ""
        out.append(thing)
    return out


def places() -> list[Thing]:
    data = text(f"{CORE}/World/WorldRegistry+Data.swift")
    out = []
    for block in enough(between(data, "static let biomes", "\n    ]").split("WorldBiome(")[1:], 8, "regions"):
        one = re.search(r'id: "(\w+)"', block)[1]
        assets = re.findall(r'"(\w+_\d\d)"', block)
        out.append(Thing("place", one, one.replace("_", " ").capitalize(),
                         words=all(len(re.findall(r'"', between(block, f"{k}: [", "]"))) >= 4 for k in ("heads", "tails")),
                         numbers="amplitudeMM:" in block and f'biome: "{one}"' in data and "WorldPropRow(" in block,
                         source=words_in(WORLD, one), picture=one if assets and all(map(drawn, assets)) else ""))
    tails = set(re.findall(r'"(\w+)": \[', between(data, "static let kindTails", "\n    ]")))
    stages = re.findall(r'"(\w+)": "(stage_\w+)"', between(data, "static let nodeStages", "]\n"))
    # A boss's place is named after the boss, a den after what lives there, a gathering place after its table.
    named = {"waypoint": "the region's own words", "boss": "the boss", "den": "the creature", "gather": "its table"}
    sockets = set(re.findall(r'WorldStageSocket\(stage: "(\w+)"', data))
    for kind, stage in enough(stages, 8, "stages"):
        out.append(Thing("place", stage, f"{kind.capitalize()} stage", words=kind in tails or kind in named or kind == "shortcut",
                         numbers=stage in sockets, source=words_in(WORLD, stage), picture=drawn(stage)))
    gather = text(f"{CORE}/GatherTables.swift")
    for one, name in enough(re.findall(r'id: "(\w+)", name: "([^"]+)"', gather), 4, "gathering places"):
        out.append(Thing("place", one, name, numbers="perMille" in gather, source=words_in(WORLD, one), picture=drawn(f"gather_{one}")))
    return out


def exercises() -> list[Thing]:
    app = dict(re.findall(r'"([^"]+)":\s*"(Exercise[^"]+)"', text("app/sources/Shared/ExercisePicture.swift")))
    enough(app, 200, "exercise pictures")
    coverage = text(f"{CORE}/ExerciseArtworkCoverage.swift")
    none_wanted = dict(re.findall(r'"([^"]+)": "([^"]+)"', between(coverage, "exclusionReasons", "\n    ]")))
    trained = {r[0] for r in rows("SELECT DISTINCT template_id FROM exercise_attribution_skill")}
    cited = {r[0] for r in rows("SELECT DISTINCT template_id FROM exercise_attribution_citation")}
    out = []
    for r in enough(rows("SELECT * FROM exercise_attribution ORDER BY title, template_id"), 430, "exercises"):
        one = r["template_id"]
        out.append(Thing("exercise", one, r["title"], words=bool(r["title"] and r["rationale"]),
                         # One that trains no skill says why in its notes.
                         numbers=one in trained or bool(r["notes"]),
                         source="a study" if one in cited else "anatomy" if r["basis"] == "anatomy" else "",
                         picture=drawn(app.get(one)) or ("none wanted" if one in none_wanted else "")))
    return out


def skills() -> list[Thing]:
    swift, icon = text(f"{CORE}/Skill.swift"), text("app/sources/Shared/SkillIcon.swift")
    names = dict(re.findall(r'case \.(\w+): "([^"]+)"', between(swift, "var displayName: String {\n        switch self {\n        case .chest", "\n        }")))
    names["chest"] = "Chest"
    icons = dict(re.findall(r'case \.(\w+): "(Skill\w+)"', icon))
    lifting = set(re.findall(r"\.(\w+)", between(swift, "var category: Category", ".lifting\n")))
    groups = set(re.findall(r"\.(\w+)", between(swift, "var powerGroup: PowerGroup", "\n    }")))
    cases = enough(re.findall(r"\n    case (\w+)", between(swift, "public enum Skill", "public enum Category")), 15, "skills")
    out = []
    for one in cases:
        out.append(Thing("skill", one, names.get(one, ""), words=one in names, numbers=one in groups,
                         source="lifts" if one in lifting else "Apple Health", picture=drawn(icons.get(one))))
    for one in cases:
        # Until a pet is drawn it wears its skill's icon with a small mark (PhonePetArt).
        out.append(Thing("pet", f"pet_{one}", f"{names.get(one, '')} pet", source="its skill's workouts", picture=drawn(f"Pet{one.capitalize()}")))
    return out


@functools.lru_cache(maxsize=None)
def visitors() -> tuple[dict, ...]:
    out, source = [], text(f"{CORE}/RandomEvents.swift")
    names = dict(re.findall(r'case \.(\w+): "([^"]+)"', between(source, "enum RandomEventVisitorNames", "\n    }")))
    for block in between(source, "static let all: [RandomEventVisitor] = [", "\n    ]").split("RandomEventVisitor(")[1:]:
        one = re.search(r"id: \.(\w+)", block)[1]
        out.append({"id": one, "name": names[one],
                    "cosmetic": re.search(r'cosmeticItemID: "(\w+)"', block)[1],
                    "words": all(re.search(rf'{k}: "[^"]+"', block) for k in ("arrivalLine", "farewellLine")),
                    "numbers": "templates: [." in block})
    return tuple(enough(out, 6, "visitors"))


def others() -> list[Thing]:
    out = [Thing("visitor", v["id"], v["name"], words=v["words"], numbers=v["numbers"], source="a scored workout",
                 picture=drawn(f"{v['id'][0].upper()}{v['id'][1:]}Character") or drawn(f"Visitor{v['id'][0].upper()}{v['id'][1:]}Backdrop"))
           for v in visitors()]
    # Rook is drawn once before the scene. All three scene pictures are required.
    rival = between(text(f"{CORE}/RandomEvents.swift"), "let rook = RandomEventVisitor(", "\n    public static func")
    scenes = ("VisitorRookRoad", "VisitorRookYard", "VisitorRookInn")
    out.append(Thing("visitor", "rook", "Rook", words="arrivalLine:" in rival and "farewellLine:" in rival,
                     numbers=".rookMatch" in rival, source="a scored workout",
                     picture=", ".join(scenes) if all(map(drawn, scenes)) else ""))
    tasks = Counter(r["diary_id"] for r in rows("SELECT diary_id FROM diary_task"))
    for r in enough(rows("SELECT * FROM diary ORDER BY position"), 10, "diaries"):
        out.append(Thing("diary", r["id"], f"{r['name']} Diary", words=bool(r["motto"]), numbers=tasks[r["id"]] > 0,
                         source="recorded workouts", picture=r["icon"]))
    return out


def everything() -> list[Thing]:
    return items() + creatures() + places() + exercises() + skills() + others()


# The list of what is missing

def gap_problems(things: list[Thing], listed: list[dict], cards: dict[str, str]) -> tuple[list[str], list[tuple[dict, list[Thing]]]]:
    """Each gap belongs to one entry of the list, and each entry still has gaps."""
    problems, grouped = [], [(entry, []) for entry in listed]
    for thing in things:
        for lacking in thing.missing():
            owners = [g for g in grouped if g[0]["kind"] == thing.kind and lacking in g[0]["lacks"]
                      and thing.id in g[0].get("ids", [thing.id]) and thing.id not in g[0].get("except", [])]
            if len(owners) != 1:
                problems.append(f"{thing.kind} {thing.id} ({thing.name}) has no {lacking}, and "
                                + ("no entry" if not owners else "more than one entry") + f" of {GAPS} covers it.")
            for owner in owners[:1]:
                if thing not in owner[1]:
                    owner[1].append(thing)
    for entry, found in grouped:
        what = f"{entry['kind']} {'/'.join(entry['lacks'])} for {entry['card']}"
        if not found:
            problems.append(f"{what}: nothing is missing any more; delete the entry from {GAPS}.")
        for one in sorted(set(entry.get("ids", [])) - {t.id for t in found}):
            problems.append(f"{what}: {one} is not missing it, or no longer exists; delete it from {GAPS}.")
        if entry["card"] not in cards:
            problems.append(f"{what}: {entry['card']} is not a card on the roadmap.")
    return problems, grouped


def roadmap_cards() -> dict[str, str]:
    nodes = json.loads(text(GRAPH))["nodes"]
    return {n["id"]: n["title"] for n in (nodes if isinstance(nodes, list) else nodes.values())}


# Whose every shipped file is

RIGHTS_WORDS = {"ours": "Ours", "made for us": "Made for us with an image tool", "supplied": "Given to us by Ollie",
                "cleared": "Cleared by Ollie", "Apple's": "Apple's, for use in apps", "unclear": "NOT CLEAR"}


def shipped() -> list[str]:
    """What a build carries. Developer builds alone carry the folders app/project.yml leaves out of Release."""
    # The training figures are folder resources in the iOS and Watch targets.
    files = [p for p in tracked("app/sources", "design/assets/own-body") if p.lower().endswith(SHIPPED)]
    return enough([p for p in files if not any(left_out(part) for part in Path(p).parts)], 700, "shipped files")


@functools.lru_cache(maxsize=None)
def left_out(name: str) -> bool:
    found = re.search(r'EXCLUDED_SOURCE_FILE_NAMES: "([^"]+)"', text("app/project.yml"))
    if not found:
        raise InventoryError("app/project.yml no longer says what a release leaves out.")
    return any(fnmatch.fnmatchcase(name, pattern) for pattern in found[1].split())


def digest(path: str) -> str:
    return hashlib.sha256((ROOT / path).read_bytes()).hexdigest()


def file_problems(files: list[str], ledger: dict) -> tuple[list[str], list[tuple[dict, list[str]]]]:
    problems, grouped = [], [(entry, []) for entry in ledger["files"]]
    for path in files:
        owners = [g for g in grouped if any(fnmatch.fnmatchcase(path, p) for p in g[0]["paths"])
                  and not any(fnmatch.fnmatchcase(path, p) for p in g[0].get("except", []))]
        if len(owners) != 1:
            problems.append(f"{path}: " + ("nobody has said where it came from; add it to " if not owners
                                           else "more than one entry speaks for it in ") + RIGHTS + ".")
        for owner in owners[:1]:
            owner[1].append(path)
    for entry, found in grouped:
        if not found:
            problems.append(f"{entry['what']}: no shipped file is left; delete the entry from {RIGHTS}.")
        if entry.get("hashes"):
            # Each file's own hash was written down when it was approved.
            written = "".join(text(p) for p in entry["hashes"])
            for path in found:
                if digest(path) not in written:
                    problems.append(f"{path}: this is not the file that was recorded. Record the new one, or put the old one back.")
    for package in sorted(set(re.findall(r"product: (\w+)", text("app/project.yml"))) - {"IronroadCore"}):
        problems.append(f"{package}: the apps now carry this code. Say whose it is in {RIGHTS}, and in this check.")
    for entry in ledger["files"] + ledger["words"]:
        if entry["right"] not in RIGHTS_WORDS:
            problems.append(f"{entry['what']}: {entry['right']!r} is not one of {', '.join(RIGHTS_WORDS)}.")
        if entry["right"] == "unclear" and not entry.get("ask"):
            problems.append(f"{entry['what']}: it says the right is not clear but not what would settle it.")
        for path in entry["evidence"] + entry.get("hashes", []) + entry.get("label", []):
            if not (ROOT / path).exists():
                problems.append(f"{entry['what']}: {path} is not there.")
    return problems, grouped


# The table

def table(things: list[Thing], gaps, files, ledger: dict, cards: dict[str, str]) -> str:
    out = ["# What the game names, and what it still lacks", "",
           "Written by `python3 tools/content/inventory.py --write`. Do not edit it by hand: change the game, or the lists",
           f"`{GAPS}` and `{RIGHTS}`, and write it again. `--check` refuses a table that is behind.", "",
           "| | How many | Words | Numbers | Where it comes from | Picture |", "|---|---|---|---|---|---|"]
    for kind, plural in (("item", "Items"), ("creature", "Creatures"), ("place", "Places"), ("exercise", "Exercises"),
                         ("skill", "Skills"), ("pet", "Pets"), ("visitor", "Visitors"), ("diary", "Diaries")):
        group = [t for t in things if t.kind == kind]
        cells = [str(len(group))] + [("all" if (n := sum(bool(getattr(t, a)) for t in group)) == len(group) else f"{n} of {len(group)}") for a in ASPECTS]
        out.append(f"| {plural} | " + " | ".join(cells) + " |")
    out += ["", "## Missing, by card", ""]
    for card in sorted({e["card"] for e, _ in gaps}):
        out += [f"### {cards.get(card, card)} (`{card}`)", ""]
        for entry, found in gaps:
            if entry["card"] == card:
                names = ", ".join(sorted({t.name for t in found}))
                lacks = " and ".join(entry["lacks"])
                out += [f"- **{len(found)} without {'a ' if lacks in ('picture', 'rarity', 'source') else ''}{lacks}.** {entry['why']} {names}."]
        out.append("")
    ways = Counter(t.source or "no way yet" for t in things if t.kind == "item")
    out += ["## How a player comes by an item", ""] + [f"- {how[0].upper()}{how[1:]}: {n}" for how, n in ways.most_common()] + [""]
    out += ["## Whose it is", "", "| What | Files | By what right | Where it came from |", "|---|---|---|---|"]
    counted = [(e, len(f)) for e, f in files] + [(e, None) for e in ledger["words"]]
    for entry, count in counted:
        out.append(f"| {entry['what']} | {'' if count is None else count} | {RIGHTS_WORDS[entry['right']]} | {entry['from']} |")
    out += ["", "## Without a clear right", ""]
    unclear = [(e, c) for e, c in counted if e.get("ask")]
    out += [f"- **{e['what']}.** {e['ask']}" for e, _ in unclear] or ["Nothing."]
    out += ["", "## Clear for a free game, open before it is sold", ""]
    out += [f"- **{e['what']}.** {e['sale']}" for e, _ in counted if e.get("sale")] or ["Nothing."]
    out += ["", "## Terms that were read", ""]
    for entry, _ in counted:
        if entry.get("terms"):
            out += [f"**{entry['what']}**", ""] + [f"- {line}" for line in entry["terms"]] + [""]
    if not out[-1]:
        out.pop()
    out += ["", "## Things with a picture, a sound or words but no file", "",
            "The apps' small drawn marks are code (`app/sources/Shared/PixelIcon.swift` and its neighbours). They use Apple's own symbols and",
            "system sounds by name, and no code by anybody else: every app target builds on `IronroadCore` alone.", ""]
    return "\n".join(out)


def run(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true", help="fail on anything unaccounted for, or a table that is behind")
    mode.add_argument("--write", action="store_true", help="write the table again")
    options = parser.parse_args(argv)

    things, cards, ledger = everything(), roadmap_cards(), json.loads(text(RIGHTS))
    problems, gaps = gap_problems(things, json.loads(text(GAPS)), cards)
    more, files = file_problems(shipped(), ledger)
    problems += more + picture_label.problems()
    page = table(things, gaps, files, ledger, cards)
    if options.write:
        (ROOT / TABLE).write_text(page, encoding="utf-8")
    elif options.check and (not (ROOT / TABLE).exists() or text(TABLE) != page):
        problems.append(f"{TABLE} is behind. Write it again: python3 tools/content/inventory.py --write")
    for entry, found in sorted(gaps, key=lambda g: g[0]["card"]):
        print(f"{entry['card']}: {len(found)} {entry['kind']}(s) without {'/'.join(entry['lacks'])}")
    for entry in ledger["files"] + ledger["words"]:
        if entry.get("ask"):
            print(f"no clear right: {entry['what']}")
        if entry.get("sale"):
            print(f"clear for a free game, open before it is sold: {entry['what']}")
    for problem in problems:
        print(f"PROBLEM: {problem}", file=sys.stderr)
    print(f"{len(things)} things named, {sum(len(f) for _, f in files)} files shipped, {len(problems)} problem(s).")
    return 1 if problems else 0


if __name__ == "__main__":
    try:
        sys.exit(run())
    except (InventoryError, picture_label.LabelError) as error:
        sys.exit(f"PROBLEM: {error}")
