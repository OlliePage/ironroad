# Open encounters (`fi-open-encounter`)

**Goal.** A fight becomes a server-side encounter that stays open until a win,
a death or a Flee. While one is open no other fight can start, and coming back
to it resumes the identical seed and board. This closes the hole decision 10
names: force-quitting a losing fight used to make death optional.

**Design lines implemented.**

- `docs/product/2026-09-06-grill-session-decisions.md` §10: "Issuing a fight
  seed opens an encounter. No other fight may begin while one is open, and
  re-entering resumes the identical seed and board. An open encounter closes
  by a win, a death or a Flee." §10a is `fi-flee`'s; Flee already ends a fight
  as `.fled` and this node treats that as a closure.
- `docs/product/2026-09-03-fights-monsters-and-loot.md`, *Risk before the
  fight* and *Deliberate amendments*: the encounter card shows the risk before
  committing, and "the prospective commitment survives as pressing Fight".
- Node summary: a second `POST /fights` answers `409 encounter_open`;
  `GET /fights/open` returns the same seed and board.

## What exists (read, not assumed)

- `POST /fights` inserts a new `fight` row every time
  (`SQLiteFightStore.open`, no guard). "Open" today is `submitted_at IS NULL`,
  read only by `hasOpenFight` for the Watch's hit points.
- The phone calls `POST /fights` when the den is tapped, **before** the card
  shows, because the card reads the ticket (`ticket.input.character`,
  `ticket.input.weapon`). WALK ON (`cancelEncounter`) leaves that row open.
  The survey's premise that "the card's stats are computed on the phone" is
  false.
- The installed phone reaches a den only in a DEBUG build launched with
  `--ironroad-demo-world` (`PhoneRootScreen.previewsWorld`); a release build
  or a home-screen launch never calls `POST /fights`.
- `CombatRules.supported(schemaVersion:)` knows only v2; a v1 row answers
  `410 fight_rules_retired` on submit.

## Changes

Server (`Sources/`):

1. `v45-open-encounters` (Database.swift): `fight.abandoned_at` and
   `fight.abandoned_reason` (plain `ADD COLUMN`, no CHECK, per
   `MigrationPortabilityTests`); every row still unsubmitted is closed as
   `pre_encounter_rule`; a unique partial index
   `(user_id) WHERE submitted_at IS NULL AND abandoned_at IS NULL` makes "one
   open encounter per user" a database fact.
2. `FightStore` (FightStores.swift): `open` returns `FightOpening`
   (`.opened`, `.encounterOpen(ticket)`, `.unknownSpecies`); new
   `openEncounter(for:)` and `preview(speciesID:levelsBySkill:for:)`;
   `FightRejection.abandoned`.
3. `SQLiteFightStore`: the open check inside the write transaction; retired-
   rules open rows closed as `rules_retired` by the next open and never
   reported as open; one shared input snapshot for open and preview.
4. Routes (WebhookRouter.swift, fight hunk only): `POST /fights` maps
   `.encounterOpen` to `409 encounter_open` for a client that sends
   `X-Ironroad-Encounters: 1`, and to `200` with the open ticket for one that
   does not; `GET /fights/open` (write key) returns the open ticket or
   `404 no_open_encounter`; `GET /fights/preview/:speciesID` (read key)
   returns the card's numbers with no seed; submit maps `.abandoned` to
   `410 fight_abandoned`.
5. `FightPreviewPayload` (IronroadCore/FightPayloads.swift).

Apps:

6. `SkillsAPIClient`: `openFight` sends the header and returns
   `FightOpenResult` (`.opened` / `.encounterOpen`); `openEncounter()`
   (404 is nil); `fightPreview(speciesID:)`. `SkillsAPIError` is unchanged,
   so the award stores' exhaustive switches are untouched.
7. `PhoneFightCoordinator`: den tap reads `GET /fights/open` first; if one is
   open the card shows it as a resume (RESUME and LATER), otherwise the card
   shows the preview and WALK ON writes nothing; FIGHT issues the seed, and a
   409 there switches to the open encounter's card. The client is injectable
   for tests.
8. `FightEncounterCard` takes the encounter (preview or resume) instead of a
   ticket.

Docs: README and HANDOVER fight paragraphs name the new routes and the rule.

## Tests (each can fail for a real bug)

- `SQLiteFightStoreTests`: `secondOpenIsRefusedWhileOneIsOpen` (no second
  row inserted, other user unaffected), `resumeReturnsSameSeedAndBoard`
  (identical ticket after the bag changes), `closesOnlyByWinDeathOrFlee`
  (a rejected submission keeps it open; win, knock-out and flee each free
  the next open), `retiredRulesDoNotBlock`, `previewOpensNothing`,
  `abandonedFightCannotBeSubmitted`. `fled()` resolves each failed attempt
  before the next seed.
- `OpenEncounterMigrationTests`: pre-rule open rows (several per user, plus a
  submitted row and another user's row) are closed without a record, a pile
  or a death; the unique index refuses a second open row per user.
- `FightRouteTests`: `secondOpenIs409` and `resumeReturnsSameSeed` end to end
  over the real store; `legacyClientGetsTheOpenTicket`; preview and open
  auth and 404s; `unavailable` covers the new routes.
- `MigrationLedgerTests`: the new identifier.
- iOS (`IronroadTests` on the assigned simulator):
  `FightEncounterClientTests` (header, 409 mapping, 404 as nil, keys and
  paths) and `PhoneFightCoordinatorTests` (walk on writes nothing; fight
  issues the seed; an open encounter resumes the same ticket without a POST;
  409 at FIGHT shows the open encounter).

## Assumptions

- **[ASSUMPTION] A1.** The seed is issued when the player presses FIGHT, not
  when the card appears. The card reads a seedless preview from the server,
  so its numbers still come from the one snapshot code. WALK ON writes
  nothing. Grounded in "the prospective commitment survives as pressing
  Fight"; reversible by pointing the card back at `POST /fights`.
- **[ASSUMPTION] A2.** Resuming restarts at turn 1 with the same seed and
  board; the phone keeps no play log across launches. A player who quits a
  losing fight can replay it from turn 1 knowing the enemy's moves. Closing
  that fully needs plays checkpointed on the server; not built here.
- **[ASSUMPTION] A3.** Leftover open rows are closed as abandoned, never as
  deaths: every unsubmitted row at migration time (`pre_encounter_rule`), and
  any open row under retired rules at the next `POST /fights`
  (`rules_retired`; reads never report it as open). An abandoned fight counts
  nowhere in the compendium, writes no pile, and a late submission answers
  `410 fight_abandoned`.
- **[ASSUMPTION] A4.** A client that does not send `X-Ironroad-Encounters: 1`
  (every build before this one) gets the open encounter's ticket back from
  `POST /fights` instead of a 409: the same resume, never a new seed, so the
  installed phone is never stranded behind an encounter it cannot see. It
  can be removed once no such build is installed.
- **[ASSUMPTION] A5.** `GET /fights/open` needs the app write key because it
  hands out a seed only a submitter can use; the preview needs only the read
  key. Nothing open is `404 no_open_encounter`.
- **[ASSUMPTION] A6.** The resume card offers RESUME and LATER; LATER leaves
  the encounter open, so nothing else can start until it ends.

Review round one (2026-09-23) added two protections:

- An open row whose input no longer decodes, or names a species the registry
  no longer knows, is never reported as open and closes as abandoned
  (`unreadable`) at the next open, so a renamed species cannot lock fights
  out.
- **[ASSUMPTION] A7.** The shop refuses to sell food or potions the open
  encounter's bag snapshot counts on (`409 shop_refuses`, reason
  `held_for_open_fight`); surplus still sells. Chosen over a fight-specific
  submit error because it removes the trap at its only source (selling is
  the one way a consumable leaves the bag outside a fight), keeps the resumed
  board exactly as issued, and needs no phone change: the phone has no shop.

**Deploy order.** Deploy the server before installing a phone build from
this change: the new phone reads the preview on every den tap, and an older
server answers 404 there.

There is no tunable number in this node; the rule is decision 10's.

## Steps

- [ ] Claim the node; this plan; draft PR.
- [ ] Migration v45 with its test and the ledger entry (red, then green).
- [ ] Store: `FightOpening`, open check, `openEncounter`, `preview`,
      abandoned handling, retired-rules closure; store tests red then green;
      update `fled()` and the route test stores.
- [ ] Routes: 409/legacy 200, `GET /fights/open`, `GET /fights/preview`,
      `410 fight_abandoned`; route tests red then green.
- [ ] Full Swift suite.
- [ ] Client and coordinator changes, card, root screen; regenerate the
      project; iOS and Watch compile gates; iOS unit tests on the assigned
      simulator.
- [ ] README and HANDOVER lines; PR ready; report.
