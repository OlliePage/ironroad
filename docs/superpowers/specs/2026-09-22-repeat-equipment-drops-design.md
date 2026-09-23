# Repeat equipment drops and dropping items

**Date:** 2026-09-22. **Status:** approved by Ollie on 2026-09-23; implementation plan at `docs/superpowers/plans/2026-09-23-repeat-equipment-drops.md`.
**Roadmap:** `it-repeat-drops` (feeds `it-progression-contracts`).
**Companion work:** `sh-bag-item-menu` (bag menu and tap-to-unequip, phone only)
ships first and does not depend on this.

## Why

Ollie found the Ironbound Barbell in his bag on 22 September and asked for
three things in the bag and equipment screens. Two of his answers in that
session changed the server:

1. **The same item can drop any number of times** (Ollie, 2026-09-22). The
   once-per-lifetime rule arrived in commit `f80ce5f3` on 2 September, as a line in
   `WorkoutDropTable.roll` that skips the Barbell when it is already owned. No
   decision record or conversation approves it. The accepted equipment design
   of 10 September left "duplicates/unique items" open
   ([EP decisions table](../../product/2026-09-10-equipment-led-progression-and-loot.md#decisions-that-calibration-and-contracts-must-resolve)).
   This spec settles it: duplicates are allowed, which is how RuneScape works,
   and farming a monster for a drop you can sell is a real play style there.
2. **Drop is in the bag menu, with a warning** (Ollie, 2026-09-22). Dropping
   discards one copy. Because every find is its own copy, a later workout can
   drop the item again with no special rule.

He also set a pacing aim: **about one equipment drop per fortnight of normal
training, averaged**, with streaks of luck and dry spells both allowed and no
guaranteed drop. That aim is recorded as a tuning target stored as data, not
coded as a rule. The accepted design's EP12 says pacing is counted in workouts
logged, so calibration converts "a fortnight" into workouts using Ollie's
actual logged cadence and states that conversion alongside every figure.

## What changes, in one paragraph

Equipment stops being a special single roll and becomes rows in an equipment
drop table, rolled exactly like the existing session loot table: each row has
its own odds that grow with workout size, every row rolls independently, and
there is no pity. The Barbell is the first row; future weapons and armour are
more rows. On the server each find becomes its own owned copy with a stable
identifier. Equip and unequip name a copy. A new request discards a copy. The
phone shows each copy in its own bag slot and adds Drop to the item menu.

## Rules

| Rule | Detail |
|---|---|
| R1. Repeats | Owning, wearing or having discarded an item never changes its odds. The ownership filter in `WorkoutDropTable.roll` is removed. |
| R2. Table rows | `EquipmentDropTable.default` holds `EquipmentDropEntry(itemID, maximumChance, baseXPPerUnitChance)`, the shape `SessionDropEntry` already uses. Chance is `min(maximumChance, baseWorkoutXP / baseXPPerUnitChance)`. |
| R3. Independence | Each row draws its own unit roll, in table order. Several rows can win on one workout; the same row cannot win twice on one workout. No pity, smoothing, or catch-up (accepted design EP2). |
| R4. Loot basis | Unchanged for this spec: unmodified base workout XP, the figure the Barbell and session table read today. Moving to equipment-adjusted XP (EP4) belongs to `it-progression-contracts`, and this table is the shape it will tune. |
| R5. Pacing target (decided 2026-09-23) | Ollie chose a curve for the Barbell: linear from 0 to 15 % at 20,000 base XP, 17.5 % at 30,000, 20 % from 40,000. His real sessions (12,533 and 26,032 base XP) get 9.4 % and 16.5 %: about one drop a fortnight at four sessions a week. The lamp and potion table keeps its odds until the loot rebalance. Superseded text: | The Barbell row's numbers are chosen by simulation over Ollie's real workout history so the average is about one equipment drop per fortnight at his logged cadence. Until he approves the simulation, the current numbers (cap 25 %, reached at 1,250 base XP) stay, marked `[ASSUMPTION]`. |
| R6. Draw identity | A persisted win records the row's item id, its roll and its chance. Adding a row must never turn an old recorded roll into a different item, so wins are keyed by item id, never by table position. |
| R7. Effects | An XP boost applies once per worn item type. Owning three Barbells and wearing one gives the same boost as owning one. |
| R8. Pets | Out of scope and unchanged. Pets stay one per skill. Ollie may want to revisit that separately; RuneScape pets are effectively once-only too. |

## Ownership and storage

Today `equipment_drop` has the primary key `(user_id, item_id)`, which is the
database form of "one ever", and `source_workout_id` is `UNIQUE`, which would
also block two different items dropping on one workout.

A new migration rebuilds the table (SQLite cannot drop a primary key in place):

- Primary key `(user_id, source_workout_id, item_id)`; the `UNIQUE` on
  `source_workout_id` goes.
- New nullable `discarded_at DOUBLE`.
- The equipped-slot index stays: one equipped copy per `(user_id, slot)` where
  `equipped_at IS NOT NULL`. Add `CHECK (discarded_at IS NULL OR equipped_at IS NULL)`.
- Existing rows copy across unchanged with `discarded_at = NULL`.
- The foreign key to `workout_log` stays.

**Copy identifier.** A copy is named `"<item_id>@<source_workout_id>"`, for
example `ironbound_barbell@a1b2c3`. It is derived from facts, not an
autoincrement, so a restored backup or replay produces the same name.

**Reads.** `readEquipmentState` filters `discarded_at IS NULL` and keeps the
existing rule that hides items from still-pending workouts.

**World state.** A discard is world state, like an opened drop or a purchase:
replay and Hevy corrections never undo it (grill decision 4). If the source
workout is later deleted in Hevy, the existing policy of keeping committed
ownership applies to every copy, discarded or not.

## Server interface

| Request | Change |
|---|---|
| `GET /equipment` | Each item gains `copyID`. `OwnedEquipmentItemPayload.id` becomes the copy id; `item.id` stays the item type. |
| `PUT /equipment/slots/:slot` | Body accepts `copyID`. A body with only the old `itemID` equips the **oldest held copy** of that type, so an older phone build keeps working during the changeover. `itemID: null` still unequips the slot. |
| `POST /equipment/copies/:copyID/discard` (new) | App write key required. In one transaction: unequip if worn, then set `discarded_at`. Returns the new state (200). Discarding an already-discarded copy returns the current state (200, idempotent). Unknown copy, or a copy from a pending workout, returns 404. |

The Watch keeps read-only access; it shows every copy and has no Drop.

## Phone

- **Bag.** Each copy takes its own slot, as unstackable weapons do in
  RuneScape. The saved bag arrangement is keyed by copy id. The first time the
  new data arrives, the old key `ironbound_barbell` maps to the oldest
  Barbell's copy id, so the Barbell keeps its bag position. Copies beyond 28
  slots go to the existing "More items" list.
- **Item menu.** It gains *Drop Ironbound Barbell* between Equip and Examine.
  Drop opens a warning: title "Drop the Ironbound Barbell?", body "You can find
  another, but this one is gone.", buttons **Drop** (destructive) and **Keep**.
  Only Drop sends the request. While it runs, the slot shows its usual
  updating state. If it fails, the item stays and the existing error line
  explains why.
- **Equip/unequip** send the tapped copy's id.

## Out of scope

- The "you found something" announcement and its concept art: `nt-reward-reveal`
  and a follow-up design. This spec makes each find a distinct, named event that
  announcement can point at.
- Selling spares in the shop.
- Changing the loot basis or other equipment balance (`it-progression-contracts`).
- An editable item catalogue that doesn't need code changes (Ollie's
  2026-09-22 idea). Keeping drop odds as table rows is a step towards it; the
  catalogue itself is a separate design.

## Risks

- **The live migration.** `docs/lessons-learned.md` records a migration that
  passed every test and crash-looped in production. Before deploying, the
  migration runs against a snapshot of the live database, following the
  snapshot-backed procedure used for Fly v11 on 2026-09-19. The release
  receipt records the before and after row counts.
- **Concurrent work.** `in-projection` and `in-unopened-drop-replay` are active on
  other branches and touch replay. Equipment drops are owned items, not unopened
  bundles, so the replay helper should not need changes. The implementation
  plan checks this against those branches before building.
- **Bag growth.** At the target pace, spares pile up until selling exists. The
  overflow list copes, and Drop is the release valve.

## Tests

Each check below should fail before the change and pass after it:

1. Core: the table rolls the Barbell while one is already owned; two rows can
   both win on one workout; the chance formula matches `SessionDropTable` at
   the same inputs; wins keyed by item id survive a row being inserted ahead
   of them.
2. Persistence: the migration keeps every existing row and its equipped state;
   two Barbells from two workouts coexist; discarding one hides it, keeps its
   record, and unequips it if it was worn; a discard twice is idempotent;
   the discarded copy never reappears after replay.
3. Server: the old-style equip body equips the oldest copy; the discard route
   needs the write key, returns 404 for unknown and pending copies, and a
   read-key-only request is refused.
4. Phone: the arrangement mapping from `ironbound_barbell` to the oldest copy;
   Drop sends only after confirmation; the menu names each copy correctly.
5. Calibration: a simulation over Ollie's workout history reports average
   workouts per equipment drop, the conversion to days at his cadence, and the
   dry-spell tail (the longest gap in nine runs out of ten), for his approval
   before R5's numbers change.

## Decisions waiting on Ollie

1. Approve this spec.
2. After the simulation: approve the Barbell row's numbers.
