"""Print the markdown drop table for the design document, straight from odds.json."""

import json
from pathlib import Path

items = json.loads((Path(__file__).with_name("odds.json")).read_text())["items"]
ORDER = ["legendary", "epic", "rare", "uncommon", "common", "junk"]
KIND = {
    "weapon": "Weapon",
    "armour": "Armour",
    "trinket": "Trinket",
    "cosmetic": "Cosmetic",
    "award": "Mastery cape",
    "food": "Food",
    "potion": "Potion",
    "junk": "Junk",
    "ledger": "XP item",
    "ingredient": "Ingredient",
    "consumable": "Fight consumable",
}


def fight(it):
    out = []
    if it["moves"]:
        a, b = it["moves"]
        out.append(
            f"{it['dmg'].title()}: {a[0]} {a[1]}, {b[0]} {b[1]}"
            + (f" ({b[3]}% stagger)" if b[3] else "")
        )
    if it["defence"]:
        out.append(f"Defence {it['defence']}")
    if it["heals"] and not it["fight"]:
        out.append(f"Heals {it['heals']}")
    if it["fight"]:
        out.append(it["fight"])
    return "; ".join(out) or "—"


def row(it):
    o = it["odds"]
    kind = KIND[it["kind"]] + (
        f" ({it['slot']})" if it.get("slot") and it["slot"] != "weapon" else ""
    )
    if it["twoHanded"]:
        kind += ", two-handed"
    req = f"{it['req'][0].title()} {it['req'][1]}" if it["req"] else "—"
    other = (
        "; ".join(
            x
            for x in (("mix " + o["mix"]) if o.get("mix") else None, o.get("fight"), o.get("boss"), o.get("gather"), o.get("award"))
            if x
        )
        or "—"
    )
    return (
        f"| {it['name']} | {kind} | {it['rarity'].title()} | {req} | {fight(it)} | {it['xp'] or '—'} | "
        f"{o.get('workout', '—')} | {other} | {it['sell'] or '—'} |"
    )


print(
    "| Item | Type | Rarity | Needs | In a fight | Real life | Workouts (full-size) | Fights, bosses, gathering | Sells for |"
)
print("|---|---|---|---|---|---|---|---|---|")
for status in ("new", "existing"):
    for it in sorted(
        (i for i in items if i["status"] == status),
        key=lambda i: (
            ORDER.index(i["rarity"]),
            i["req"][1] if i["req"] else 0,
            i["name"],
        ),
    ):
        print(row(it))
