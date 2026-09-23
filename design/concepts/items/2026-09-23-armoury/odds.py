"""Proposed odds per rarity band and source, and the pacing they imply. Writes odds.json.

Workout odds are per item at a full-size workout, which is where today's session table and the
Barbell hit their caps (1,250 base XP); a smaller workout scales every chance down in
proportion, exactly as the live tables do. Every row rolls independently, no pity (EP2, R3).
"""

import json
from pathlib import Path

HERE = Path(__file__).parent
items = json.loads((HERE / "items.json").read_text())

WORKOUT_WEAR = {
    "common": 150,
    "uncommon": 400,
    "rare": 1000,
    "epic": 4000,
    "legendary": 15000,
}
WORKOUT_CONSUMABLE = {"common": 15, "uncommon": 40, "rare": 150}
FIGHT_WEAR = {"common": 60, "uncommon": 200, "rare": 800, "epic": 3000}
FIGHT_CONSUMABLE = {"junk": 4, "common": 8, "uncommon": 25, "rare": 80}
GATHER = {"junk": 6, "common": 3, "uncommon": 10}
WEARABLE = {"weapon", "armour", "trinket", "cosmetic"}
CONSUMABLE = {"food", "potion", "ledger", "junk"}
# Boost gear for a non-lifting skill rolls only on workouts that earned XP in that skill.
GATED = {"abbey": "Prayer", "fellrunner": "Endurance", "willow": "Flexibility"}

names = {i["id"]: i["name"] for i in items}
for it in items:
    o = {}
    if it["recipe"]:
        a, b = it["recipe"]
        o["mix"] = f"{names[a]} with {names[b]}"
    if it["live"]:
        o["workout"] = it["live"]
    elif "workout" in it["sources"]:
        n = (WORKOUT_WEAR if it["kind"] in WEARABLE else WORKOUT_CONSUMABLE).get(
            it["rarity"]
        )
        if n:
            o["workout"] = f"1 in {n:,}"
            # Gear boosting a Health-recorded skill rolls only on days that earned that skill's XP.
            gate = ("Swim" if "from swims" in it["xp"] else None) or GATED.get(it["set"]) or next(
                (sk for sk in ("Prayer", "Endurance", "Flexibility") if it["xp"].startswith(f"+") and sk in it["xp"]),
                None,
            )
            if gate:
                o["workout"] += f" ({gate} workouts only)"
            o["workoutN"] = n
    if "fight" in it["sources"]:
        n = (FIGHT_WEAR if it["kind"] in WEARABLE else FIGHT_CONSUMABLE).get(
            it["rarity"]
        )
        if n:
            o["fight"] = f"1 in {n:,} kills"
    if it["boss"]:
        o["boss"] = f"1 in {it['boss'][1]} from {it['boss'][0]}"
    if "gather" in it["sources"] and it["rarity"] in GATHER:
        o["gather"] = f"1 in {GATHER[it['rarity']]} gathers"
    if "award" in it["sources"]:
        o["award"] = (
            "earned at level 99"
            if it["kind"] == "award"
            else "a random-event visitor's reward"
        )
    if "shop" in it["sources"]:
        o["shop"] = f"{it['sell'] * 4:,} coins" if it["sell"] else "in stock"
    it["odds"] = o

# Pacing: expected new equipment per full-size workout from the ungated rows, the figure
# Ollie's aim ("about one equipment drop per fortnight") is judged by.
by_band = {}
for it in items:
    n = it["odds"].get("workoutN")
    if n and it["kind"] in WEARABLE and "only" not in it["odds"]["workout"]:
        by_band.setdefault(it["rarity"], []).append(n)
pacing = []
total = 0.0
for band in ("common", "uncommon", "rare", "epic", "legendary"):
    ns = by_band.get(band, [])
    p = sum(1 / n for n in ns)
    total += p
    pacing.append(
        {
            "band": band,
            "items": len(ns),
            "perWorkout": p,
            "oneIn": round(1 / p) if p else None,
        }
    )
summary = {
    "bands": pacing,
    "total": total,
    "oneIn": 1 / total,
    "note": "Ungated rows at a full-size workout; the Barbell's live 25% cap is excluded, "
    "because it predates the ladder and is under review in it-repeat-drops.",
}
(HERE / "odds.json").write_text(
    json.dumps({"items": items, "pacing": summary}, indent=1, ensure_ascii=False)
)
for p in pacing:
    print(f"{p['band']:>9}: {p['items']:>2} items, one in {p['oneIn']} full workouts")
print(f"any equipment: one in {1 / total:.1f} full workouts")
