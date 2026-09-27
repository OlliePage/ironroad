# Collections, records, achievements and quests

**Date:** 2026-09-22. **Status:** Ollie's decision on the split, binding on the
shape; the three open questions were settled on 27 Sep 2026 (see the end). **Roadmap:**
`it-collection-log` (re-briefed), `sh-skill-records` (new),
`it-achievements` (new), `it-quests-ui` and `it-random-events-ui` (unchanged).

Old School RuneScape keeps four things apart that the app spec had started to
blur. Its collection log records items obtained; each boss page shows a kill
count and a personal best; combat achievements and diaries are permanent
challenges; clue scrolls and random events are the thing being asked of you
now. Ironroad has an equivalent for each, and each gets its own screen.

## The four questions

| The question it answers | OSRS | Ironroad equivalent | Where it stands (2026-09-22) |
|---|---|---|---|
| What have I obtained? | Collection log | Every item that can drop: about 45 in the catalogue today, including monster weapons and armour, the Ironbound Barbell, potions, lamps, cosmetic fragments, each visitor's cosmetic (scarf, boots, gauntlets, ring, sash, wreath) and, later, pets | Items exist; no log screen. `it-collection-log` |
| What have I done, and how well? | Kill count and personal best at the top of each boss page | Per lift: sessions, sets and reps ever logged, best estimated one-rep max, lifetime volume, first-logged date | The server already computes the per-lift read; no screen. `sh-skill-records` |
| Which permanent challenges have I beaten? | Combat achievements and achievement diaries | Diaries (seven domains, Easy to Elite), the five strength standards and, once fights are live, fight tasks such as beating a monster without fleeing | Diaries designed; standards on the server; no screen. `it-achievements` |
| What's being asked of me right now? | Clue scrolls and random events | The clue scroll in the bag and the visitor on the Quests board | Server side exists; phone side mostly missing. `it-quests-ui`, `it-random-events-ui` |

A drop is something you own. A record is a measurement of your own training
that moves whenever you do more. A challenge is a fixed target you tick off
once and keep. A quest is short-lived: one at a time, finished and gone.

## What changes

| Earlier contract | Now |
|---|---|
| `ironroad-app-spec.md`, *Collection log*: a curated table of about 200 movements is the item table, grouped by muscle group | The collection log holds items, grouped by source (Workouts, Monsters, Clues, Visitors, Pets), with a count per item as in OSRS. The movement table still exists; it feeds the per-skill records instead. |
| `it-collection-log`: muscle-group sections, tier pips, best e1RM, strength-standards strip | Re-briefed as the item log above. It waits on `it-repeat-drops`, since an item cannot yet drop twice and the count would always read 1. |
| `GET /collection-log` feeds the collection log screen | It feeds the per-skill records (`sh-skill-records`). The route keeps its name; renaming it is not worth a protocol change. |
| Strength standards as a strip in the collection log | Strength standards are achievements (`it-achievements`), beside the diaries. |

## Records live inside each skill

Tapping a skill on the Skills screen opens its lifts: every movement that
trains it, the ones logged with their records and the ones never tried as
dark rows. Today that screen says only "History unavailable", so this replaces
an empty state the player already sees.

### Lifetime counts, and the kill-count line

The count is the plainest record and the one no other training app shows: how
many times you have ever done a lift. OSRS prints a line after every boss kill
("Your Zulrah kill count is: 412"). Ironroad does the same after a workout, one
line per lift trained that session, and marks round numbers with a banner.

- **What is counted.** Sessions (workouts containing the lift), working sets
  and repetitions, all three shown on the lift's page. Warm-up sets count
  toward none of them. **Decided 27 Sep 2026**: the milestone banner fires on
  sessions at 100, 500 and every 1,000, and on repetitions at 1,000 and every
  10,000; sets are shown but never celebrated.
- **A count is a stat, not an achievement.** It keeps rising and never
  completes. An achievement may *read* a count ("Bench press 10,000
  repetitions") and that task lives in `it-achievements`, but the number itself
  belongs to the lift's page.
- **History before Ironroad.** The server holds only workouts scored since
  Ironroad started, plus one backfilled session at onboarding (grill decision
  7). Ten years of bench press would read as a few weeks. To count the whole
  history, the server reads every older workout from Hevy **for counting
  only**: those workouts never earn XP, never roll drops and never touch
  decay, so the no-backfill rule for scoring stands. **Assumption**: Hevy's
  API pages the account's full history. Ollie's Hevy export (taken
  2026-09-23) starts on 7 Mar 2022 with 270 workouts, so the counts can
  reach back about four and a half years, not the full ten years of lifting.

## Quests are kept

OSRS quests are authored stories that unlock new areas; nothing in Ironroad is
that yet. The Quests tab is a notice board for short-lived challenges, and
achievements are the opposite, a permanent checklist worked through over
months. The two do different jobs, so quests stay. The word "quest" promises a
story the tab does not tell, which is the second open question below.

## Decided by Ollie, 27 Sep 2026

The three questions left open on 22 Sep are settled.

1. **Milestone banners mark both units.** Sessions are celebrated at 100,
   500 and then every 1,000 (1,000, 2,000, 3,000 and so on); repetitions at
   1,000 and then every 10,000 (10,000, 20,000 and so on). Sets are shown on
   the lift's page but never celebrated. The assumption in *Lifetime counts*
   above is now the rule.
2. **Lifetime counts include the full Hevy history, with no setting.** The
   server reads the older workouts from Hevy for counting only: they never
   earn XP, never roll drops and never touch decay. Ollie's history starts on
   7 Mar 2022 with 270 workouts.
3. **The Quests tab is renamed Notice Board.** The word "quest" is kept free
   for a later storyline, such as a boss opening the next region.

The implementation plan is
`docs/superpowers/plans/2026-09-27-sh-skill-records.md`.
