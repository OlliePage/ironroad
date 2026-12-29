#!/usr/bin/env python3
"""Whole careers in outfits that wear out (`it-degradation`).

A separate calculation beside `ironroad-gear-calibrate --economy`: the server's
lifting rules written out again, for players who train by the same diary with the
same luck (the same seeded draws). `check` compares it, player by player, with
that report. `study` then adds the wear in `GearWear.swift`, which the report
does not have yet, and prints the tables in
`docs/analysis/2026-12-28-gear-wear-study.md`.

    python3 tools/calibration/gear_wear.py check
    python3 tools/calibration/gear_wear.py study
"""
import calendar
import math
import sqlite3
import sys
import time
from multiprocessing import Pool
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MASK, DAY = (1 << 64) - 1, 86_400
LIFTING = ["chest", "back", "shoulders", "biceps", "triceps", "forearms", "quads", "hamstrings", "glutes", "calves", "core"]

# GearWear.swift
STEPS = [(0, 1.0), (20, 0.9), (40, 0.75)]
MEND = [2, 4, 8, 16]
# OutfitRules.v2
TOTALS, OPENS = [1.5, 2.5, 4.5, 7], [1, 20, 50, 75]
ODDS = [(20_000, 0.15), (30_000, 0.175), (40_000, 0.20)]
PIECES = [
    ["leather_hood", "leather_jerkin", "leather_leggings", "leather_palm_guards", "wayfarer_boots"],
    ["ironbound_headguard", "strongmans_harness", "quilted_knee_wraps", "knurled_gauntlets", "wooden_heeled_boots"],
    ["plate_helm", "plate_cuirass", "plate_greaves", "plate_gauntlets", "plate_sabatons"],
    ["blackiron_helm", "blackiron_cuirass", "blackiron_greaves", "blackiron_gauntlets", "blackiron_sabatons"]]

BENCH, INCLINE, PRESS, DIP, RAISE, PUSHDOWN = "79D0BB3A", "07B38369", "7B8D84E8", "6FCD7755", "422B08F1", "93A552C6"
DEADLIFT, ROW, PULL_UP, PULLDOWN, FACE_PULL, CURL = "C6272009", "55E6546F", "1B2B1E7C", "6A6C31A5", "BE640BA0", "37FCC2BB"
SQUAT, RDL, LEG_PRESS, LEG_CURL, CALF, LEG_RAISE, GOBLET = (
    "D04AC939", "2B4B7310", "C7973E0E", "B8127AD1", "E05C2C38", "F8356514", "3D0C7C75")
FULL_BODY = [[(SQUAT, 4, 1.7), (BENCH, 4, 1.25), (ROW, 4, 1.1), (RAISE, 3, 0.25), (CURL, 3, 0.45)],
             [(DEADLIFT, 3, 2), (PRESS, 4, 0.75), (PULLDOWN, 4, 1), (LEG_PRESS, 4, 3), (PUSHDOWN, 3, 0.5)]]
STYLES = {  # GearPacingInputs.swift: (sessions, days between)
    "Hard hour-plus, most days": ([
        [(BENCH, 4, 1.25), (INCLINE, 4, 0.9), (PRESS, 4, 0.75), (DIP, 3, 1.5), (RAISE, 4, 0.25), (PUSHDOWN, 4, 0.5)],
        [(DEADLIFT, 3, 2), (ROW, 4, 1.1), (PULL_UP, 4, 1.35), (PULLDOWN, 4, 1), (FACE_PULL, 4, 0.4), (CURL, 4, 0.45)],
        [(SQUAT, 4, 1.7), (RDL, 4, 1.5), (LEG_PRESS, 4, 3), (LEG_CURL, 4, 0.6), (CALF, 4, 1.5), (LEG_RAISE, 3, 0.6)]], 7 / 6),
    "An hour, three times a week": (FULL_BODY, 7 / 3),
    "Half an hour, four times a week": ([
        [(BENCH, 3, 1.25), (ROW, 3, 1.1), (GOBLET, 3, 0.7)], [(PRESS, 3, 0.75), (PULLDOWN, 3, 1), (RDL, 3, 1.5)]], 7 / 4),
    "Bench press specialist": ([[(BENCH, 8, 1.5), (DIP, 4, 1.6), (PUSHDOWN, 4, 0.55)]], 7 / 4),
    "An hour, once every eight days": (FULL_BODY, 8)}
HARD = "Hard hour-plus, most days"


def content():
    db = sqlite3.connect(f"file:{ROOT / 'content/ironroad-content.sqlite'}?mode=ro", uri=True)
    shares = {}
    for lift, skill, role in db.execute("SELECT template_id, skill, role FROM exercise_attribution_skill"):
        shares.setdefault(lift, []).append((skill, 1.0 if role == "main" else 0.33))
    levels = dict(db.execute("SELECT id, requirement_level FROM item WHERE requirement_skill = 'any_lifting'"))
    return shares, levels


SHARES, LEVELS = content()


def curve():
    table, running = [0], 0
    for level in range(1, 99):
        running += math.floor(level + 300 * 2 ** (level / 7))
        table.append(math.floor(running / 4))
    return table


CURVE = curve()


def level_for(xp):
    low, high = 0, 98
    while low < high:
        middle = (low + high + 1) // 2
        if CURVE[middle] <= int(xp):
            low = middle
        else:
            high = middle - 1
    return low + 1


class Stream:
    """`SeededStream`: FNV-1a over the seed and a name, then SplitMix64."""

    def __init__(self, seed, name):
        self.state = 0xCBF29CE484222325
        for byte in seed.to_bytes(8, "big") + name.encode():
            self.state = ((self.state ^ byte) * 0x100000001B3) & MASK

    def next(self):
        self.state = (self.state + 0x9E3779B97F4A7C15) & MASK
        z = self.state
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & MASK
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & MASK
        return z ^ (z >> 31)

    def unit(self):
        return (self.next() >> 11) / 9_007_199_254_740_992


class Weekends:
    """`BonusWeekendSchedule`, drawn a year at a time."""

    def __init__(self, seed, start):
        self.seed, self.starts, self.year = seed, [], time.gmtime(start).tm_year

    def draw(self):
        first = calendar.timegm((self.year, 1, 1, 0, 0, 0))
        date = first + (5 - time.gmtime(first).tm_wday) % 7 * DAY
        open_dates = []
        while time.gmtime(date).tm_year == self.year:
            if not self.starts or date - self.starts[-1] >= 28 * DAY:
                open_dates.append(date)
            date += 7 * DAY
        count = len(open_dates) - 15
        stream = Stream(self.seed ^ (self.year * 0x9E3779B97F4A7C15 & MASK), "bonus-weekend-v1")
        places = list(range(count))
        for index in range(6):
            other = index + stream.next() % (count - index)
            places[index], places[other] = places[other], places[index]
        self.starts += [open_dates[place + index * 3] for index, place in enumerate(sorted(places[:6]))]
        self.year += 1

    def includes(self, date):
        while not self.starts or self.starts[-1] <= date:
            self.draw()
        return any(date - 2 * DAY < start <= date for start in reversed(self.starts))


def chance(xp):
    below = (0, 0)
    for point in ODDS:
        if xp <= point[0]:
            return below[1] + (xp - below[0]) / (point[0] - below[0]) * (point[1] - below[1])
        below = point
    return below[1]


def found_grade(best, roll):
    current = max(grade for grade in range(4) if OPENS[grade] <= best)
    if 0.80 <= roll < 0.95:
        return int((roll - 0.80) / (0.95 - 0.80) * current)
    return min(current + (roll >= 0.95), 3)


def share(workouts):
    return [left for start, left in STEPS if start <= workouts][-1]


def career(style, seed, mend=None, level=None, trained=0, goal="best", horizon=5_000, outfits_only=False, today=False):
    """One player from their first workout, or from `level` with nothing on.

    `mend` is the wear at which a worn piece is mended before the next workout:
    None is the game without wear, and math.inf is a player who never mends. A
    spare copy pays first, then Kinetics. A piece neither can pay for waits.
    `today` is the game before the release of December 2026: no outfits, and no bonuses.
    """
    outfits_only = outfits_only or today
    rate, climb = (1, 9) if today else (0.25, 4)
    sessions, rhythm = STYLES[style]
    skills = {skill for session in sessions for lift, _, _ in session for skill, _ in SHARES[lift]}
    start = 1_790_000_000 + seed % 7 * DAY
    luck, kitchen, cabinet = (Stream(seed, name) for name in ("gear-pacing", "creatine-shake", "bonus-xp-potion"))
    weekends = Weekends(seed, start)
    earned = {skill: float(CURVE[(level or 1) - 1]) for skill in LIFTING}

    def strength(best, workouts):
        return 80 * best * (1 - 0.4 * math.exp(-workouts / 150))

    bests = {}
    if level:
        bests = {lift: strength(best, max(0, trained - 1)) for session in sessions for lift, _, best in session}
    copies, wear = {}, {}
    salts = whey = potions = 0
    waiting, last_end, paid_until, last_paid = 1, None, None, None
    result = dict(paid=[], best={}, all=None, forged=[], spent=0, price=0, spares=0, bought=0, refused=0, finds=0, weakest=0)
    units = 0

    for index in range(horizon):
        date = start + index * rhythm * DAY
        levels = {skill: level_for(xp) for skill, xp in earned.items()}
        top = max(levels.values())
        worn = {}
        for grade, pieces in enumerate(PIECES):
            for slot, piece in enumerate(pieces):
                if copies.get(piece) and LEVELS[piece] <= top:
                    worn[slot] = (piece, grade)
        outfit = 1.0
        for piece, grade in worn.values():
            full = TOTALS[grade] ** 0.2
            if mend is None:
                outfit *= full
                continue
            if wear.get(piece, 0) >= mend:
                if copies[piece] > 1:
                    copies[piece] -= 1
                    result["spares"] += 1
                    wear[piece] = 0
                elif units // 4_000_000 - result["spent"] >= MEND[grade]:
                    result["spent"] += MEND[grade]
                    result["bought"] += 1
                    wear[piece] = 0
                else:
                    result["refused"] += 1
            left = share(wear.get(piece, 0))
            result["weakest"] = max(result["weakest"], wear.get(piece, 0))
            outfit *= full if left == 1 else 1 + (full - 1) * left
            wear[piece] = wear.get(piece, 0) + 1
        draws = luck.unit(), luck.unit(), luck.unit()

        bonus = 1.0
        if not outfits_only:
            away = None if last_end is None else date - max(last_end, paid_until or 0)
            comeback = away is not None and away >= 7 * DAY and (last_paid is None or date - last_paid >= 28 * DAY)
            if comeback:
                last_paid = paid_until = date
            drink = waiting if waiting > 1 and not (comeback and waiting == 2) else 1
            bonus = (1.5 if weekends.includes(date) else 1) * (2 if comeback else 1) * drink
            if drink > 1:
                waiting = 1
        last_end = date + 3_600

        plain = {}
        for lift, sets, best in sessions[index % len(sessions)]:
            single = strength(best, trained + index)
            before = bests.get(lift)
            ratio = 0.75 * single / before if before else 0.75
            xp = sets * 10 * 250 * min(1, ratio) ** 2.5 * math.sqrt(single / 80)
            bests[lift] = max(single, before or 0)
            for skill, part in SHARES[lift]:
                if skill in earned:
                    plain[skill] = plain.get(skill, 0) + xp * part
        average = sum(levels.values()) / len(LIFTING)
        paid = 0.0
        for skill, xp in plain.items():
            base = xp * outfit * rate
            own = 1 + climb * (levels[skill] / 99) ** 2
            if not outfits_only and average - levels[skill] > 10:
                up = 1 + climb * (average / 99) ** 2
                if up > own:
                    closing = min(base, (CURVE[math.ceil(average - 10) - 1] - earned[skill]) / (up * bonus))
                    own = own + closing / base * (up - own) if closing < base else up
            earned[skill] += base * own * bonus
            paid += base * own * bonus
        result["paid"].append(paid)
        before_units, units = units, units + math.floor(paid * 1_000)
        result["forged"].append(units // 4_000_000 - before_units // 4_000_000)

        work = sum(plain.values())
        after = {skill: level_for(earned[skill]) for skill in LIFTING}
        top = max(after.values())
        for mark in (20, 45, 70, 90, 99):
            if top >= mark:
                result["best"].setdefault(mark, index + 1)
        if not today and draws[0] < chance(work * outfit):
            piece = PIECES[found_grade(top, draws[1])][min(4, int(draws[2] * 5))]
            copies[piece] = copies.get(piece, 0) + 1
            result["finds"] += 1
        if not outfits_only:
            full_size = min(1, work / 1_250)
            salts += kitchen.unit() < full_size / 40
            whey += kitchen.unit() < full_size / 15
            potions += cabinet.unit() < min(0.10, work / 12_500)
            if waiting == 1:
                if potions:
                    potions, waiting = potions - 1, 2
                elif salts and whey:
                    salts, whey, waiting = salts - 1, whey - 1, 1.1
        slowest = min(after[skill] for skill in skills)
        if slowest == 99 and result["all"] is None:
            result["all"] = index + 1
        if (goal == "best" and top == 99 and (level or 1) < 99) or (goal == "all" and slowest == 99) or goal == index + 1:
            break
    return result


def run(arguments):
    return career(**arguments)


def careers(count, **options):
    with Pool() as pool:
        return pool.map(run, [dict(options, seed=seed) for seed in range(count)])


def at(values, part):
    """`GearPacing`'s percentile: the nearest value, never an average of two."""
    ordered = sorted(values)
    return ordered[max(0, math.ceil(part * len(ordered)) - 1)]


def spread(values, digits=0):
    low, middle, high = (at(values, part) for part in (0.1, 0.5, 0.9))
    return f"{middle:,.{digits}f} ({low:,.{digits}f}–{high:,.{digits}f})"


def existing(level):
    """Someone at `level` in every lifting skill when the release arrives, as strong as that took them."""
    return dict(style=HARD, level=level, trained=career(HARD, 0, today=True)["best"][level])


def forged(careers, workouts=100):
    return [sum(c["forged"][:workouts]) for c in careers]


def check():
    """Against `qa/calibration/economy/report.md`. Every line should agree."""
    wrong = 0

    def compare(name, got, want):
        nonlocal wrong
        wrong += got != want
        print(f"{'agrees' if got == want else 'DIFFERS'}  {name}: {got}" + ("" if got == want else f", the report has {want}"))

    compare("Outfits only, players 0 to 2", [career(HARD, seed, outfits_only=True)["best"][99] for seed in range(3)], [311, 317, 326])
    compare("The release, players 0 to 2", [career(HARD, seed)["best"][99] for seed in range(3)], [279, 281, 299])
    for style, want in zip(STYLES, ["293 (275–308)", "282 (274–301)", "478 (465–500)", "155 (142–168)", "232 (219–247)"]):
        compare(f"The release, {style}", spread([c["best"][99] for c in careers(50, style=style)]), want)
    compare("Every lifting skill at 99, hard style", spread([c["all"] for c in careers(10, style=HARD, goal="all")]), "1,689 (1,626–1,707)")
    compare("Kinetics, a beginner's first 100 workouts", spread(forged(careers(50, style=HARD, goal=100))), "2,118 (1,635–2,601)")
    compare("Kinetics, the next 100 from level 70", spread(forged(careers(50, goal=100, **existing(70)))), "4,028 (2,776–5,054)")
    compare("Kinetics, the next 100 from level 99", spread(forged(careers(50, goal=100, **existing(99)))), "8,194 (6,101–10,117)")
    compare("From level 70 to the first 99", spread([c["best"][99] for c in careers(50, **existing(70))]), "248 (227–269)")
    sys.exit(1 if wrong else 0)


HABITS = [("No wear", None), ("Mended when Worn", 20), ("Mended when Battered", 40), ("Never mended", math.inf)]


def table(head, rows):
    print("\n| " + " | ".join(head) + " |\n| --- |" + " ---: |" * (len(head) - 1))
    for row in rows:
        print("| " + " | ".join(row) + " |")
    print()


def study():
    names = [name for name, _ in HABITS]
    print("First level 99, in workouts")
    first = {style: [careers(50, style=style, mend=mend) for _, mend in HABITS] for style in STYLES}
    table(["Play style"] + names, [[style] + [spread([c["best"][99] for c in runs]) for runs in habits] for style, habits in first.items()])
    print("Every lifting skill they train at 99, ten players each")
    table(["Play style"] + names, [[style] + [spread([c["all"] for c in careers(10, style=style, mend=mend, goal="all")])
                                              for _, mend in HABITS] for style in STYLES])
    print("Hard style, from a level they already have to the first 99")
    table(["Starting at"] + names, [[f"Level {level}"] + [spread([c["best"][99] for c in careers(50, mend=mend, **existing(level))])
                                                          for _, mend in HABITS] for level in (20, 45, 70, 90)])
    print("Lifting XP in the workouts shown, against the same player without wear")
    rows = []
    for title, options, workouts in [("A beginner's first 300", dict(style=HARD), 300), ("The next 300 from level 70", existing(70), 300),
                                     ("The next 300 from level 99", existing(99), 300)]:
        plain, *worn = [careers(50, mend=mend, goal=workouts, **options) for _, mend in HABITS]
        rows.append([title] + [spread([100 * sum(a["paid"]) / sum(b["paid"]) for a, b in zip(runs, plain)], 1) + "%" for runs in worn])
    table([""] + names[1:], rows)

    print("What mending as soon as a piece is Worn costs")
    rows = []
    for title, runs in [(style, first[style][1]) for style in STYLES] + [
            ("Hard style, the next 100 from level 70", careers(50, mend=20, goal=100, **existing(70))),
            ("Hard style, the next 1,000 from level 99", careers(50, mend=20, goal=1_000, **existing(99)))]:
        rows.append([title, spread([c["spares"] + c["bought"] for c in runs]), spread([c["spares"] for c in runs]),
                     spread([c["spent"] for c in runs]), spread([100 * c["spent"] / sum(c["forged"]) for c in runs], 2) + "%",
                     str(sum(c["refused"] for c in runs)), str(max(c["weakest"] for c in runs))])
    table(["", "Pieces mended", "Of those, with a spare", "Kinetics spent", "Share of those forged", "Times nothing could pay", "Most worn"], rows)

    print("What one full piece multiplies by, Good, Worn and Battered")
    table(["", "Good", "Worn", "Battered"], [[name] + [f"{1 + (total ** 0.2 - 1) * left:.3f}" for _, left in STEPS]
                                             for name, total in zip(("Leather", "Ironbound", "Plate", "Blackiron"), TOTALS)])


if __name__ == "__main__":
    {"check": check, "study": study}[sys.argv[1]]()
