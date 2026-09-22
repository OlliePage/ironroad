# The Decay Digest Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** During a layoff, one push a week at most, counting how many skills are slipping rather than naming them.

**Architecture:** Decay already runs nightly and already writes `skill_decay_event` rows. This plan adds a pure `DecayDigest` fold over the decay state, makes the long-dormant `decayWarning` notification category actually reachable, and gives the push outbox its first event that did not come from a workout. That last part is the structural cost of the card: `game_event` is declared as a Hevy workout — `source CHECK (source = 'hevy')`, `workout_id NOT NULL`, `workout_title NOT NULL` — and a digest is none of those things. Migration `v32-decay-digest` widens it once, honestly, rather than building a second delivery lane that would duplicate leases, retries and dead-lettering.

**Tech Stack:** Swift 6.1, IronroadCore (dependency-free), IronroadPersistence (GRDB 7 / SQLite), IronroadServer (Hummingbird 2, `Service` background loops), APNsKit, Swift Testing.

**Spec:** `docs/product/2026-09-06-grill-session-decisions.md` § *23. Decay warnings become one weekly digest* (line 232). The card is `docs/superpowers/plans/2026-09-07-grill-workstreams.md` § *Card N1*.

## Global Constraints

- **Node.** `nt-decay-warnings`, already claimed and active on branch `n1-digest`. Release to `branch` in the last task; the coordinator releases to `merged` in the pull request.
- **Migration number.** This card owns exactly one: `v32-decay-digest`. Numbers `v23` to `v31` belong to cards that have not merged, so there will be a gap after `v22-journey-gather`. Do not renumber to close it.
- **Counting, never naming.** The digest's body states how many skills are slipping. It must not name a skill, a muscle, or anything a person did. The tile markers and the inbox carry the detail; the push does not.
- **No screen names a training action.** Every string this card adds must pass `DisplayCopyPolicy` at the `.instruction` tier, and the digest's copy must register with `DisplayCopyRegistry` and be added to `requiredContexts` in `DisplayCopyRegistryTests`.
- **Nothing is ever taken from training that actually happened.** The migration copies every row. No decay row, event row or delivery row is dropped.
- **Fighting never writes XP.** Untouched here; named so a reviewer can check it stayed true.
- **Assumptions travel.** Every number decision 23 left open is marked **Assumption** in the code, in the commit message, and in the node summary. There are two, both named in Task 1.
- **Prove every guard by breaking it once** and say so in the commit body. A filtered run reporting zero tests proved nothing — filter by the suite's type name and read the count.
- **Report, never edit, this plan.** If a task is wrong, say so in the commit and the report; the coordinator changes the plan.
- Never `git stash`. Never `git reset --hard` with uncommitted edits. Never revert by path.

## Rulings carried into this plan

**R1 — the digest evaluates at the instant, never per elapsed day.** Decay's own `evaluate` walks day by day and appends a row per day past grace. The digest does not. It looks at the state as it stands now and decides whether to send. *Why:* replaying a fortnight of digests to a phone that was merely offline is exactly the barrage decision 23 deleted. *Cost if wrong:* a server down for two weeks sends one digest on return instead of two. This is what makes `ironroad-qa clock advance 22d` yield one digest and not fifteen.

**R2 — `game_event` is widened rather than bypassed.** The alternative was a second table plus a second outbox path, or dropping `push_delivery`'s foreign key into `game_event`. Both cost more than one careful rebuild: the first duplicates the whole retry and lease state machine, the second gives up referential integrity for every workout push in order to add one non-workout push. *Why:* the outbox's guarantees are the valuable part and they should have exactly one implementation. *Cost if wrong:* a table rebuild on the table at the heart of ingest, which is why Task 3 carries a round-trip proof.

**R3 — the digest does not go through `SQLiteWorkoutOutcomeFinalizer`.** That type finalises a workout's outcome inside the ingest transaction and its category guard rejects anything but `workoutSummary` and `levelUp`. The digest writes its own `game_event`, `game_event_presentation` and `push_delivery` rows from its own transaction. It copies the finalizer's fan-out shape over `device_push_registration` (`SQLiteWorkoutOutcomeFinalizer.swift:318-339`) rather than calling it. *Why:* a digest has no workout, no Energy and no terminal state; forcing it through a workout finaliser would mean lying in four columns. *Cost if wrong:* one insert path written twice, which the reviewer should check for drift.

**R4 — the decay numbers are not this card's to change.** The code today reads grace 21 / half-life 28 / floor 12 for lifting, 7 / 28 / 25 for cardio, 7 / 42 / 20 for flexibility, 14 / 56 / 15 for prayer (`SkillDecay.Rules.init`, `Sources/IronroadCore/SkillDecay.swift:45-63`). Decisions 29 and 30 re-price prayer and flexibility to 7 / 21 / 30, and card S3 owns that change. This card reads whatever `SkillDecay.Rules` says and must keep working when S3 changes it. *Why:* two cards editing the same constants is how a merge silently reverts one of them. *Cost if wrong:* none, if the digest never hardcodes a decay number — which Task 1's tests check.

---

## File Structure

- Create `Sources/IronroadCore/DecayDigest.swift` — the pure fold and its two constants.
- Modify `Sources/IronroadCore/WorkoutOutcomeContent.swift` — `.decayWarning` stops throwing.
- Modify `Sources/IronroadCore/WorkoutOutcomePresentation.swift` — `validated()` accepts the new category.
- Modify `Sources/IronroadCore/DisplayCopyRegistry.swift` — register `decayDigest`.
- Modify `Sources/IronroadPersistence/Database.swift` — migration `v32-decay-digest`.
- Create `Sources/IronroadPersistence/SQLiteDecayDigestStore.swift` — the rolling-week rule and the three inserts.
- Modify `Sources/IronroadServer/SkillDecayService.swift` — evaluate the digest after decay.
- Modify `Sources/IronroadQA/QADevRoutes.swift` — the clock's drain sweep drives the digest too.
- Tests: `Tests/IronroadCoreTests/DecayDigestTests.swift` (new), `Tests/IronroadPersistenceTests/SQLiteDecayDigestStoreTests.swift` (new), `Tests/IronroadPersistenceTests/DatabaseTests.swift`, `Tests/IronroadServerTests/SkillDecayServiceTests.swift`, `Tests/IronroadCoreTests/DisplayCopyRegistryTests.swift`.

---

### Task 1: The pure digest fold

**Files:**
- Create: `Sources/IronroadCore/DecayDigest.swift`
- Test: `Tests/IronroadCoreTests/DecayDigestTests.swift`

**Interfaces:**
- Consumes: `SkillDecay.Rules`, `SkillDecay.projection(peakXP:lastFedAt:evaluatedAt:rules:)`, `Skill`, `LevelCurve`.
- Produces: `DecayDigestConstants`, `DecayDigestFacts`, `DecayDigest.facts(states:at:rules:constants:)`. Tasks 2 and 4 consume all three.

- [ ] **Step 1: Write the failing tests**

Create `Tests/IronroadCoreTests/DecayDigestTests.swift`:

```swift
import Foundation
import Testing
@testable import IronroadCore

@Suite("The weekly decay digest")
struct DecayDigestTests {
    /// A skill fed `daysAgo` ago, at `level`, with nothing removed yet.
    private func state(_ skill: Skill, level: Int, daysAgo: Double, now: Date) -> DecaySkillState {
        DecaySkillState(
            skill: skill,
            peakXP: Double(LevelCurve.xp(forLevel: level)),
            currentXP: Double(LevelCurve.xp(forLevel: level)),
            lastFedAt: now.addingTimeInterval(-daysAgo * 86_400)
        )
    }

    @Test("Nothing at risk is silence, not an empty digest")
    func silentWhenNothingIsAtRisk() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let states = [state(.chest, level: 50, daysAgo: 1, now: now)]
        #expect(DecayDigest.facts(states: states, at: now, rules: .default) == nil)
    }

    @Test("A skill past its grace is counted as slipping")
    func slippingIsCounted() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        // Lifting grace is 21 days today; read it from the rules, never hardcode it.
        let grace = SkillDecay.Rules.default.lifting.graceDays
        let states = [state(.chest, level: 50, daysAgo: grace + 2, now: now)]
        let facts = DecayDigest.facts(states: states, at: now, rules: .default)
        #expect(facts?.skillsSlipping == 1)
    }

    @Test("A skill inside grace but close to it is at risk, not slipping")
    func atRiskIsSeparateFromSlipping() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let grace = SkillDecay.Rules.default.cardio.graceDays
        let warning = DecayDigestConstants.default.warningDays
        let states = [state(.conditioning, level: 40, daysAgo: grace - warning + 0.5, now: now)]
        let facts = DecayDigest.facts(states: states, at: now, rules: .default)
        #expect(facts?.skillsSlipping == 0)
        #expect(facts?.skillsAtRisk == 1)
    }

    @Test("The digest counts and never names")
    func countsNotNames() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let grace = SkillDecay.Rules.default.lifting.graceDays
        let states = [
            state(.chest, level: 50, daysAgo: grace + 2, now: now),
            state(.back, level: 60, daysAgo: grace + 5, now: now),
        ]
        let facts = DecayDigest.facts(states: states, at: now, rules: .default)
        #expect(facts?.skillsSlipping == 2)
        // The facts type carries no skill identity at all: this is a compile-time
        // guarantee, asserted here so a reviewer sees it was deliberate.
        let mirror = Mirror(reflecting: facts!)
        for child in mirror.children {
            #expect(!(child.value is Skill))
            #expect(!(child.value is [Skill]))
        }
    }

    @Test("A skill already at its floor is not counted again")
    func flooredSkillsAreNotCounted() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        // A level-1 skill has nowhere to fall.
        let states = [state(.chest, level: 1, daysAgo: 400, now: now)]
        #expect(DecayDigest.facts(states: states, at: now, rules: .default) == nil)
    }

    @Test("The digest reads the rules and hardcodes no decay number")
    func readsTheRules() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var rules = SkillDecay.Rules.default
        rules.lifting = SkillDecay.GroupRules(graceDays: 1, halfLifeDays: 28, floorLevelsBelowPeak: 12)
        let states = [state(.chest, level: 50, daysAgo: 3, now: now)]
        // Under the default 21-day grace this is silent; under a 1-day grace it slips.
        #expect(DecayDigest.facts(states: states, at: now, rules: .default) == nil)
        #expect(DecayDigest.facts(states: states, at: now, rules: rules)?.skillsSlipping == 1)
    }
}
```

- [ ] **Step 2: Run them and watch them fail**

Run: `swift test --filter DecayDigestTests 2>&1 | tail -20`
Expected: FAIL to compile — none of the types exist.

- [ ] **Step 3: Write the fold**

Create `Sources/IronroadCore/DecayDigest.swift`:

```swift
import Foundation

/// One skill's decay position at an instant, as the digest needs to see it.
/// Deliberately the minimum: the digest counts, so it must not be handed
/// anything it could accidentally name (decision 23).
public struct DecaySkillState: Sendable, Equatable {
    public let skill: Skill
    public let peakXP: Double
    public let currentXP: Double
    public let lastFedAt: Date

    public init(skill: Skill, peakXP: Double, currentXP: Double, lastFedAt: Date) {
        self.skill = skill
        self.peakXP = peakXP
        self.currentXP = currentXP
        self.lastFedAt = lastFedAt
    }
}

/// Every number decision 23 left open.
public struct DecayDigestConstants: Sendable, Equatable {
    /// How close to the end of grace a skill must be to count as at risk.
    /// **Assumption:** decision 23 fixes the cadence, not this threshold.
    public var warningDays: Double
    /// The rolling window the cadence rule enforces: at most one digest in
    /// any `minimumDaysBetweenDigests`. **Assumption on the boundary only** —
    /// decision 23 says "at most one push a week", and this is that week.
    public var minimumDaysBetweenDigests: Double

    public init(warningDays: Double = 3, minimumDaysBetweenDigests: Double = 7) {
        self.warningDays = warningDays
        self.minimumDaysBetweenDigests = minimumDaysBetweenDigests
    }

    public static let `default` = DecayDigestConstants()
}

/// What the digest says. No skill, no muscle, no movement: a count and a
/// gap. Decision 23 — the tile markers and the inbox carry the detail.
public struct DecayDigestFacts: Sendable, Equatable {
    public let skillsSlipping: Int
    public let skillsAtRisk: Int
    public let daysSinceMostRecentSession: Int

    public init(skillsSlipping: Int, skillsAtRisk: Int, daysSinceMostRecentSession: Int) {
        self.skillsSlipping = skillsSlipping
        self.skillsAtRisk = skillsAtRisk
        self.daysSinceMostRecentSession = daysSinceMostRecentSession
    }
}

public enum DecayDigest {
    /// `nil` when there is nothing to say. A skill counts as *slipping* when
    /// it is past its group's grace and its projection at `date` is strictly
    /// below its current total — a skill already resting on its floor has
    /// nowhere left to fall and is not news. It counts as *at risk* when it
    /// is inside grace but within `warningDays` of leaving it.
    public static func facts(
        states: [DecaySkillState],
        at date: Date,
        rules: SkillDecay.Rules,
        constants: DecayDigestConstants = .default
    ) -> DecayDigestFacts? {
        var slipping = 0
        var atRisk = 0
        var mostRecent: Date?

        for state in states {
            let group = rules.group(for: state.skill)
            let elapsedDays = max(0, date.timeIntervalSince(state.lastFedAt) / 86_400)
            if mostRecent == nil || state.lastFedAt > mostRecent! { mostRecent = state.lastFedAt }

            if elapsedDays > group.graceDays {
                let projected = SkillDecay.projection(
                    peakXP: state.peakXP,
                    lastFedAt: state.lastFedAt,
                    evaluatedAt: date,
                    rules: group
                )
                if projected < state.currentXP { slipping += 1 }
            } else if elapsedDays >= group.graceDays - constants.warningDays {
                atRisk += 1
            }
        }

        guard slipping > 0 || atRisk > 0 else { return nil }
        let gap = mostRecent.map { max(0, Int(date.timeIntervalSince($0) / 86_400)) } ?? 0
        return DecayDigestFacts(
            skillsSlipping: slipping, skillsAtRisk: atRisk, daysSinceMostRecentSession: gap
        )
    }
}
```

If `SkillDecay.Rules` has no `group(for:)` returning `GroupRules`, find what it does have and use that; the recon says routing exists (`"Endurance and conditioning share the cardio row"`). Say in your report which accessor you used.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `swift test --filter DecayDigestTests 2>&1 | tail -20`
Expected: PASS, six tests.

- [ ] **Step 5: Prove the guard by breaking it**

Change `flooredSkillsAreNotCounted`'s level from 1 to 50 and confirm the test fails, then change it back. Say so in the commit.

- [ ] **Step 6: Commit**

```bash
git add Sources/IronroadCore/DecayDigest.swift Tests/IronroadCoreTests/DecayDigestTests.swift
git commit -m "DecayDigest: the pure fold, counting and never naming

Decision 23. Assumption: warningDays = 3 and minimumDaysBetweenDigests
= 7; the decision fixes the cadence, not the threshold. R4: every decay
number is read from SkillDecay.Rules, proved by readsTheRules."
```

---

### Task 2: The copy the digest sends

**Files:**
- Modify: `Sources/IronroadCore/WorkoutOutcomeContent.swift` (`EnglishWorkoutOutcomeContentV1.content(for:)`, the `case .decayWarning, .bonusEvent:` throw at ~L266)
- Modify: `Sources/IronroadCore/WorkoutOutcomePresentation.swift` (`validated()`'s per-category switch, ~L95-131)
- Modify: `Sources/IronroadCore/DisplayCopyRegistry.swift`
- Test: `Tests/IronroadCoreTests/WorkoutOutcomeContentTests.swift`, `Tests/IronroadCoreTests/DisplayCopyRegistryTests.swift`

**Interfaces:**
- Consumes: `DecayDigestFacts`.
- Produces: a `WorkoutOutcomeContent` for `.decayWarning`; the `decayDigest` copy context.

- [ ] **Step 1: Write the failing tests**

```swift
@Test("The decay digest counts and never names a skill")
func decayDigestCopyCounts() throws {
    let content = try EnglishWorkoutOutcomeContentV1().content(
        for: .decayWarning,
        arguments: .decayDigest(DecayDigestFacts(
            skillsSlipping: 3, skillsAtRisk: 1, daysSinceMostRecentSession: 24
        ))
    )
    #expect(content.body.contains("3"))
    for skill in Skill.allCases {
        #expect(!content.body.contains(skill.displayName))
        #expect(!content.title.contains(skill.displayName))
    }
    #expect(try content.validated() == content)
}

@Test("One slipping skill reads as one, not as 1 skills")
func decayDigestSingularReads() throws {
    let content = try EnglishWorkoutOutcomeContentV1().content(
        for: .decayWarning,
        arguments: .decayDigest(DecayDigestFacts(
            skillsSlipping: 1, skillsAtRisk: 0, daysSinceMostRecentSession: 24
        ))
    )
    #expect(!content.body.contains("1 skills"))
}

@Test("Every decay digest string passes the copy scan")
func decayDigestCopyPassesTheScan() {
    for string in DisplayCopyRegistry.strings(forContext: "decayDigest") {
        #expect(DisplayCopyPolicy.violations(in: string, context: "decayDigest").isEmpty, "\(string)")
    }
}
```

Add `"decayDigest"` to `requiredContexts` in `Tests/IronroadCoreTests/DisplayCopyRegistryTests.swift:47-51`.

- [ ] **Step 2: Run them and watch them fail**

Run: `swift test --filter WorkoutOutcomeContentTests 2>&1 | tail -20`
Expected: FAIL — `.decayWarning` throws `unsupportedContentKey`.

- [ ] **Step 3: Carry the facts into the arguments**

`WorkoutOutcomeContentArguments` today carries a workout's facts. Add a digest case in whatever way the type's existing shape allows: if it is a struct, add an optional `decayDigest: DecayDigestFacts?` and a static factory `.decayDigest(_:)` that leaves every workout field at a documented empty value; if it is an enum, add a case. Choose the smaller change and say which in your report.

- [ ] **Step 4: Write the copy**

```swift
        case .decayWarning:
            guard let digest = arguments.decayDigest else {
                throw WorkoutOutcomeContentError.invalidFacts
            }
            let count = digest.skillsSlipping
            let noun = count == 1 ? "skill has" : "skills have"
            return WorkoutOutcomeContent(
                title: "Skills slipping",
                body: "\(count) \(noun) started to slip. Open the log to see which.",
                iconToken: .adventureLog,
                actionIdentifier: .viewSkill,
                actionTitle: "View levels"
            )
```

If `skillsSlipping` is zero and only `skillsAtRisk` is non-zero, the wording must change rather than say "0 skills have started to slip". Write that branch too, counting the at-risk skills and saying they are close rather than started. Neither branch may name a skill.

`.bonusEvent` keeps throwing: it belongs to card G3, not this one. Leave it exactly as it is.

- [ ] **Step 5: Widen `validated()`**

`WorkoutOutcomePresentationPayload.validated()`'s switch must accept `category == .decayWarning` paired with `categoryIdentifier == .decayWarning` (`"IRONROAD_DECAY_WARNING_V1"`), and must NOT require the workout fields a summary requires. Read the existing cases and mirror their strictness.

- [ ] **Step 6: Register the copy**

```swift
        // A digest names no skill and no movement, so its strings are judged
        // at the strictest tier with no exemption asked for.
        register(context: "decayDigest") {
            (0...3).flatMap { count in
                [
                    (try? EnglishWorkoutOutcomeContentV1().content(
                        for: .decayWarning,
                        arguments: .decayDigest(DecayDigestFacts(
                            skillsSlipping: count, skillsAtRisk: 1, daysSinceMostRecentSession: 24
                        ))
                    ))
                ].compactMap { $0 }.flatMap { [$0.title, $0.body, $0.actionTitle] }
            }
        }
```

- [ ] **Step 7: Run the tests to verify they pass**

Run: `swift test --filter WorkoutOutcomeContentTests`, then `swift test --filter DisplayCopyRegistryTests`
Expected: PASS on both.

- [ ] **Step 8: Commit**

```bash
git add Sources/IronroadCore Tests/IronroadCoreTests
git commit -m "The decay digest's copy: counting, never naming

Decision 23. The .decayWarning content key stops throwing; .bonusEvent
still throws because it belongs to card G3. Guard proved by breaking it:
substituting a skill display name into the body fails the naming test."
```

---

### Task 3: Migration v32 widens the event table

**Files:**
- Modify: `Sources/IronroadPersistence/Database.swift` (register after `"v22-journey-gather"`, ~L1421)
- Test: `Tests/IronroadPersistenceTests/DatabaseTests.swift`

**Interfaces:**
- Consumes: nothing.
- Produces: `game_event.kind`, nullable workout columns, `game_event_presentation.category` accepting `'decayWarning'`, and the `decay_digest` table. Task 4 writes all three.

- [ ] **Step 1: Write the failing tests**

```swift
@Test("A decay digest event needs no workout")
func digestEventNeedsNoWorkout() throws {
    // Migrate, then INSERT a game_event with kind = 'decayDigest',
    // workout_id NULL, source_workout_id NULL, workout_title NULL,
    // source = 'ironroad'. Expect it to succeed.
}

@Test("A workout event still needs every workout column")
func workoutEventStillNeedsItsColumns() throws {
    // INSERT a game_event with kind = 'workout' and workout_id NULL.
    // Expect the CHECK to refuse it.
}

@Test("Every pre-v32 event survives as a workout event")
func existingEventsAreWorkoutEvents() throws {
    // Build a database at v22 with two game_event rows and a push_delivery
    // row referencing one of them, migrate to v32, and assert: both events
    // are still there with kind = 'workout', and the push_delivery row's
    // foreign key still resolves.
}

@Test("The presentation table accepts a decay warning")
func presentationAcceptsDecayWarning() throws {
    // INSERT a game_event_presentation with category 'decayWarning' and
    // category_identifier 'IRONROAD_DECAY_WARNING_V1'. Expect success.
    // Then the same category with the wrong identifier. Expect refusal.
}
```

- [ ] **Step 2: Run them and watch them fail**

Run: `swift test --filter DatabaseTests 2>&1 | tail -20`

- [ ] **Step 3: Write the migration**

Register `"v32-decay-digest"` after `"v22-journey-gather"`. It does three things.

**(a) Rebuild `game_event`.** Copy the `CREATE TABLE game_event` statement out of migration `"v10-workout-outcomes-and-push"` verbatim, then apply exactly these five changes and nothing else:

1. Add, as the second column, `kind TEXT NOT NULL DEFAULT 'workout' CHECK (kind IN ('workout', 'decayDigest'))`.
2. `source TEXT NOT NULL CHECK (source = 'hevy')` becomes `CHECK (source IN ('hevy', 'ironroad'))`.
3. `source_workout_id`, `workout_id` and `workout_title` lose their `NOT NULL`. Keep every other CHECK on them exactly as written, since a CHECK on a NULL evaluates to NULL and therefore passes.
4. Add one table-level CHECK:
   ```sql
   CHECK (
       (kind = 'workout') = (
           workout_id IS NOT NULL
           AND source_workout_id IS NOT NULL
           AND workout_title IS NOT NULL
           AND source = 'hevy'
       )
   )
   ```
5. The `UNIQUE (source, source_workout_id, schema_version)` stays. SQLite treats NULLs as distinct in a UNIQUE index, so many digest rows coexist; that is correct and deliberate.

Do the rebuild as: rename aside, create new, `INSERT ... SELECT` naming every column explicitly with `'workout'` for `kind`, drop the old, then recreate every index the old table had. Register the migration with deferred foreign-key checks so `push_delivery` and `game_event_presentation` survive the rename — GRDB 7 exposes this on `registerMigration`; find the exact spelling in the GRDB version this package pins and say in your report what you used.

**(b) Rebuild `game_event_presentation`** the same way, changing only the two CHECKs:
```sql
    category TEXT NOT NULL CHECK (category IN ('workoutSummary', 'levelUp', 'decayWarning')),
    category_identifier TEXT NOT NULL CHECK (
        (category = 'workoutSummary'
            AND category_identifier = 'IRONROAD_WORKOUT_SUMMARY_V1')
        OR (category = 'levelUp'
            AND category_identifier = 'IRONROAD_LEVEL_UP_V1')
        OR (category = 'decayWarning'
            AND category_identifier = 'IRONROAD_DECAY_WARNING_V1')
    ),
```

**(c) Create the digest ledger:**
```sql
CREATE TABLE decay_digest (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    event_id TEXT NOT NULL
        REFERENCES game_event(event_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    issued_at DOUBLE NOT NULL,
    issued_day TEXT NOT NULL,
    skills_slipping INTEGER NOT NULL CHECK (skills_slipping >= 0),
    skills_at_risk INTEGER NOT NULL CHECK (skills_at_risk >= 0),
    UNIQUE (user_id, issued_day)
)
```
plus `CREATE INDEX idx_decay_digest_user_issued ON decay_digest (user_id, issued_at)`. `issued_day` is the UTC calendar day and exists solely as a same-day idempotency key; the real cadence rule is the rolling window in Task 4.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `swift test --filter DatabaseTests 2>&1 | tail -20`, then the whole persistence suite.
Expected: PASS. Any existing test that inserts a `game_event` should still pass untouched — if one needs editing, that is a signal the rebuild changed something it should not have. Report it rather than editing it.

- [ ] **Step 5: Prove the round trip**

Build a database at `v22`, write a realistic workout event with a presentation and two `push_delivery` rows, migrate to `v32`, and assert every row and every foreign key survived. This is R2's cost and this step is the proof; do not skip it.

- [ ] **Step 6: Commit**

```bash
git add Sources/IronroadPersistence/Database.swift Tests/IronroadPersistenceTests/DatabaseTests.swift
git commit -m "v32-decay-digest: an event that is not a workout

R2: game_event was declared as a Hevy workout, and a digest is not one.
Widened once rather than duplicating the outbox's lease and retry
machinery. Every pre-v32 row copies across as kind = 'workout'; the
round trip is proved with a v22 database carrying push_delivery rows."
```

---

### Task 4: The store, and the rule that it is weekly

**Files:**
- Create: `Sources/IronroadPersistence/SQLiteDecayDigestStore.swift`
- Test: `Tests/IronroadPersistenceTests/SQLiteDecayDigestStoreTests.swift`

**Interfaces:**
- Consumes: `DecayDigest.facts`, `DecayDigestConstants`, the `v32` schema.
- Produces: `SQLiteDecayDigestStore.evaluate(at:for:) async throws -> DecayDigestOutcome`, consumed by Task 5.

- [ ] **Step 1: Write the failing tests**

```swift
@Test("At most one digest in any rolling week")
func atMostOnePerWeek() async throws {
    // A user with three slipping skills. Evaluate on day 0: one digest.
    // Evaluate on day 3: none. Evaluate on day 8: a second digest.
    // Assert decay_digest holds exactly two rows.
}

@Test("Silent when nothing is at risk")
func silentWhenNothingIsAtRisk() async throws {
    // A user who trained yesterday. Evaluate. Expect no digest, no
    // game_event, and no push_delivery row.
}

@Test("A digest fans out to every active registration and no more")
func fansOutToRegistrations() async throws {
    // Two active registrations and one disabled. Expect exactly two
    // push_delivery rows, both referencing the digest's event.
}

@Test("Two evaluations on the same day write one digest")
func sameDayIsIdempotent() async throws {
    // Evaluate twice at different hours of one UTC day. Expect one row,
    // and no unique-constraint error surfacing to the caller.
}

@Test("A digest respects the notification preference")
func preferenceSuppressesTheDigest() async throws {
    // decayWarnings = false. Expect the decay_digest row and the
    // game_event to be written, and NO push_delivery row: the record is
    // kept, the interruption is not made. Mirror whatever the workout
    // path does here and say in the report which it was.
}

@Test("A second user's digest is invisible to the first")
func digestsAreUserScoped() async throws { }
```

- [ ] **Step 2: Run them and watch them fail**

Run: `swift test --filter SQLiteDecayDigestStoreTests 2>&1 | tail -20`

- [ ] **Step 3: Write the store**

The evaluation, in order:

1. Read the user's per-skill decay state — peak XP, current total, last fed instant — from whatever the decay store already reads for `SQLiteSkillDecayStore.evaluate`. Reuse that query; do not write a second one that could drift.
2. Call `DecayDigest.facts(states:at:rules:constants:)`. `nil` ends the evaluation with `.silent`.
3. Refuse if a digest was issued within `constants.minimumDaysBetweenDigests` of `date`: `SELECT MAX(issued_at) FROM decay_digest WHERE user_id = ?`. End with `.tooSoon`.
4. In one transaction: insert the `game_event` row with `kind = 'decayDigest'`, `source = 'ironroad'`, the three workout columns NULL, a fresh `evt_` id built the same way the workout path builds one; insert the `game_event_presentation` row from Task 2's content; insert the `decay_digest` row with `issued_day` as the UTC day; and, if the preference allows, one `push_delivery` row per active registration, copying the shape at `SQLiteWorkoutOutcomeFinalizer.swift:318-339`, with `collapse_id` set to the event id.
5. `ON CONFLICT (user_id, issued_day) DO NOTHING` on the `decay_digest` insert, and treat zero changes as `.alreadyIssued` rather than an error.

Return an enum: `case issued(eventID: String, deliveries: Int)`, `case silent`, `case tooSoon`, `case alreadyIssued`.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `swift test --filter SQLiteDecayDigestStoreTests 2>&1 | tail -20`
Expected: PASS, seven tests.

- [ ] **Step 5: Prove the guard by breaking it**

Set `minimumDaysBetweenDigests` to 0 and confirm `atMostOnePerWeek` fails, then restore it. Say so in the commit.

- [ ] **Step 6: Commit**

```bash
git add Sources/IronroadPersistence Tests/IronroadPersistenceTests
git commit -m "SQLiteDecayDigestStore: one digest a week, fanned out per device

Decision 23. R3: the digest writes its own event, presentation and
delivery rows rather than going through the workout finaliser, whose
category guard rejects everything but a summary and a level-up. Guard
proved by breaking it: a zero-day window issues a second digest."
```

---

### Task 5: Wire it to the clock, and release

**Files:**
- Modify: `Sources/IronroadServer/SkillDecayService.swift`
- Modify: `Sources/IronroadServer/ServerComposition.swift`
- Modify: `Sources/IronroadQA/QADevRoutes.swift` (`drainSweep`, ~L142-156)
- Modify: `docs/operations/qa-rig.md`, `HANDOVER.md`
- Test: `Tests/IronroadServerTests/SkillDecayServiceTests.swift`, `Tests/IronroadQATests/`

**Interfaces:**
- Consumes: Task 4's store.
- Produces: nothing later in this card.

- [ ] **Step 1: Write the failing tests**

```swift
@Test("The nightly job evaluates the digest after decay, never before")
func digestFollowsDecay() async throws {
    // A recording double for both stores. Assert the call order.
}

@Test("A failed digest evaluation does not stop decay from advancing its day")
func digestFailureIsIsolated() async throws {
    // The digest store throws. Assert decay still recorded its day and the
    // service did not crash, and that the failure was logged.
}

@Test("Advancing the QA clock past a layoff yields one digest, not one per day")
func clockAdvanceYieldsOneDigest() async throws {
    // Advance 22 days in one call. Assert exactly one decay_digest row.
    // R1: the digest evaluates at the instant, never per elapsed day.
}
```

- [ ] **Step 2: Run them and watch them fail**

Run: `swift test --filter SkillDecayServiceTests 2>&1 | tail -20`

- [ ] **Step 3: Wire the service**

`SkillDecayService` gains an optional digest store. After `store.evaluate(at:for:)` succeeds, it calls `digest?.evaluate(at:for:)`. A throw from the digest is caught, logged, and does not prevent the day from being marked evaluated — decay is the load-bearing job and the digest is the courtesy.

Thread the store through `ServerComposition` the same way `clueScrollRules` is threaded (`ServerComposition.swift:52,76,92,147,167`).

- [ ] **Step 4: Wire the QA clock**

`QADevRoutes.drainSweep` currently drains only `ExpiredOutcomeSweep`. Add a digest evaluation at the destination instant, after the sweep. This is what makes the card's acceptance line — `ironroad-qa clock advance 22d` yields one digest in the outbox, not fifteen — actually testable, and it is R1 made visible.

- [ ] **Step 5: Document it**

`docs/operations/qa-rig.md` gains a step for the digest: advance the clock past a layoff, expect one banner, and say which. `HANDOVER.md` records that `game_event` now carries non-workout events and what that means for anyone writing a new push.

- [ ] **Step 6: Run everything**

Run: `./scripts/test.sh 2>&1 | tail -5`
Expected: the full suite green. Report the count against the 1807-in-201 baseline plus what this card added.

- [ ] **Step 7: Release the node and commit**

```bash
python3 tools/roadmap/claim.py nt-decay-warnings --release branch \
  --evidence Sources/IronroadCore/DecayDigest.swift \
  --evidence Sources/IronroadPersistence/SQLiteDecayDigestStore.swift \
  --evidence Tests/IronroadPersistenceTests/SQLiteDecayDigestStoreTests.swift
git add -A
git commit -m "The decay digest runs nightly and answers the QA clock

Decision 23. R1: one evaluation at the instant, so a fortnight offline
sends one digest and not fourteen."
```

Then tell the coordinator, which republishes the preview and mirrors the release to master.

---

## Notes for the reviewer

- The riskiest change in the card is Task 3's rebuild of `game_event`. Read the new CREATE TABLE against the old one line by line: the five changes are enumerated in the task, and a sixth is a finding.
- Task 4's preference behaviour — record kept, interruption withheld — must match what the workout path already does. If it does not, that is a finding whichever way it differs.
- The digest must never name a skill. Task 1 asserts it structurally, Task 2 asserts it in the copy. If a diff adds a skill name to either, that is the card's one unforgivable defect.
- No decay constant may be hardcoded anywhere in this card. Card S3 is going to change prayer's and flexibility's numbers, and this card must survive that merge untouched.
