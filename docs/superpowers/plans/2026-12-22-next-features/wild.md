# Lane `wild`: something steps onto the road

Node: `fi-wild-encounters`. **Built on 28 December 2026** with the way back to a dropped pile, which changed two things here: that needed a migration (`v109-fight-leg`, the leg a fight was on, because the walk log cannot tell two fights on one walk apart), and `Apps/iOS` was edited.

No migration expected (say so if you find one is needed). The world is hidden from players outside DEBUG builds.

Rules on record: `docs/product/2026-09-03-fights-monsters-and-loot.md`, "Wild encounters": on each leg spent the world rolls once per encounter window at a rate set by the leg's biome; engage or pass; passing is free and the encounter is gone; the roll is keyed to the spend log
entry (region seed, leg id, spend ordinal) so replay reproduces it. `docs/world/world-contract.md` about 833: the rate is the `encounter ‰` of the leg's biome, recorded per generator version so a region keeps the rates it was generated under. The node summary in
`docs/roadmap/tech-tree.json` says a per-leg roll that interrupts the walk with a lesser species of the biome. Open calibration in the fights document: the window in Move Points, and whether to interrupt or wait. Take the node summary's reading: one roll per leg walked, and it interrupts the walk.

Already there: `Sources/IronroadCore/WildEncounter.swift` (finished and tested, nothing calls it); rates in `WorldRegistry.biomeRates`; the phone's store and fight coordinator already handle `.encounter` steps.

1. The Lowlands' biome and tier, in `Journey.Constants` beside the other mirrors, with the same kind of pinning test. It is `lowland_moor` at tier 1: settled as D13 in `docs/product/2026-12-22-decisions-made-for-ollie.md`.
   Also decide where the region's seed and leg ids come from for a hand-authored region, using what the world contract says about hand regions, and freeze them with a test: changing them later would rewrite past encounters.
2. In `Sources/IronroadPersistence/SQLiteJourneyStore.swift`, roll once per leg walked inside the spend and put the species on that leg's arrival as a new optional field, absent when nothing appears. Which legs roll: decide and test node legs, dens, the boss leg and the campfire (a den or boss
   already has its own fight). Read what happens after a knock-out: the traveller walks the same legs again under new ordinals, so new rolls are right.
3. A lost answer: `GET /journey` must be able to report the encounters of the last spend, the way `recentGathers` does, derived purely from the spend log and the constants, with no new table. A repeated spend must not roll again.
4. `Apps/Shared/Orchestration/JourneyWalk.swift`: `JourneyArrivalSteps` emits the encounter before the node's own step for that leg, for both a normal answer and the lost-answer path. Older servers send no field and nothing changes; older phones ignore the field.
5. Passing costs nothing and leaves nothing behind. Fighting goes through `POST /fights` as it does for a den. That route accepts any species today, so the server cannot tell a real encounter from an invented one: report that, do not change it.

Tests: replay and reopen give the same encounter; two users with the same seed and ordinals; rate 0 and rate 1000; only eligible species for the biome and tier, never a boss; multi-leg walks; an encounter on the same leg as a treasure or gather keeps both; old payloads decode. Give the measured
encounter rate over a large number of simulated spends beside the recorded 100 ‰.
Do not edit `Apps/iOS`; say what, if anything, the phone still needs.

New since this brief was first written, already on your base commit. Read both before designing:
- A knock-out sends the traveller back to the last campfire (`Journey.standing`, `docs/product/2026-12-22-decisions-made-for-ollie.md` D15). A spend is stamped just after the latest knock-out, and may carry `fromLeg`.
- A beaten boss stays dead (`Journey.Constants.regionBosses`, `WorldMapNode.speciesToFight(bossDefeated:)`, `JourneyArrivalSteps.steps(for:region:bossDefeated:)`). `GET /journey` and a spend's answer carry an optional `bossDefeated`.
Installed phones decode the journey with the shared payload types: check that a new optional field on an arrival is ignored by the decoder of the build already on the owner's phone (read `JourneyPayloads.swift` at `git show 78e6ff0:Sources/IronroadCore/JourneyPayloads.swift`), and prove it with a test.
