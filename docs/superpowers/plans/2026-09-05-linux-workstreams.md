# Seven Linux Workstreams — Implementation Plan

> **For agentic workers:** each workstream below is one punch card, worked by one agent in its own git worktree, proved by `./scripts/test.sh` on Linux, and merged by the coordinating session. Steps use checkbox (`- [ ]`) syntax; tick them in the commit that completes them. The plan's ledger is the commit history, as in every plan in this folder.

**Date:** 2026-09-05

**Goal:** Close the work the repository can prove without Xcode: repair the deploy gates and documents that have rotted, give the fight mechanic the QA affordance its own standing rule demands, thread the account id through the five stores that still rely on a column default, pin the untested seams the code sweep found, and build the two unblocked mechanics that the production schematic's gates are waiting on, Atrophy and Move Points with the spend log.

**Definition of done:** every workstream's acceptance criteria green under `./scripts/test.sh` on the Swift 6.2.4 Linux toolchain, merged into one integration branch off `claude/fight-screen-impl-qsblmf`, with the suite count recorded in each workstream's commit message and the final count in the integration commit.

**Repository baseline:** branch `claude/fight-screen-impl-qsblmf` at `254549a` (master `815161c` merged in; the fight screen, PR #11). `./scripts/test.sh` passes **1190 tests across 148 suites**. The Linux toolchain lives at `/opt/swiftroot/usr/bin` (Swift 6.2.4, the Dockerfile's version) and is not on `PATH`; XcodeGen is not needed by any workstream here because none adds a file under `Apps/`.

**Spec and authority:** `ironroad-app-spec.md` (binding; *Atrophy* section), `docs/product/2026-09-02-world-map-and-journey-progression.md` (*Move Points*, *Movement*, *Architecture*; proposed, adopted here for the two mechanics named), `docs/product/2026-09-03-fights-monsters-and-loot.md` (*The dev affordance*), `docs/operations/qa-rig.md` (*The standing rule*), `HANDOVER.md` (*Multi-user seams*, *Settled*, *Still open*), `docs/lessons-learned.md`.

## Global Constraints

- **UK English in all user-facing copy and documentation.** Identifiers keep theirs.
- **Every constant is a named, configurable field.** Grace periods, half-lives, floors, the Move Point divisor, leg cost, batch limits, scan intervals: each is a field of a `Constants` or `Policy` struct with a `.default`, never a literal at a call site.
- **XP is appended, never recomputed** (`HANDOVER.md`, *Settled*). No workstream updates or deletes an `xp_event`, `xp_award`, `workout_set_xp` or `rolling_best` row. Atrophy is its own append-only log projected beside the earned history; deleting that log leaves every level where the earned history puts it.
- **No state pokes** (`docs/operations/qa-rig.md`, *Deliberately absent*). No `/dev` route grants, sets or forces anything. The QA affordance for a mechanic is the clock (`ironroad-qa clock advance`) or replay, never a write.
- **Fighting never writes XP, and a fight reads no session, day or Energy.** Untouched by every workstream.
- **Migrations are additive and numbered after the highest on the branch.** The branch's highest is `v11-fights`. Workstream 6 takes **`v12-skill-decay`** and workstream 7 takes **`v13-journey-spend-log`**, in that order, regardless of which merges first; the coordinator resolves the registration order in `Database.swift` on merge. Never edit an existing migration. `MigrationPortabilityTests` must stay green: no `ADD COLUMN ... CHECK`.
- **Every new table carries `user_id`** and every store predicate names it (`HANDOVER.md`, *Multi-user seams*). `SingleOwnerUserResolver` stays the only place that decides the account.
- **Filtered runs use the type name and you read the count.** `./scripts/test.sh --filter SkillDecayTests`, never the `@Suite` string. A run reporting zero tests proved nothing. Prove every new guard by breaking it once and say so in the commit.
- **`swift test` on this toolchain rejects a throwing call nested inside `#expect` or `#require`** (commit `b29ec8b`). Hoist the call into a `let` and expect the value.
- **Tests never sleep or read the wall clock.** Inject `now` and `sleep` as the Energy timeout service does (`Tests/IronroadServerTests/RecoveryEnergyXPTimeoutServiceTests.swift`).
- **Do not deploy, do not touch CI, `Dockerfile`, `project.yml`, `Apps/` or `Ironroad.xcodeproj`.** Nothing here needs XcodeGen.
- **Never `git stash`; never revert by path** (`docs/lessons-learned.md`). Work only in your own worktree and commit there with the suite green.
- **Record the rejected designs** in the commit message where a choice was made (`docs/lessons-learned.md`, *record the designs you rejected*).
- **Decisions on the "Still open — flag these, don't pick" list are not tasks.** Multiplier stacking, lamp stacking, the prayer calibration, onboarding and daily steps stay untouched.

## Toolchain and commands

```sh
export PATH=/opt/swiftroot/usr/bin:$PATH
./scripts/test.sh -j 2                              # the full suite; read the count
./scripts/test.sh -j 2 --filter SkillDecayTests     # one type; read the count
```

`-j 2` because several agents share four cores. The first build in a fresh worktree takes about four minutes; later runs take seconds.

## File structure

**Workstream 1 — deploy gates:** modify `scripts/rehearse-sqlite-migrations.sh`, `docs/operations/production-runbook.md`; create `Tests/IronroadPersistenceTests/MigrationLedgerTests.swift`.
**Workstream 2 — documents:** modify `HANDOVER.md`, `README.md`, `docs/operations/production-runbook.md`, `docs/operations/push-notifications.md`, `docs/operations/qa-rig.md`, `docs/operations/ironroad-rename-completion.md`, `docs/superpowers/plans/2026-09-02-qa-rig-design.md`, `docs/superpowers/plans/2026-09-04-fight-hand-and-screen.md`.
**Workstream 3 — the fight's QA affordance:** modify `Sources/IronroadQA/QACommandLine.swift`, `Sources/ironroad-qa/Entrypoint.swift`, `Sources/ironroad-qa/QAServerClient.swift`, `docs/operations/qa-rig.md`; create `Sources/ironroad-qa/FightCommands.swift`, `Tests/IronroadQATests/Fixtures/fights/moor-bandit-win.json` (or a path the test locates from `#filePath`), `Tests/IronroadQATests/FightFixtureGoldenTests.swift`; extend `Tests/IronroadQATests/QACommandLineTests.swift`.
**Workstream 4 — account scoping:** modify `Sources/IronroadPersistence/{SQLiteGameEventStore,SQLiteNotificationOutbox,SQLiteNotificationPreferenceStore,SQLiteDevicePushRegistrationStore,SQLiteWorkoutOutcomeFinalizer}.swift`; extend `Tests/IronroadPersistenceTests/MultiUserScopingTests.swift`; modify `HANDOVER.md` (*Multi-user seams*, the two mechanical checks and the known-gap paragraph).
**Workstream 5 — untested seams:** modify `Sources/IronroadServer/WebhookRouter.swift` (eight guards); create `Tests/IronroadServerTests/AppAuthenticatorTests.swift`, `Tests/IronroadServerTests/UnconfiguredWriteRouteTests.swift`, `Tests/IronroadServerTests/SkillsResponseTests.swift`; extend `Tests/IronroadPersistenceTests/SQLiteFightStoreTests.swift`, `Tests/IronroadQATests/QADevFightReplayTests.swift`, `Tests/IronroadCoreTests/FightPayloadsTests.swift`.
**Workstream 6 — Atrophy:** create `Sources/IronroadCore/SkillDecay.swift`, `Sources/IronroadPersistence/SQLiteSkillDecayStore.swift`, `Sources/IronroadServer/SkillDecayService.swift`, `Tests/IronroadCoreTests/SkillDecayTests.swift`, `Tests/IronroadPersistenceTests/SQLiteSkillDecayStoreTests.swift`, `Tests/IronroadServerTests/SkillDecayServiceTests.swift`; modify `Sources/IronroadPersistence/Database.swift` (`v12-skill-decay`), `Sources/IronroadServer/Stores.swift` (`SkillTotals`, `SkillDecayStore`), `Sources/IronroadPersistence/SQLiteStores.swift` (totals read decay), `Sources/IronroadPersistence/SQLiteStoreSet.swift`, `Sources/IronroadServer/ServerComposition.swift`, `Sources/IronroadServer/SkillsResponse.swift`, `Sources/IronroadCore/SkillsPayload.swift`, `Sources/ironroad-qa-server/Entrypoint.swift` (only if the composition signature changes), `docs/operations/qa-rig.md` (*Reaching a level* gains "letting a level fall").
**Workstream 7 — Move Points and the spend log:** create `Sources/IronroadCore/Journey.swift`, `Sources/IronroadPersistence/SQLiteJourneyStore.swift`, `Tests/IronroadCoreTests/JourneyTests.swift`, `Tests/IronroadPersistenceTests/SQLiteJourneyStoreTests.swift`, `Tests/IronroadServerTests/JourneyRouteTests.swift`; modify `Sources/IronroadPersistence/Database.swift` (`v13-journey-spend-log`), `Sources/IronroadServer/Stores.swift` (`JourneyStore`), `Sources/IronroadServer/WebhookRouter.swift` (`GET /journey`, `POST /journey/spend`), `Sources/IronroadPersistence/SQLiteStoreSet.swift`, `Sources/IronroadServer/ServerComposition.swift`, `Sources/IronroadCore/FightPayloads.swift` or a new `JourneyPayloads.swift`, `Tests/IronroadServerTests/ProductionRouterDevRoutesTests.swift` (only if it enumerates routes), `Apps/Shared/SkillsAPIClient.swift` is **not** touched (the phone wiring is a later, Xcode-gated task).

---

## Workstream 1: Repair the deploy gates that have rotted

**Purpose and spirit.** `docs/lessons-learned.md` is largely about migrations reaching production unverified, and the runbook makes the rehearsal script a pre-deploy gate. The script expects the migration ledger to end at `v8-equipment-drops`; the database registers eleven. Every rehearsal now fails, and the runbook names a migration that does not exist. The spirit is: a gate that cannot rot silently again, and a runbook an operator can follow mid-deploy without being sent to the wrong table or volume.

**Files:** `scripts/rehearse-sqlite-migrations.sh`, `docs/operations/production-runbook.md`, `Tests/IronroadPersistenceTests/MigrationLedgerTests.swift` (create).

**Interfaces.** Produces `IronroadDatabase.registeredMigrationIdentifiers: [String]` (a `public static` in `Database.swift`, derived from the migrator, not a second list) if no equivalent exists; the test and the script both read the truth from that one place.

- [ ] **Step 1: Make the script read the ledger from the code, not from a heredoc.** Replace the hard-coded `expected_migrations` with the output of a small Swift invocation that prints `IronroadDatabase.registeredMigrationIdentifiers` one per line (a `swift run` of a tiny executable is too heavy; prefer `swift test --filter MigrationLedgerTests` writing the list, or a `--print-migrations` mode on an existing executable such as `ironroad-server` guarded so it exits before touching any database). Choose the lightest option that needs no new package target and record the rejected options in the commit. The closing message must no longer say "Applied v1 through v8"; it prints the last identifier applied.
- [ ] **Step 2: Pin the ledger in the suite.** `MigrationLedgerTests` asserts the registered identifiers are exactly `["v1", "v2-workout-history", ..., "v11-fights"]` in order, and that an in-memory database migrated to head reports the same list from `grdb_migrations`. Break it once by appending a bogus identifier locally; confirm the failure names the mismatch; revert.
- [ ] **Step 3: Correct the runbook's migration ledger.** In `docs/operations/production-runbook.md`: the numbered list under *3. Rehearse* becomes eleven entries with the real identifiers (`v9-user-scoping`, `v10-workout-outcomes-and-push`, `v11-fights`); every mention of `v9-workout-outcomes-and-push` becomes `v10-workout-outcomes-and-push`; ranges "v4–v9" and "v1 through v9" become "through v11"; the section heading follows. Grep the file for `v9` afterwards and read every hit.
- [ ] **Step 4: One volume name.** `fly.toml` mounts `ironroad_data`. Replace the two `fitness_xp_data` mentions in the runbook (§1 preflight and §4 step 3) with `ironroad_data`, and add one sentence at the first mention: "`fly.toml` is authoritative for this name; check it before any step that acts on the mount." Leave the rehearsal-volume example name alone unless it also says `fitness_xp`; if it does, rename it `ironroad_rehearsal_<date>`.
- [ ] **Step 5: Full suite and commit.** `./scripts/test.sh -j 2` green; record the count. Commit: "Make the migration rehearsal read the real ledger and correct the runbook's".

**Acceptance criteria.**
- `./scripts/test.sh --filter MigrationLedgerTests` reports at least 2 tests, passing, and was seen failing once.
- `grep -n "v8-equipment-drops" scripts/rehearse-sqlite-migrations.sh` returns nothing; the script's expected list is not a literal.
- `grep -n "v9-workout-outcomes-and-push\|fitness_xp_data" docs/operations/production-runbook.md` returns nothing.
- `bash -n scripts/rehearse-sqlite-migrations.sh` passes. (The script cannot run here: no `sqlite3` binary. Say so in the commit.)

**Out of scope.** Running the rehearsal against a real copy; the Fly cutover question (workstream 2).

---

## Workstream 2: Reconcile the documents that contradict each other

**Purpose and spirit.** Three documents disagree about which Fly app is production, four places carry a stale test count, the QA guide counts six dev routes when there are seven and omits the fight replay route entirely, two "mechanical checks" in the handover no longer produce the results they claim, and two plans describe as unstarted work that has shipped. The spirit is: a new session reading the handover cold reaches the truth without cross-referencing.

**Runs last**, after workstreams 1 and 3 to 7 are merged, so every count it writes is final.

**Files:** `HANDOVER.md`, `README.md`, `docs/operations/production-runbook.md`, `docs/operations/push-notifications.md`, `docs/operations/qa-rig.md`, `docs/operations/ironroad-rename-completion.md`, `docs/superpowers/plans/2026-09-02-qa-rig-design.md`, `docs/superpowers/plans/2026-09-04-fight-hand-and-screen.md`.

- [ ] **Step 1: One production story.** The runbook says the cutover to Fly app `ironroad` happened on 2026-09-03; `fly.toml` and `Dockerfile` name `ironroad` and `/data/ironroad.sqlite`. Rewrite the handover's top *OUTSTANDING* banner and the *Repo state* production paragraph to that story, mark the old `fitness-xp` statements as superseded with the date, and fix the same claim in `docs/operations/push-notifications.md`. **Assumption to state in the commit:** the cutover is taken from the runbook; the owner confirms it from the Fly dashboard.
- [ ] **Step 2: Counts and gates.** Replace every "1060 tests across 126 suites" and "one iPhone shell UI smoke test" with the current count (read it from `./scripts/test.sh` after the merge; do not copy it from this plan) and "seven iPhone UI smoke tests". Replace "CI remains configured to build and smoke the Linux image" and README's description of CI on every change with: CI runs only on manual dispatch since 2026-09-05, why, and that `./scripts/test.sh` on the Dockerfile's toolchain is the Linux gate a contributor runs.
- [ ] **Step 3: The QA guide's routes.** "Six authenticated `/dev/*` routes" becomes seven in `HANDOVER.md` and `docs/operations/qa-rig.md`; the route table gains `POST /dev/fights/replay` with its request body (`QAFightReplayRequest`: `input`, `plays`), success shape (`QAFightReplayPayload`: `log`, `fingerprint`), and failure family (`400`, `401`, `413`, `500`), matching what workstream 3 documents; if workstream 3 has already added the row, reconcile rather than duplicate.
- [ ] **Step 4: The two mechanical checks.** In *Multi-user seams*, restate the first check's expectation (the doc comment in `Sources/ironroad-qa-server/Entrypoint.swift` is a second hit; exclude it or count it) and the second check's expectation to match what workstream 4 leaves behind (after it, the five stores name `user_id`; `SQLiteStoreSet.swift` remains, so say why).
- [ ] **Step 5: Stale plan markers.** `2026-09-02-qa-rig-design.md` header no longer says "Nothing here is implemented"; `2026-09-04-fight-hand-and-screen.md` no longer calls the previous plan's Tasks 19–24 unstarted (19, 20, 22 executed; 21, 23, 24 superseded and re-executed). `ironroad-rename-completion.md`: tick what the repository shows done, correct "v1 through v9" to v11 (or v13 after workstreams 6 and 7), fix the argument-less rehearsal invocation, and leave the rest for the operator with a one-line status per item.
- [ ] **Step 6: Commit.** No code changes; run `./scripts/test.sh -j 2` anyway and record the count. Commit: "Bring the handover, runbook and QA guide back to the truth".

**Acceptance criteria.**
- `grep -rn "fitness-xp.fly.dev\|1060 tests\|six authenticated\|Six authenticated" HANDOVER.md README.md docs/operations` returns only lines that explicitly say "superseded" or "formerly".
- `grep -n "dev/fights/replay" docs/operations/qa-rig.md` finds the route table row.
- Every number written was read from a command in this session, not copied.

---

## Workstream 3: Give the fight mechanic its QA affordance

**Purpose and spirit.** The QA guide's standing rule: a mechanic that arrives without its QA affordance is not finished. The spec names replay as the fight's affordance and says the CLI will call the replay route. The route exists; the command, a fixture and a recipe do not. The spirit is: an operator can prove the engine on a fixture from the command line, on Linux, with no simulator.

**Files:** `Sources/IronroadQA/QACommandLine.swift`, `Sources/ironroad-qa/FightCommands.swift` (create), `Sources/ironroad-qa/Entrypoint.swift`, `Sources/ironroad-qa/QAServerClient.swift`, a committed fixture under `Tests/IronroadQATests/` (not `qa/fixtures/`, which is reserved for the owner's captured sessions), `Tests/IronroadQATests/FightFixtureGoldenTests.swift` (create), `Tests/IronroadQATests/QACommandLineTests.swift`, `docs/operations/qa-rig.md`.

**Interfaces.** `QACommand.fightReplay(fixturePath: String)`; `QAServerClient.replayFight(_ request: QAFightReplayRequest) async throws -> QAFightReplayPayload`; the fixture document is `{"input": FightInput, "plays": [FightPlay], "expectedFingerprint": String}` encoded with `QADevJSON`.

- [ ] **Step 1: The grammar.** Add `fight replay <fixture-path>` to `QACommandLine` with usage text, `missingArgument` and `unexpectedArgument` errors, and tests in `QACommandLineTests` for the happy path and both errors. Update the `help` text.
- [ ] **Step 2: The fixture and its golden.** Build one fixture by running `FightEngine.run` in a test against the moor bandit with a level-40 character (mirror `FightSession.preview`'s input: `Apps/iOS/Fight/FightPreviewData.swift`, which cannot be imported; copy its numbers), choosing a play list that wins; write the JSON with `QADevJSON`. `FightFixtureGoldenTests` decodes it, runs the engine, and asserts the fingerprint equals `expectedFingerprint` and the outcome is `.won`. Break it once by editing the fixture's fingerprint; revert. This is the fight's golden alongside `FightEngineTests.golden`; it must not move that one.
- [ ] **Step 3: The client and the command.** `QAServerClient.replayFight` posts to `/dev/fights/replay` with the QA secret, decodes `QAFightReplayPayload`, and maps `400`/`413`/`401` to the client's existing error family. `FightCommands.run` reads the fixture, calls the client, compares the server's fingerprint with `expectedFingerprint`, prints both and the outcome, and returns `.ok` on a match, `.dataError` on a mismatch or unreadable fixture, `.unavailable` when the server cannot be reached, following `ClockCommands.run`'s shape. Wire it in `Entrypoint.swift`.
- [ ] **Step 4: Exercise the route end to end in a test.** In `Tests/IronroadQATests`, spin the QA router as `QADevFightReplayTests` does, post the fixture's `input` and `plays`, and assert the returned fingerprint equals the fixture's `expectedFingerprint`. That proves the server's replay and the local golden agree.
- [ ] **Step 5: The recipe.** In `docs/operations/qa-rig.md`, add "Proving a fight" beside *Reaching a level*: the command, the fixture's shape, what a match means, and what a mismatch means (a `CombatRules` or registry number moved; the commit that moved it must say so). Add the route table row described in workstream 2 Step 3.
- [ ] **Step 6: Full suite and commit.** Record the count. Commit: "Give the fight its QA affordance: `ironroad-qa fight replay` and a golden fixture".

**Acceptance criteria.**
- `./scripts/test.sh --filter QACommandLineTests` count rises by at least 3 and passes.
- `./scripts/test.sh --filter FightFixtureGoldenTests` reports at least 2 tests, seen failing once.
- `./scripts/test.sh --filter FightEngineTests` still passes and the golden fingerprint in `FightEngineTests.golden` is unchanged (`git diff` on that file is empty).
- `ProductionRouterDevRoutesTests` unchanged and green: no new dev route.
- The fixture lives under `Tests/`, not `qa/fixtures/`.

**Out of scope.** Running the CLI against a live QA server (needs the certificate and Simulator flow); any new `/dev` route.

---

## Workstream 4: Thread the account id through the five notification stores

**Purpose and spirit.** `HANDOVER.md` *Multi-user seams*: five stores query v10's tables without a `user_id` predicate and rely on the column default. Correct with one account, a leak with two. Named there as ordinary follow-up needing no migration. The spirit is the seam's whole point: adding a second account later is a change to the resolver, not to persistence.

**Files:** the five stores; `Tests/IronroadPersistenceTests/MultiUserScopingTests.swift`; `HANDOVER.md` *Multi-user seams*.

- [x] **Step 1: Read the seam.** `Sources/IronroadPersistence/SQLiteFightStore.swift` and `SQLiteSkillLedgerStore.swift` show the pattern: every `SELECT`, `UPDATE`, `INSERT` and `DELETE` names `user_id = ?` and takes `for user: UserID`. `WorkoutEnergyXPTimeoutStore` is the one deliberately unscoped sweep; `SQLiteWorkoutOutcomeFinalizer` is **not** that sweep and must be scoped.
- [x] **Step 2: Scope each store.** For each of the five, add the predicate to every statement and thread `UserID` through the protocol if a method lacks it (check `Sources/IronroadServer/Stores.swift` and the router call sites; the resolver already supplies the user at every route). Keep the leased-worker semantics of `SQLiteNotificationOutbox` intact: a lease is per row, and the sweep that drains the outbox may span users only if the protocol says so; if it must, say why in a comment and in the commit. Two upstream write paths outside the five (`writePendingWorkoutEventShell` in `SQLiteStores.swift`, `writeRecoveryEnergyWorkoutDebit` in `SQLiteRecoveryEnergyWorkoutDebitStore.swift`) never stamped `user_id` either and made the five stores' scoping moot in practice; fixed alongside, recorded in `HANDOVER.md`.
- [x] **Step 3: Prove the leak is closed.** In `MultiUserScopingTests`, for each store: write a row as `.owner` and a row as a second `UserID`, read as each, and assert neither sees the other's. Before scoping, run these tests and confirm they fail (that is the proof the predicate was missing); record which failed.
- [x] **Step 4: The handover's checks.** Update the two mechanical checks and the known-gap paragraph in *Multi-user seams* so they state what is now true.
- [x] **Step 5: Full suite and commit.** Record the count. Commit: "Scope the five notification stores by account".

**Acceptance criteria.**
- `grep -L "user_id" Sources/IronroadPersistence/SQLite*.swift` lists only `SQLiteExerciseTemplateCache.swift` and, if it holds no queries, `SQLiteStoreSet.swift`.
- `./scripts/test.sh --filter MultiUserScopingTests` count rises by at least 5, all passing, with the new ones seen failing before the change.
- No migration added; `MigrationLedgerTests` (workstream 1) or the ledger is unchanged.

---

## Workstream 5: Pin the untested seams

**Purpose and spirit.** The code sweep found behaviour the suite never exercises: eight write routes answer 401 instead of 503 when their write credential is not configured (two routes do it right), the authenticator gating every app route has no direct test, four fight-store branches are unreached, the replay route's 413 and 500 are untested, and the payload clamp that guards a crash is untested. The spirit is: every guard is proved by breaking it once.

**Files:** `Sources/IronroadServer/WebhookRouter.swift`; new `Tests/IronroadServerTests/{AppAuthenticatorTests,UnconfiguredWriteRouteTests,SkillsResponseTests}.swift`; extend `SQLiteFightStoreTests`, `QADevFightReplayTests`, `FightPayloadsTests`.

- [ ] **Step 1: One answer for an unconfigured credential.** Decide 503, matching `/equipment/slots/:slot` and the xp-finalisation route and the API-error shape the fight routes use (`apiError(.serviceUnavailable, code: "service_unavailable", ...)`). Add the guard to the eight routes (`/outcomes/:eventID/seen`, `PUT /notification-preferences`, `PUT` and `DELETE /devices/:installationID/push`, `POST /fights`, `POST /fights/:fightID/plays`, `PUT /bag/worn/:slot`, `POST /pile/recover`), placed **before** authentication so an unconfigured server never reports a caller's credential as wrong. `UnconfiguredWriteRouteTests` is one parameterised test over the ten `(method, path, scope)` pairs, building the router with the relevant key `nil`, expecting 503 for all ten. Run it before the change: eight fail. Record that in the commit.
- [ ] **Step 2: The authenticator.** `AppAuthenticatorTests`: `verify(scope:header:)` over the three scopes × `{authenticated, missing, mismatch, unavailable}`; and that a key for one scope never authenticates another.
- [ ] **Step 3: The fight store's four branches.** In `SQLiteFightStoreTests`: a fled fight writes `outcome = "fled"`, leaves the bag unchanged and writes no pile row; eating more of an item than the bag holds is `.rejected(.invalidPlays)` with the bag untouched; a non-finite date to `open`, `submit`, `wear`, `pile` and `recoverPile` throws `.invalidDate`; a garbage `input_json` row makes `submit` throw `.corruptRow(id)`.
- [ ] **Step 4: The replay route's 413** in `QADevFightReplayTests` (body over the route's limit), matching how the other dev routes cover it.
- [ ] **Step 5: The clamp and the payloads.** `SkillsResponseTests`: `SkillPayload.init(totals:)` with a total above the level-99 XP, negative, `.infinity` and `.nan` neither traps nor produces a negative or non-finite figure. `FightPayloadsTests`: round-trip `SpeciesCardPayload` with every optional populated and empty; `Compendium.build` directly over `[SpeciesRecordCounts]` for each reveal state.
- [ ] **Step 6: Full suite and commit.** Record the count. Commit: "Answer 503, not 401, when a write credential is unconfigured; pin the seams the suite never reached".

**Acceptance criteria.**
- `./scripts/test.sh --filter UnconfiguredWriteRouteTests` reports 10 parameterised cases passing, with eight seen failing before the change.
- `AppAuthenticatorTests` at least 12 cases; `SkillsResponseTests` at least 4; `SQLiteFightStoreTests` count rises by at least 4; `QADevFightReplayTests` by 1; `FightPayloadsTests` by at least 2.
- `FightEngineTests.golden` unchanged.
- No route's success behaviour changes: `FightRouteTests`, `BagRouteTests`, `OutcomeRouteTests`, `DevicePushRouteTests`, `NotificationPreferenceRouteTests` all green.

---

## Workstream 6: Atrophy

**Purpose and spirit.** `ironroad-app-spec.md` *Atrophy*: "Unlike RuneScape, levels fall. Standing still requires work, which is the whole point." Fully specified and unblocked (`HANDOVER.md`, *Still outside MVP*). The first of four dependencies of the production schematic's "every XP source live" gate. The spirit is: a long layoff costs real levels but never your history, the rates differ by system because detraining does, and nothing about it is invented here; every number is the spec's.

**Design, decided here.**
- Decay is an **append-only log beside the earned history**, never a negative `xp_event` (the `xp_event.xp >= 0` and `kind` constraints stand; the ledger is append-only by contract). A new table `skill_decay_event (id, user_id, skill, evaluated_day TEXT, xp_removed DOUBLE >= 0, occurred_at DOUBLE, UNIQUE (user_id, skill, evaluated_day))` in migration **`v12-skill-decay`**. Deleting every decay row restores every level to what the earned history says; that is the projection discipline the map and Energy already follow.
- `SkillTotals` gains `decayed: Double` and `peakLevel: Int`. `total` becomes `earned + granted - decayed`, floored at zero; `peakLevel` is the level of `earned + granted` (decay only removes, so the peak is the earned history's level). The skills payload exposes `decayed` and `peakLevel` so the grid can draw its downward marker later (Xcode work, not here).
- `SkillDecay` in `IronroadCore` is pure: `SkillDecay.Rules` holds the spec's table as named fields per `Skill.Category` and per skill where the category is shared (endurance and conditioning share; flexibility and prayer differ, both `.passive`): grace days, half-life days, floor levels below peak. `SkillDecay.projection(peakXP:decayedSoFar:lastFedAt:evaluatedAt:rules:) -> Double` returns the XP the skill should hold at `evaluatedAt`: unchanged inside grace; otherwise `floor + (xpAtGraceEnd - floor) × 0.5^(daysPastGrace / halfLife)`, where `floor = LevelCurve.xp(forLevel: max(1, peakLevel - floorLevels))` and `xpAtGraceEnd` is the earned total (nothing changes during grace). The amount to append for a day is `max(0, currentTotal - projection)`.
- "Grace resets on any session that feeds it": `lastFedAt` is the latest `xp_event.occurred_at` for that skill and user, `earned` kind. `granted` XP does not reset grace (a lamp is not a session); say so in the code and the commit.
- **Evaluated nightly, on the server's clock.** `SkillDecayService` follows `RecoveryEnergyXPTimeoutService`: injected `now` and `sleep`, a `SkillDecayPolicy` with `scanInterval` (default one hour) and `evaluationHourUTC` (default 03:00), and a store method `evaluate(at now: Date, for user: UserID) async throws -> SkillDecayBatch` that is idempotent per `(user, skill, evaluated_day)`. A restart or a QA clock advance of thirty days catches up day by day, so the projection is path-independent. Because it reads the composition's `now`, `ironroad-qa clock advance 30d` is the QA affordance: no new dev route.
- **Pause** (spec: "a manual toggle ... cap it at four weeks a year"): out of scope here; it needs a settings surface and a product answer on the cap's year boundary. Record it as the one part of the section left, with the reason, in the commit and in `HANDOVER.md`.
- **Muscle memory** (2× toward a previously held level) changes ingest scoring and is the schematic's own next node; not here.

**Files:** as listed under *File structure*.

- [ ] **Step 1: Rules and the pure projection.** `SkillDecay.swift` with `Rules` (`.default` from the spec's table), `projection(...)`, and `amountToRemove(...)`. `SkillDecayTests`: inside grace nothing moves; at exactly one half-life past grace the XP above the floor has halved; the floor holds at any horizon (365 days); the spec's worked numbers for lifting (5 levels down at 4 weeks past grace, 8 at 8 weeks, 10 at 12 weeks, 12 at the floor) hold within one level at level 50 and level 90; a skill at level 1 never goes below the curve's minimum; every category's rule is the spec's (assert the constants by name).
- [ ] **Step 2: The migration and the store.** `v12-skill-decay` after `v11-fights`; `SQLiteSkillDecayStore` conforming to a new `SkillDecayStore` protocol in `Stores.swift` with `evaluate(at:for:)` and `decayedBySkill(for:)`. `SQLiteSkillDecayStoreTests`: two evaluations on the same day append once; a thirty-day catch-up appends one row per day past grace with a monotone cumulative total equal to the pure projection; a session appended after decay resets grace (no new rows until grace elapses again); a second user's rows are invisible. Update `MigrationLedgerTests` if workstream 1 has merged (or leave the coordinator a note).
- [ ] **Step 3: Totals and the payload.** `SkillTotals` gains `decayed` and `peakLevel`; `SQLiteSkillXPStore.totals` (in `SQLiteStores.swift`) joins the decay sum; `SkillPayload` and `SkillsPayload` carry `decayed` and `peakLevel` (additive fields, decoders tolerate their absence). `StoresTests` and `SkillsRouteTests` gain one case each: a decayed skill reports a lower level and its peak.
- [ ] **Step 4: The nightly service.** `SkillDecayService` and `SkillDecayServiceTests` in the timeout service's style (a probe with injected `now`/`sleep`; runs once at start, then at each interval; only evaluates when the UTC day has changed since the last evaluation; a failing evaluation leaves the service alive). Wire it in `ServerComposition` behind the same pattern as the Energy timeout service, and make sure a router built without the decay store still serves. `ServerCompositionTests` gains the service.
- [ ] **Step 5: The QA recipe.** In `docs/operations/qa-rig.md` under *Reaching a level*, add "Letting a level fall": `clock advance 22d` for a lifting skill, then `GET /skills` shows `decayed > 0` and `level < peakLevel`. No new route.
- [ ] **Step 6: Full suite and commit.** Record the count. Commit: "Atrophy: per-skill grace, half-life and floor, evaluated nightly as an append-only decay log", naming the rejected designs (negative `xp_event`; recomputing levels from dates at read time) and why.

**Acceptance criteria.**
- `./scripts/test.sh --filter SkillDecayTests` at least 8 tests; `SQLiteSkillDecayStoreTests` at least 4; `SkillDecayServiceTests` at least 3; all seen failing at least once during development.
- `grep -n "0.5\|21\|28\|42\|56\|12\|25\|20\|15" Sources/IronroadCore/SkillDecay.swift` shows every number inside `Rules` and nowhere else.
- `grep -rn "UPDATE xp_event\|DELETE FROM xp_event" Sources` returns nothing.
- Deleting all `skill_decay_event` rows in a test restores the pre-decay totals exactly (write that test).
- `FightEngineTests.golden` unchanged; `FightPropertyTests` green (fights read levels through `CombatStatistics.project`, which now receives the decayed level: state in the commit that this is intended and that no fight test needed changing, or which did and why).

---

## Workstream 7: Move Points and the spend log

**Purpose and spirit.** The world map document's whole mechanic rests on one derived number and one append-only log, and neither exists: `WildEncounter.roll` already takes a spend ordinal that nothing produces. Movement is the only sink; distance is scale-free because it is measured on the work done, not on what the work is worth to a skill. The spirit is: a completed workout increases the balance exactly once, a pending Energy outcome grants nothing rather than a provisional figure, and removing the feature would leave every level where it was.

**Design, decided here.**
- **Verify first, in a test:** `LiftingXP.calculate` applies no level multiplier to set XP (`setXP = reps × workingSetScale × intensity^exponent`), so `workout_set_xp.xp` already **is** the document's `baseSetXP`. Assumption stated in this plan; if the test finds a level multiplier applied anywhere before the ledger, add a `base_xp` column in the migration and persist both figures, as the document says. Otherwise no set-trace change.
- `Journey.movePoints(baseSessionXP:multiplier:constants:) -> Int` in `IronroadCore`: `round(baseSessionXP × energyMultiplier / constants.xpPerMovePoint)`, `xpPerMovePoint` default 1,000. Only a **terminal** Energy outcome (`applied` or `neutralUnavailable` in `recovery_energy_xp_outcome`) contributes; a `pending` one contributes nothing. The balance is a pure fold: `Journey.balance(awards: [JourneyAward], spends: [JourneySpend]) -> Int`, where a `JourneyAward` is `(workoutID, movePoints)` and a `JourneySpend` is `(ordinal, legs, cost)`. Position is `Journey.position(spends:) -> Int` (leg index reached, starting at 0).
- **The spend log** is server-owned: table `journey_spend (id, user_id, ordinal INTEGER, region_id TEXT, from_leg INTEGER, to_leg INTEGER, cost INTEGER > 0, spent_at DOUBLE, UNIQUE (user_id, ordinal), CHECK (to_leg > from_leg))` in migration **`v13-journey-spend-log`**. Leg cost is `JourneyConstants.movePointsPerLeg`, default 1 (the document leaves it open; one is the identity the acceptance table's numbers were written against). Region is `lowlands`, its leg count the authored region's (`WorldMapRegion.lowlands.legCount` lives in the orchestration target the server does not import; carry the leg count in the request and validate it against a server-side `JourneyConstants.regionLegCount(for:)` table with one entry).
- **Routes.** `GET /journey` (read key): `{balance, position, regionID, spendable}` where `spendable = balance / movePointsPerLeg`. `POST /journey/spend` (app-write key): `{"regionID": "lowlands", "toLeg": n, "ordinal": k}`; the server checks `k == lastOrdinal + 1` (409 otherwise, so a retried request is idempotent), `toLeg > position`, `cost = (toLeg - position) × movePointsPerLeg <= balance` (409 `insufficient_move_points`), appends one row and returns the new `GET /journey` shape. Unconfigured write key answers 503 (workstream 5's rule).
- **Awards.** `JourneyStore.awards(for:)` reads `SUM(workout_set_xp.xp)` per workout joined to the terminal outcome's multiplier; no new award table. A workout reprocessed or corrected replays into the same figure because the fold is over immutable rows.
- The phone (`SkillsAPIClient`, the map's avatar leg) is **not** wired here; that is Xcode-gated. `IRONROAD_DEMO_LEG` stays the map's only position source until then.

**Files:** as listed under *File structure*.

- [ ] **Step 1: The premise.** `JourneyTests.baseSetXPIsUnscaledByLevel`: two sessions of identical sets at different skill levels produce identical `xpBySkill` sums from `LiftingXP.calculate` (levels are not an input, which is the proof). If that cannot be written because a level multiplier exists, stop and record it.
- [ ] **Step 2: The pure fold.** `Journey.swift`: `JourneyConstants`, `movePoints(...)`, `balance(...)`, `position(...)`. `JourneyTests`: the document's five-row table (2,700 → 3, 9,200 → 9, 10,500 → 11, 18,000 → 18, 600 → 1) at multiplier 1; a pending outcome contributes 0; two awards of equal XP fed to different skills are equal; spends reduce the balance and advance the position; the fold is order-independent over awards and ordinal-ordered over spends.
- [ ] **Step 3: The migration and the store.** `v13-journey-spend-log`; `SQLiteJourneyStore` with `awards(for:)`, `spends(for:)`, `appendSpend(_:for:)`. `SQLiteJourneyStoreTests`: an award appears once a workout's outcome is terminal and not before; a duplicate ordinal is rejected; a second user's spends are invisible; a replay of the same workout (ingest is idempotent, so assert through `xp_award`'s uniqueness) leaves the award unchanged.
- [ ] **Step 4: The routes.** `GET /journey` and `POST /journey/spend` in `WebhookRouter`, `JourneyRouteTests` covering: read shape; a spend that succeeds and advances; insufficient balance 409; wrong ordinal 409; unknown region 400; unauthorised 401; unconfigured write key 503; a router built without the store serves 503 on both. If `ProductionRouterDevRoutesTests` enumerates production routes, extend its expectation.
- [ ] **Step 5: Wire and document.** `SQLiteStoreSet`, `ServerComposition`. Add the two routes to README's route list beside the fight routes and one paragraph to `HANDOVER.md` (what exists, what is not: the phone, cardio sessions until cardio XP exists, shortcuts, encounters on the walk).
- [ ] **Step 6: Full suite and commit.** Record the count. Commit: "Move Points and the spend log: the map's one derived number and its one append-only log", naming the rejected designs (phone-owned spend log; a stored award table) and why.

**Acceptance criteria.**
- `./scripts/test.sh --filter JourneyTests` at least 7; `SQLiteJourneyStoreTests` at least 4; `JourneyRouteTests` at least 8; each seen failing once.
- No change to `LiftingXP.swift`, `xp_event`, `xp_award`, `workout_set_xp` or any migration before v13.
- `grep -n "1_000\|1000" Sources/IronroadCore/Journey.swift` shows the divisor only inside `JourneyConstants`.
- `FightEngineTests.golden` and every fight suite unchanged.

---

## Integration

The coordinating session merges each workstream's branch into `claude/linux-workstreams-qsblmf` (off `claude/fight-screen-impl-qsblmf`), runs the full suite after every merge, and resolves exactly two expected conflicts by hand: the migration registration order in `Database.swift` (v12 before v13) and `MigrationLedgerTests`' expected list. Waves: **A** = workstreams 1, 4, 5; **B** = 3, 6, 7; **C** = 2. The integration commit records the final count. One draft pull request against `claude/fight-screen-impl-qsblmf` (it stacks on PR #11), not merged by the session.

## Notes for the reviewer

- **Nothing here touches `Apps/` or the project file**, so no XcodeGen and no simulator gate is owed by this plan. The two features expose fields and routes the phone will read in a later, Xcode-gated task.
- **Two new migrations, both additive.** `v12-skill-decay` and `v13-journey-spend-log`. `MigrationPortabilityTests` and `MigrationLedgerTests` pin them.
- **Decay never edits the earned ledger.** `grep -rn "UPDATE xp_event\|DELETE FROM xp_event" Sources` is empty and a test deletes the decay log and reads the old totals back.
- **The QA affordance for both mechanics is the clock**, which already exists; no new `/dev` route, and `ProductionRouterDevRoutesTests` proves it.
- **Every number is named.** The reviewer can find each grace period, half-life, floor, the Move Point divisor and the leg cost by name in one struct each.
- **The rehearsal script cannot be run in this environment** (no `sqlite3`); its Swift-side pin can, and was.

<!-- END -->
