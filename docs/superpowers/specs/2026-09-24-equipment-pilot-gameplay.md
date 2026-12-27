# Six-item equipment discovery

Ollie authorised completing native assets, six equipment definitions, saved
workout drops and the phone/Watch discovery flow without further approval
pauses. Asset preparation is merged in PR 171. This implementation finishes
the requested loop; it does not replace the larger Armoury or progression
calibration programme.

## Catalogue and balance

Reuse `ItemID`, `WornSlot`, `ItemDefinition`, the generic bag and combat stats.
Keep the axe's two attacks (9/11), hood defence 3 and cuirass defence 24 and
their existing requirements. Add Wayfarer's Boots (feet, defence 2, sell 8),
Wayfarer's Shield (shield, defence 5, sell 16) and Road Amulet (neck, defence 2,
sell 12), with no new requirements. `road_amulet` resolves to the qualified
compact image; its artwork variant is never another gameplay item.

Rarity is metadata independent of requirements: axe/hood/boots common,
shield uncommon, cuirass/amulet rare. The new items add no workout XP effects.
All stats come from `ItemCatalog`; pilot metadata must not duplicate them.

[ASSUMPTION] The delegated initial balance allocates a 5% chance of at least
one pilot item at 20,000 unmodified base XP, 7% at 40,000, linearly interpolated
and capped thereafter. Independent row weights are 1/1/.35/1/.7/.35 in the
fixed six-item order. Per-row chance is `1 - (1 - budget)^(weight / sum)`.
There is no pity or ownership suppression. The Barbell retains its existing
15%/20% rates, giving combined equipment rates of 19.25%/25.6% at those points.
Record version 1, all six rolls including losses, base XP and priced chances.
Tuning is a subsequent rules version, never reinterpretation of old finds.

## Persistence

Draw inside the first successful award transaction after its duplicate guard,
using a separate random source. Never disturb the existing Barbell/pet/session
loot/clue stream or historical nine-value session replay. Hevy and Health use
the same pure table and unmodified base XP. Pending Hevy finds are invisible.
At terminalisation, grant each winner once to `bag_item` and create its durable
find with frozen name, artwork, stats, rarity and acquisition date. This must
share the transaction with the terminal workout result. No backfill or new
draw occurs during reads, sync, correction, rescore, reopen or animation.

Every find has a stored `evt_` identifier and unique user/workout/item key.
Current quantity and worn state are read separately from its frozen history;
selling or losing a copy does not erase the find or recreate ownership.

## Actions and authority

GET `/equipment-discoveries` and GET `/equipment-discoveries/:id` use read
authority. POST `/equipment-discoveries/:id/action` accepts the typed request
in `EquipmentDiscovery.swift`, using existing app-write authority. Each
operation UUID is canonicalized and durably bound to its find, choice, expected
slot and opaque snapshot of all worn gear, including the legacy weapon. Exact
retries return current state without another mutation; changed-body reuse is
a conflict. Equip validates current ownership, slot and requirements, compares
the observed equipment snapshot, and marks the find seen in the same transaction. Keep marks
it seen without changing equipment or granting another item.

One weapon is active: equipping generic gear clears the legacy Barbell weapon,
and equipping the Barbell clears generic weapon/shield conflicts. A shield
replaces a two-handed weapon deliberately and visibly. Unrelated slots remain.
The Watch relays explicit actions through its paired phone's existing trusted
channel; it never receives the broad app-write credential. An unavailable
phone produces a retryable message, never optimistic success.
**[26 December 2026: the Watch asks the server itself, with a narrow
[key of its own](2026-12-26-watch-key-design.md). It still never receives the broad
one, and never shows success early.]**

## Presentation and notification

Phone: restrained item-found reveal, readable art, rarity, item name and actual
benefits, with Equip and Keep in bag. Watch: compact art and text with the same
choices and authoritative result. Reduce Motion reveals statically. Dismissal,
backgrounding or cancellation cannot change a drop or duplicate a grant.
Finds are reachable from the workout result, Bag and a distinct item-found
notification. Notification delivery reuses the durable lease/retry outbox and
is not suppressed by level-up notifications. Tapping opens the exact saved
find, including its history when no longer owned. No animation is promised
inside the system's collapsed notification banner; it opens the in-app reveal.

## Required evidence

Pure catalogue and probability tests; malformed randomness rejection;
transaction rollback, zero-XP/loss, duplicate ingest, deferred Hevy and immediate
Health visibility; replay/correction invariance; repeat-item quantity; account
isolation; lost-response action replay, changed-body conflict and stale-slot
rejection; current ownership after sale; both weapon authorities; notification
outbox uniqueness and routing; native phone/Watch interaction, Reduce Motion,
small icons, accessibility copy and build execution. Deployment and physical
device evidence must be reported separately from Simulator qualification.
