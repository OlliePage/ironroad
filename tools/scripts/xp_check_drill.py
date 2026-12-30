#!/usr/bin/env python3
"""Rehearse a late daily XP comparison and repeated disagreement offline.

Run from the top folder with python3 tools/scripts/xp_check_drill.py.
Only synthetic rows in memory. The alarm is a local decision in this drill.
It neither contacts a server nor changes release or monitoring policy.
"""

from contextlib import closing
from itertools import groupby
import json
import math
import sqlite3

# SQLiteXPLogs.compare writes Skill.allCases in one transaction with one checked_at.
SKILLS = frozenset("chest back shoulders biceps triceps forearms quads hamstrings glutes calves core "
                   "endurance conditioning flexibility prayer".split())


def comparisons(db, user):
    """Latest first. A change skips fading, which only start and day compare."""
    rows = db.execute("""
        SELECT checked_at, occasion, skill, books_xp, phone_xp
        FROM xp_check WHERE user_id = ? ORDER BY checked_at DESC, id DESC
    """, (user,))
    for timestamp, group in groupby(rows, key=lambda row: row[0]):
        batch = list(group)
        occasion = batch[0][1]
        complete = (len(batch) == len(SKILLS) and {row[2] for row in batch} == SKILLS
                    and occasion in ("start", "day", "change")
                    and all(row[1] == occasion and math.isfinite(row[3]) and math.isfinite(row[4]) for row in batch))
        if not complete:
            yield timestamp, occasion, None
        else:
            # XPDifference.allowed accepts a difference of exactly one XP.
            yield timestamp, occasion, {skill for _, _, skill, books, phone in batch if abs(phone - books) > 1}


def status(db, *, now, maximum_age):
    """Read a stationary practice database. Return counts and ages only.

    Count each (account, skill) once if both most recent comparisons disagree.
    Do not let another account's check, or a recent change without the daily
    fading comparison, stand in for an absent full check.
    """
    counts = dict(accounts=0, missing_full=0, overdue=0, incomplete=0, different=0, persistent=0)
    good, full = [], []
    for (user,) in db.execute("SELECT user_id FROM account WHERE closed_at IS NULL"):
        counts["accounts"] += 1
        latest = None
        seen_good = False
        for index, (at, occasion, differences) in enumerate(comparisons(db, user)):
            if not math.isfinite(at) or at > now:
                raise ValueError("Check times must be finite and no later than the practice clock.")
            if index == 0:
                latest = differences
                counts["incomplete"] += int(latest is None)
                counts["different"] += len(latest or ())
            elif index == 1 and latest and differences:
                counts["persistent"] += len(latest & differences)
            if differences is not None and not differences:
                if not seen_good:
                    good.append(now - at)
                    seen_good = True
                if occasion in ("start", "day"):
                    full.append(now - at)
                    counts["overdue"] += int(now - at > maximum_age)
                    break
        else:
            counts["missing_full"] += 1
    counts["oldest_good_seconds"] = max(good, default=None)
    counts["oldest_good_full_seconds"] = max(full, default=None)
    counts["alarm"] = any(counts[field] for field in ("missing_full", "overdue", "incomplete", "persistent"))
    return counts


def samples():
    """Columns used by this drill and the existing release rehearsal query."""
    db = sqlite3.connect(":memory:")
    db.executescript("""
        CREATE TABLE account(user_id TEXT PRIMARY KEY, closed_at DOUBLE);
        CREATE TABLE xp_check(id INTEGER PRIMARY KEY, user_id TEXT, checked_at DOUBLE, occasion TEXT,
                              skill TEXT, books_xp DOUBLE, phone_xp DOUBLE, parted_at DOUBLE,
                              books_body_mass_kg DOUBLE, phone_body_mass_kg DOUBLE);
        INSERT INTO account VALUES ('first', NULL), ('second', NULL);
    """)
    return db


def compare(db, user, at, occasion, differences=None):
    db.executemany("""
        INSERT INTO xp_check(user_id, checked_at, occasion, skill, books_xp, phone_xp)
        VALUES (?, ?, ?, ?, 100, ?)
    """, ((user, at, occasion, skill, 100 + (differences or {}).get(skill, 0)) for skill in SKILLS))


def exercise():
    # An illustrative daily interval plus one hour of slack, never a live threshold.
    day = 86_400
    with closing(samples()) as db:
        def read(now):
            return status(db, now=now, maximum_age=day + 3_600)

        for user in ("first", "second"):
            compare(db, user, 0, "start")
        yield "both checked", read(0)
        compare(db, "second", day, "day")
        compare(db, "first", day + 3_600, "change")
        yield "daily check delayed", read(day + 3_601)
        compare(db, "first", day + 3_602, "day")
        yield "daily check recovered", read(day + 3_602)
        for seconds in (3_607, 3_612):
            compare(db, "second", day + seconds, "change", {"back": 2})
        yield "repeated mismatch", read(day + 3_612)
        compare(db, "second", day + 3_617, "change")
        yield "figures agree again", read(day + 3_617)


if __name__ == "__main__":
    observed = []
    for name, state in exercise():
        print(json.dumps({"step": name, **state}))
        observed.append(state["alarm"])
    if observed != [False, True, False, True, False]:
        raise SystemExit("The drill missed an alarm or failed to clear it.")
