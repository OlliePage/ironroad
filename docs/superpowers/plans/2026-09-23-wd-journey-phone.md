# Move Points on the phone (`wd-journey-phone`)

**Goal.** The phone's map stands the avatar where the server says it is, and
walking is a tap on the road: tap a revealed node ahead, confirm, and the
server spends the Move Points; the avatar then walks through every node on the
way, and each arrival is handled in order. `IRONROAD_DEMO_LEG` stops being the
map's position source.

**Design lines implemented.**

- `docs/product/2026-09-02-world-map-and-journey-progression.md` §Movement:
  "Legs cost Move Points. The user spends when they open the app"; the camera
  follows the avatar; the route reveals progressively. §Interface: the map is
  the base layer; Apple Watch gets none of it.
- `docs/superpowers/plans/2026-09-05-linux-workstreams.md` workstream 7: the
  spend log is server-owned; `POST /journey/spend` accepts only the next
  ordinal "so a retried request is idempotent"; the phone was left
  Xcode-gated, with `IRONROAD_DEMO_LEG` "the map's only position source until
  then".
- Node behaviours: a spend returns its `arrivals` in leg order, one per node
  walked through.

## What exists (read, not assumed)

- `GET /journey` returns balance, position, spendable legs, node kind and
  recent gathers, but **not the last spend ordinal and not the leg cost**.
  The server accepts only `lastOrdinal + 1`, so without the ordinal a phone
  cannot spend at all after a reinstall, and cannot tell a lost answer that
  landed from one that did not.
- `POST /journey/spend` answers `409 wrong_ordinal` for a repeated or
  out-of-order ordinal and `409 insufficient_move_points`, both 409, so the
  client must read the error code.
- `SkillsAPIClient.watchJourney()` exists and nothing calls it. The phone map
  (`WorldMapView`) takes an `avatarLegIndex` that `PhoneRootScreen` seeds from
  `IRONROAD_DEMO_LEG` in DEBUG and otherwise 0; only a den on the avatar's leg
  is tappable. The map is reachable only in a DEBUG build launched with
  `--ironroad-demo-world`; a release build shows the closed world, and this
  node does not change that.
- No arrival presentation exists on the phone.

## Changes

Server (small, additive):

1. `JourneyStatePayload` gains `lastSpendOrdinal` and `movePointsPerLeg`,
   both optional on the wire (the `nodeKind` precedent);
   `SQLiteJourneyStore.state` fills them.

Orchestration (`Apps/Shared/Orchestration/JourneyWalk.swift`, SwiftPM-tested):

2. `JourneyWalkPlanner.decide(tapped:state:region:)`: a revealed node ahead
   is a walk plan (legs, cost, destination), or a refusal when too few legs
   are affordable; the current leg, a leg behind and an unrevealed leg are
   not walks.
3. `JourneyPendingSpend` and `JourneySpendOrdinal`: the ordinal to send is a
   pending spend's own, else one past the server's last; a read whose
   `lastSpendOrdinal` has reached the pending ordinal settles it as landed.
4. `JourneyArrivalSteps`: the spend's arrivals become ordered steps, each a
   leg to stand on and what to show there: nothing for a waypoint, the
   encounter card for a node with a species (den, boss), a notice for every
   other outcome. `JourneyWalkCopy` holds the words.

Apps:

5. `SkillsAPIClient.journey()` and `spendJourney(_:)`, the latter reading the
   409 code into a `JourneySpendReply`.
6. `PhoneJourneyStore` (`Apps/iOS/WorldMap/`): the server state, the displayed
   leg, the pending spend persisted in `UserDefaults`, the walk loop and the
   arrival queue. A DEBUG-only demo journey (`--ironroad-demo-journey-leg=<n>`)
   walks locally and records nothing, for UI tests without a server.
7. `WorldMapView` makes revealed nodes ahead tappable; `PhoneRootScreen`
   reads the avatar's leg from the store, shows the confirmation, refusal,
   arrival notices and failure, and resumes the walk when a den's encounter
   card or fight closes. `IRONROAD_DEMO_LEG` is removed; UI tests use the demo
   journey.

## Tests (each can fail for a real bug)

- `JourneyWalkTests` (IronroadAppOrchestrationTests): the plan's legs and cost
  from the server's leg cost; a tap on the current leg, behind or beyond the
  reveal is no walk; too few spendable legs, including a negative balance, is
  a refusal naming the shortfall; the ordinal is one past the server's last;
  a pending ordinal is reused whatever the destination; landed only when the
  server's last ordinal reaches it; an older server without the ordinal
  cannot spend; arrivals keep leg order and map den and boss to the
  encounter, waypoints to nothing and every outcome to a notice; the copy
  passes the display vocabulary scan.
- `SQLiteJourneyStoreTests` / `JourneyRouteTests`: `lastSpendOrdinal` and
  `movePointsPerLeg` on the read after spends.
- The 409 codes are read by `JourneySpendReply.read`, covered in
  `JourneyWalkTests`, so no simulator test was needed for the client.

## Assumptions

- **[ASSUMPTION] A1.** A walk asks for confirmation before spending ("Walk 3
  legs to The Moor for 3 Move Points?").
- **[ASSUMPTION] A2.** Arrivals with no presentation of their own are a simple
  notice; a den or boss passed through opens its encounter card, and the
  walk continues when the card or the fight closes.
- **[ASSUMPTION] A3.** Framing and markers are left to `wd-journey-view` and
  `wd-movement-markers`; the avatar steps leg by leg on the existing camera.
- **[ASSUMPTION] A4.** A negative balance means "cannot walk" (the server
  already reports `spendable = 0`); `wd-move-points-projection` owns what a
  negative balance means beyond that.
- **[ASSUMPTION] A5.** An unanswered spend's ordinal is kept on the device
  until an answer or a read settles it; any walk tapped meanwhile goes out
  under that same ordinal, so a lost answer can never spend twice.
- **[ASSUMPTION] A6.** `IRONROAD_DEMO_LEG` is removed. UI tests without a
  server launch with a DEBUG-only local demo journey that records nothing,
  the demo-fight precedent; fights in the fight acceptance test still go to
  the QA server.
- **[ASSUMPTION] A7.** `GET /journey` gains `lastSpendOrdinal` and
  `movePointsPerLeg`, optional on the wire; a phone reading an older server
  without the ordinal refuses to spend rather than guess.

## Steps

- [x] Claim; this plan; draft PR.
- [x] Server fields with tests (red, then green).
- [x] `JourneyWalk.swift` with `JourneyWalkTests` (red, then green).
- [x] Client, store, map and root screen; regenerate the project.
- [x] Targeted suites, full Swift suite, iOS and Watch compile gates.
- [x] Merge master (lamps, PR #139, touches the same two files); PR ready; report.
