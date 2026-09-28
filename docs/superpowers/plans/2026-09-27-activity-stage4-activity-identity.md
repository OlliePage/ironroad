# Activity scoring, stage 4 — one activity, one award Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. This stage carries the hidden invariants of the whole rollout; its reviewer should be strategist tier.

**Goal:** Recognise when a Hevy row and an Apple Health workout are the same real effort, pay it once from the richer evidence whichever arrived first, give it one set of loot that does not depend on arrival order, ask "Same activity?" when the evidence is doubtful, and make every later change an audited, atomic, replay-stable revision (decisions D4 and D5).

**Architecture:** A pure Core rule, `ActivityMatching.decide`, classifies a newly arriving record against the other source's existing records as *found* (no candidate), *sure* (link) or *doubtful* (attach as pending, ask). A persistence resolver wraps stage 2's founding writer: inside the same write transaction as the Hevy commit or the Health submission, it reads candidates, applies the decision, and, when the paying record changes, re-prices the activity under its stamped rules and writes a revision. Replay still grades only the activity's current base XP, so a revision is one row change plus a replay from the activity's own time. Answers to "Same activity?" arrive on a new route behind `ACTIVITY_SCORING_ENABLED`. Loot is rolled at none of these moments: each activity *settles* once, when both sources are in or six hours after it began, and its drops, pets, clue scrolls and Kinetics are drawn from a stream seeded by its settled record set, so they are the same whichever app's record arrived first.

**Tech Stack:** Swift 6.2, Swift Testing, SwiftPM, GRDB, Hummingbird.

**Spec:** `docs/superpowers/plans/2026-09-19-source-agnostic-activity-scoring.md` (D4, D5, *Acceptance invariants*, Phase 3's write-contract table), stage-2 plan (`docs/superpowers/plans/2026-09-27-activity-stage2-hevy-rows.md`, *Contract shared by stages 2–5*), stage-3 plan (`docs/superpowers/plans/2026-09-27-activity-stage3-health-workouts.md`).

## Owner decisions (27 September 2026, 17:45 UTC)

- **Timing grace (4):** 5 minutes each side, not the 60 seconds first proposed. The matching rule below uses it.
- **Loot (2):** must be the same whichever app's record arrives first. Task 5 (*Settlement*) is the design: nothing is rolled at founding; each activity settles once, when it is complete or six hours after it began, and its loot is seeded by its settled record set.
- **Energy (1):** a Hevy-founded activity takes its workout's Energy tier and keeps it through links; Health-founded stays at 1.
- **Adventure Log (6):** an activity holding a Hevy record opens no outcome of its own at settlement; it is shown inside its workout (stage 5).
- **Kept:** ties to Health (5), one activity per Hevy entry (7), Health duplicates pay twice (8), Flexibility day at midnight Europe/London (9).
- **New question (10), with a default:** the six-hour settlement window. Longer waits make exact order-independence cover later syncs, at the cost of later loot for single-source sessions.

## Global Constraints

- **Entry gate:** stages 2 and 3 and `docs/superpowers/plans/2026-09-27-activity-owner-decisions-addendum.md` merged. Claim `in-activity-identity`.
- **Still switched off.** `ScoringVersion.current` stays `.v5`; `ACTIVITY_SCORING_ENABLED` still defaults off. This stage makes switching on safe; stage 5 switches.
- D4 verbatim: auto-link only when the evidence is sure (same activity type, the Health workout inside the Hevy workout's start and end, distance and active duration within 5 per cent where both are present); a linked activity is paid once from the richer evidence (power, then distance with time, then heart rate, then duration only); a weaker candidate is paid once and asks "Same activity?"; *Separate* pays the second as its own award; an unanswered question stays counted once for ever; overlap alone never links different activity types; two rows in one Hevy session stay distinct; Hevy edits and deletions stay detection-only.
- D5 verbatim: the final figure wins, up or down, as an audited revision under the originally stamped version and Energy tier; levels and muscle memory follow; Kinetics, drops, notices and the Energy debit stand and are neither reissued nor clawed back; a revision is not a new session for forging, decay grace or notifications.
- Every write here is one GRDB write transaction: record state, activity, skills, revision row and the replay commit together or not at all.
- Migrations: one migration, appended after master's last at build time (the addendum takes `v58-activity-energy`, so this plan writes `v59-activity-revision-and-settlement`; renumber and update `MigrationLedgerTests` if master has moved).
- Storage: `SPM=/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/activity-stage4-$(date +%m%d)/spm`.

## The matching rule (the decision this stage implements)

A record is *eligible* against a newcomer when all hold:

1. It came from the other source. Two Hevy records never match; two Health records never match (so two rows in one Hevy session stay distinct, and each Health workout is its own).
2. Same `ActivityType` after each source's mapping. A Hevy "Treadmill" (running) never links to a Health "Walking" workout, however much they overlap.
3. **Timing:** the Health record's exact window lies inside the Hevy record's window (the enclosing Hevy workout) widened by a grace of **5 minutes** at each end (owner decision 4, 27 September 2026): `health.start ≥ hevy.start − 300 s` and `health.end ≤ hevy.end + 300 s`. The grace absorbs the gap between starting or saving a workout in Hevy and on the Watch; D4 says "inside".
4. Its state is `founding`, `linked` or `separated` (a pending record is paid nothing and is never a candidate), and its activity does not already hold a `founding`, `linked` or `pending` record from the newcomer's source (an activity holds at most one record per source).

For each eligible pair compare **figures**: distance, and active duration (Hevy: the sum of the entry's counted set durations; Health: the workout's active duration). A pair of values *agrees* when `|a − b| ≤ 0.05 × max(a, b)`. A figure is *comparable* only when both values are present, finite and positive.

- **Sure:** at least one comparable figure, and every comparable figure agrees.
- **Doubtful:** eligible but not sure (a figure disagrees, or nothing is comparable).

**Decision for the newcomer:** no eligible record → *found* its own activity. Exactly one sure record → *link* to its activity. Otherwise (two or more sure, or only doubtful) → *pending* on the closest candidate, ordered by: largest relative difference among comparable figures (none comparable counts as +∞), then `|end − end|` in seconds, then record id ascending. The ordering is total, so the decision never depends on read order.

**Who pays a linked activity:** the record with the richer evidence, ranked power (average watts and active time, for an activity with a reference power) > distance (distance and active time, for an activity with a reference pace) > heart rate (an attested heart-rate figure) > duration only > nothing, counting a figure only when finite and positive. A tie goes to the Health record (owner decision 5). Because the choice depends only on the two records, the paying record, and therefore the base XP by skill, is the same whichever arrived first.

**What a link does:** attach the newcomer (`linked`), recompute the payer, and if it changed re-price the activity with `ActivityScoring.score` under the activity's `rules_version` (for yoga and Pilates, the flexibility minutes earlier that day exclude the activity's own records), write revision *n+1* with cause `linked` (written even when the figure is unchanged, so the receipt can name both sources), and replay from `min(activity.occurred_at, caller's anchor)`. The activity's id, `occurred_at`, `scoring_version`, `rules_version` and `founding_base_xp` never change.

**Answers:** *Same* turns the pending record into `linked` with cause `confirmedSame`, exactly as a sure link. *Separate* turns it `separated` and founds its own activity (`activity-<its record id>`, its own `occurred_at` and stamped `rules_version`, cause `separated`), which is its own activity in every respect: its own XP and, at its own settlement (Task 5), its own loot. Answers are final: the same answer again is a duplicate; the other answer afterwards is a conflict.

**Energy:** a link or an answer never changes the activity's Energy tier; it stays the founding record's (owner decision 1, addendum Task A3).

**Out of scope, recorded:** a Health workout duplicated by two apps writing to Health stays two Health records, paid twice, as today (owner decision 8). General-cardio rows (addendum Task A1) never link, because Health never produces that type. Legacy `derived-` Health awards recorded before stage 5 are never candidates: they carry no activity record, and history is never matched retrospectively (spec: "never infer a cross-source match solely to fill missing history").

## Review Focus

1. **A link that re-prices an activity dated before the ingest's replay anchor** (a Health run inside a Hevy session that ends later): the replay must start at the activity's own time, or its revised XP never reaches `xp_event`. Pinned by `linkRevisionEarlierThanTheIngestAnchorIsReplayed` (Task 4).
2. **A revision downward after Kinetics were forged and drops rolled:** Kinetics `current_units`, unopened drops and pets must not move (D5). `reconcileKinetics` would otherwise recompute them from the new XP. Pinned by `revisionLeavesKineticsAndDropsStanding` (Task 6).
3. **A crash between writing the revision row and the replay:** nothing is committed; the retried operation writes exactly one revision. Pinned by `correctionIsAtomicAndIdempotent` (Task 6).
4. **Candidates read in a different order on a different day** (index changes, SQLite plan changes): same decision. Pinned by `decisionIgnoresCandidateOrder` (Task 1).
5. **Answering a question twice from two devices, or both Same and Separate:** one outcome, the second answer refused. Pinned by `answersAreIdempotentAndFinal` (Task 7).
6. **The second app's recording arriving after the activity has settled** (a phone offline for a day): XP still revises, but loot must not re-roll or re-price. Pinned by `lateLinkAfterSettlementLeavesLootStanding` (Task 5).

## File structure

- Create `Sources/IronroadCore/ActivityMatching.swift` — the pure rule above.
- Create `Sources/IronroadPersistence/SQLiteActivityIdentity.swift` — candidate reader, resolver, revision writer, answers.
- Modify `Sources/IronroadPersistence/SQLiteStores.swift` (Hevy commit), `SQLiteHealthActivityStore.swift` (Health submission), `SQLiteKineticsStore.swift` (`reconcileKinetics`), `Database.swift` (migration), `Sources/IronroadServer/Stores.swift` (`ProjectionReason.activityRevision`, answer protocol), `WebhookRouter.swift` (answer route).
- Tests: `Tests/IronroadCoreTests/ActivityMatchingTests.swift`, `Tests/IronroadPersistenceTests/ActivityIdentityTests.swift`, `Tests/IronroadPersistenceTests/MigrationLedgerTests.swift`, `Tests/IronroadServerTests/ActivityAnswerRouteTests.swift`.

---

### Task 1: The matching rule, pure

**Files:**
- Create: `Sources/IronroadCore/ActivityMatching.swift`
- Test: `Tests/IronroadCoreTests/ActivityMatchingTests.swift`

**Interfaces:**
- Consumes: `ActivityRecord` (with stage 3's `heartRateBaseXP`), `ActivityScoring.Rules`.
- Produces:

```swift
public enum ActivityMatching {
    public struct Rules: Sendable, Equatable { timingGraceSeconds: Double; figureTolerance: Double; static let v1 }   // v1: 300 s, 0.05
    public struct Candidate: Sendable, Equatable { record: ActivityRecord; activityID: String; isOpenToNewcomerSource: Bool }
    public enum Decision: Sendable, Equatable { case found; case sure(Candidate); case doubtful(Candidate) }
    public enum EvidenceRank: Int, Sendable, Comparable { case nothing, duration, heartRate, distance, power }
    public static func decide(newcomer: ActivityRecord, candidates: [Candidate], rules: Rules = .v1) -> Decision
    public static func timingAgrees(_ a: ActivityRecord, _ b: ActivityRecord, graceSeconds: Double) -> Bool
    public static func rank(_ record: ActivityRecord, rules: ActivityScoring.Rules) -> EvidenceRank
    public static func payingRecord(_ a: ActivityRecord, _ b: ActivityRecord, rules: ActivityScoring.Rules) -> ActivityRecord
}
```

- [ ] **Step 1: Write the failing tests** — create `Tests/IronroadCoreTests/ActivityMatchingTests.swift`:

```swift
import Foundation
import Testing
@testable import IronroadCore

private let t0 = Date(timeIntervalSince1970: 1_758_274_200) // 19 Sep 2026 09:30 UTC

private func hevy(_ id: String = "hevy-w-4", _ activity: ActivityType = .rowing, start: Double = 0, end: Double = 5400,
                  active: Double? = 300, metres: Double? = 1000) -> ActivityRecord {
    ActivityRecord(recordID: id, source: .hevy, sourceWorkoutID: "w", activity: activity,
                   windowStart: t0.addingTimeInterval(start), windowEnd: t0.addingTimeInterval(end), windowIsExact: false,
                   occurredAt: t0.addingTimeInterval(end), activeSeconds: active, elapsedSeconds: nil,
                   distanceMetres: metres, averageWatts: nil)
}

private func health(_ id: String = "health-a", _ activity: ActivityType = .rowing, start: Double = 3000, end: Double = 3320,
                    active: Double? = 305, metres: Double? = 990, watts: Double? = nil, heartRate: Double? = nil) -> ActivityRecord {
    ActivityRecord(recordID: id, source: .health, sourceWorkoutID: id, activity: activity,
                   windowStart: t0.addingTimeInterval(start), windowEnd: t0.addingTimeInterval(end), windowIsExact: true,
                   occurredAt: t0.addingTimeInterval(end), activeSeconds: active, elapsedSeconds: end - start,
                   distanceMetres: metres, averageWatts: watts, heartRateBaseXP: heartRate)
}

private func candidate(_ record: ActivityRecord, open: Bool = true) -> ActivityMatching.Candidate {
    .init(record: record, activityID: "activity-" + record.recordID, isOpenToNewcomerSource: open)
}

@Suite("Activity matching (D4)")
struct ActivityMatchingTests {

    @Test func sureMatchNeedsSameTypeTimingAndFiguresWithinFivePercent() {
        #expect(ActivityMatching.decide(newcomer: health(), candidates: [candidate(hevy())]) == .sure(candidate(hevy())))
    }

    @Test func fivePercentIsMeasuredAgainstTheLargerFigure() {
        let agrees = health(active: 300, metres: 950)
        let disagrees = health(active: 300, metres: 949)
        #expect(ActivityMatching.decide(newcomer: agrees, candidates: [candidate(hevy())]) == .sure(candidate(hevy())))
        #expect(ActivityMatching.decide(newcomer: disagrees, candidates: [candidate(hevy())]) == .doubtful(candidate(hevy())))
    }

    @Test func missingFiguresMakeADoubtfulCandidateNotASureOne() {
        let bare = health(active: nil, metres: nil)
        #expect(ActivityMatching.decide(newcomer: bare, candidates: [candidate(hevy())]) == .doubtful(candidate(hevy())))
    }

    @Test func overlapAloneDoesNotMerge() {
        let walk = health(.walking)
        #expect(ActivityMatching.decide(newcomer: walk, candidates: [candidate(hevy())]) == .found)
    }

    @Test func timingGraceIsFiveMinutesEachSide() {
        let justInside = health(start: -300, end: 0)
        let justOutside = health(start: -301, end: -1)
        #expect(ActivityMatching.decide(newcomer: justInside, candidates: [candidate(hevy())]) != .found)
        #expect(ActivityMatching.decide(newcomer: justOutside, candidates: [candidate(hevy())]) == .found)
        let lateEnd = health(start: 5400, end: 5701)
        #expect(ActivityMatching.decide(newcomer: lateEnd, candidates: [candidate(hevy())]) == .found)
    }

    @Test func twoRecordsFromOneSourceNeverMatch() {
        #expect(ActivityMatching.decide(newcomer: hevy("hevy-w-5"), candidates: [candidate(hevy())]) == .found)
        #expect(ActivityMatching.decide(newcomer: health("health-b"), candidates: [candidate(health())]) == .found)
    }

    @Test func twoRowsInOneSessionStayDistinct() {
        // Both rows surely match the one Health workout: never link to both,
        // never guess silently. The closer one is asked about.
        let rowA = hevy("hevy-w-3", active: 300, metres: 1000)
        let rowB = hevy("hevy-w-4", active: 304, metres: 995)
        let decision = ActivityMatching.decide(newcomer: health(active: 305, metres: 995),
                                               candidates: [candidate(rowA), candidate(rowB)])
        #expect(decision == .doubtful(candidate(rowB)))
    }

    @Test func anActivityAlreadyHoldingTheNewcomersSourceIsClosed() {
        #expect(ActivityMatching.decide(newcomer: health(), candidates: [candidate(hevy(), open: false)]) == .found)
    }

    @Test func decisionIgnoresCandidateOrder() {
        let rows = [hevy("hevy-w-1", active: 290, metres: 1040), hevy("hevy-w-2", active: 330, metres: 1000),
                    hevy("hevy-w-3", active: nil, metres: nil)].map { candidate($0) }
        let newcomer = health(active: 305, metres: 990)
        let expected = ActivityMatching.decide(newcomer: newcomer, candidates: rows)
        for permutation in [rows.reversed(), [rows[1], rows[2], rows[0]], [rows[2], rows[0], rows[1]]] {
            #expect(ActivityMatching.decide(newcomer: newcomer, candidates: Array(permutation)) == expected)
        }
    }

    @Test func sureIsSymmetricInArrivalOrder() {
        let pairs: [(ActivityRecord, ActivityRecord)] = [(hevy(), health()), (hevy(), health(metres: 800)),
                                                         (hevy(.running), health()), (hevy(), health(start: -120))]
        for (h, k) in pairs {
            let healthFirst = ActivityMatching.decide(newcomer: h, candidates: [candidate(k)])
            let hevyFirst = ActivityMatching.decide(newcomer: k, candidates: [candidate(h)])
            switch (healthFirst, hevyFirst) {
            case (.found, .found), (.sure, .sure), (.doubtful, .doubtful): break
            default: Issue.record("asymmetric for \(h.recordID) / \(k.recordID)")
            }
        }
    }

    @Test func richerEvidencePays() {
        let rules = ActivityScoring.Rules.v6
        #expect(ActivityMatching.rank(health(watts: 110), rules: rules) == .power)
        #expect(ActivityMatching.rank(hevy(), rules: rules) == .distance)
        #expect(ActivityMatching.rank(health(active: 305, metres: nil, heartRate: 500), rules: rules) == .heartRate)
        #expect(ActivityMatching.rank(hevy(active: 300, metres: nil), rules: rules) == .duration)
        #expect(ActivityMatching.rank(hevy(active: 300, metres: .nan), rules: rules) == .duration)
        #expect(ActivityMatching.payingRecord(hevy(), health(watts: 110), rules: rules).recordID == "health-a")
        #expect(ActivityMatching.payingRecord(hevy(), health(active: 305, metres: nil, heartRate: 500), rules: rules).recordID == "hevy-w-4")
    }

    @Test func tiesGoToHealthWhicheverArrivedFirst() {
        let rules = ActivityScoring.Rules.v6
        #expect(ActivityMatching.payingRecord(hevy(), health(), rules: rules).recordID == "health-a")
        #expect(ActivityMatching.payingRecord(health(), hevy(), rules: rules).recordID == "health-a")
    }
}
```

- [ ] **Step 2: Run to confirm failure**

Run: `./scripts/test.sh --scratch-path "$SPM" --filter ActivityMatchingTests`
Expected: compile failure, `cannot find 'ActivityMatching' in scope`.

- [ ] **Step 3: Create `Sources/IronroadCore/ActivityMatching.swift`**

```swift
import Foundation

/// Decision D4: when a Hevy row and a Health workout are the same effort.
/// Pure and total: the same inputs in any order give the same decision.
public enum ActivityMatching {

    public struct Rules: Sendable, Equatable {
        /// Owner decision 4 (27 September 2026): seconds either side of the Hevy workout a Health
        /// window may reach and still count as "inside" it.
        public let timingGraceSeconds: Double
        /// D4's "within 5 per cent", measured against the larger figure.
        public let figureTolerance: Double

        public static let v1 = Rules(timingGraceSeconds: 300, figureTolerance: 0.05)
    }

    public struct Candidate: Sendable, Equatable {
        public let record: ActivityRecord
        public let activityID: String
        /// False when that activity already holds a founding, linked or
        /// pending record from the newcomer's source.
        public let isOpenToNewcomerSource: Bool

        public init(record: ActivityRecord, activityID: String, isOpenToNewcomerSource: Bool) {
            self.record = record
            self.activityID = activityID
            self.isOpenToNewcomerSource = isOpenToNewcomerSource
        }
    }

    public enum Decision: Sendable, Equatable {
        case found
        case sure(Candidate)
        case doubtful(Candidate)
    }

    public enum EvidenceRank: Int, Sendable, Comparable {
        case nothing, duration, heartRate, distance, power
        public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }

    public static func decide(newcomer: ActivityRecord, candidates: [Candidate], rules: Rules = .v1) -> Decision {
        let eligible = candidates.filter { candidate in
            candidate.record.source != newcomer.source
                && candidate.record.activity == newcomer.activity
                && candidate.isOpenToNewcomerSource
                && timingAgrees(newcomer, candidate.record, graceSeconds: rules.timingGraceSeconds)
        }
        guard !eligible.isEmpty else { return .found }
        let comparisons = eligible.map { ($0, figures(newcomer, $0.record, tolerance: rules.figureTolerance)) }
        let sure = comparisons.filter { $0.1.isSure }.map(\.0)
        if sure.count == 1 { return .sure(sure[0]) }
        let pool = sure.isEmpty ? comparisons : comparisons.filter { $0.1.isSure }
        let closest = pool.min { lhs, rhs in
            let l = (lhs.1.worstDifference, abs(lhs.0.record.windowEnd.timeIntervalSince(newcomer.windowEnd)), lhs.0.record.recordID)
            let r = (rhs.1.worstDifference, abs(rhs.0.record.windowEnd.timeIntervalSince(newcomer.windowEnd)), rhs.0.record.recordID)
            return l < r
        }!
        return .doubtful(closest.0)
    }

    /// The Health window inside the Hevy window, widened by the grace.
    public static func timingAgrees(_ a: ActivityRecord, _ b: ActivityRecord, graceSeconds: Double) -> Bool {
        guard a.source != b.source else { return false }
        let (hevy, health) = a.source == .hevy ? (a, b) : (b, a)
        return health.windowStart >= hevy.windowStart.addingTimeInterval(-graceSeconds)
            && health.windowEnd <= hevy.windowEnd.addingTimeInterval(graceSeconds)
    }

    public static func rank(_ record: ActivityRecord, rules: ActivityScoring.Rules) -> EvidenceRank {
        let entry = rules.registry[record.activity]
        let timed = usable(record.activeSeconds)
        if entry?.referenceWatts != nil, usable(record.averageWatts), timed { return .power }
        if entry?.referenceSpeedMetresPerSecond != nil, usable(record.distanceMetres), timed { return .distance }
        if record.heartRateBaseXP.map({ $0.isFinite && $0 >= 0 }) == true { return .heartRate }
        if timed || usable(record.elapsedSeconds) { return .duration }
        return .nothing
    }

    /// Richer evidence pays; a tie goes to Health (owner decision 5). Symmetric.
    public static func payingRecord(_ a: ActivityRecord, _ b: ActivityRecord, rules: ActivityScoring.Rules) -> ActivityRecord {
        let (ra, rb) = (rank(a, rules: rules), rank(b, rules: rules))
        if ra != rb { return ra > rb ? a : b }
        return a.source == .health ? a : b
    }

    struct FigureComparison {
        let comparable: Int
        let worstDifference: Double
        let allAgree: Bool
        var isSure: Bool { comparable > 0 && allAgree }
    }

    static func figures(_ a: ActivityRecord, _ b: ActivityRecord, tolerance: Double) -> FigureComparison {
        var comparable = 0
        var worst = 0.0
        var allAgree = true
        for (x, y) in [(a.distanceMetres, b.distanceMetres), (a.activeSeconds, b.activeSeconds)] {
            guard let x, let y, usable(x), usable(y) else { continue }
            comparable += 1
            let difference = abs(x - y) / max(x, y)
            worst = max(worst, difference)
            if abs(x - y) > tolerance * max(x, y) { allAgree = false }
        }
        return FigureComparison(comparable: comparable, worstDifference: comparable == 0 ? .infinity : worst, allAgree: allAgree)
    }

    private static func usable(_ value: Double?) -> Bool { value.map { $0.isFinite && $0 > 0 } ?? false }
}
```

- [ ] **Step 4: Run** — `./scripts/test.sh --scratch-path "$SPM" --filter ActivityMatchingTests` → PASS (13 tests). If `twoRowsInOneSessionStayDistinct` picks the other row, check the ordering key, not the test: `rowB`'s worst relative difference (active time, 1 ÷ 305 ≈ 0.0033) is smaller than `rowA`'s (5 ÷ 305 ≈ 0.0164).

- [ ] **Step 5: Commit**

```bash
git add Sources/IronroadCore/ActivityMatching.swift Tests/IronroadCoreTests/ActivityMatchingTests.swift
git commit -m "core: D4 matching rule, total and symmetric"
```

---

### Task 2: Projection reasons for revisions and settlement

**Files:**
- Modify: `Sources/IronroadServer/Stores.swift:568` (`ProjectionReason.activityRevision = "activity_revision"`)
- Modify: `Sources/IronroadPersistence/Database.swift` (migration rebuilding `projection_run`'s CHECK)
- Test: `Tests/IronroadPersistenceTests/MigrationLedgerTests.swift`, `Tests/IronroadPersistenceTests/ActivityIdentityTests.swift` (new)

- [ ] **Step 1: Write the failing tests** — add `"v59-activity-revision-and-settlement"` to the ledger's expected list; create `ActivityIdentityTests` with:

```swift
    @Test func activityRevisionIsARecordableProjectionReason() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.write { db in
            _ = try recordProjectionRun(reason: .activityRevision, now: Date(timeIntervalSince1970: 1_758_300_000),
                                        workoutsReplayed: 0, levelsChanged: [:], in: db, for: .owner)
        }
    }
```

- [ ] **Step 2: Run** — `--filter "MigrationLedgerTests|ActivityIdentityTests"` → FAIL (`CHECK constraint failed`).

- [ ] **Step 3: Implement** — add the enum case, then a migration that rebuilds `projection_run` exactly as the migration that created `projection_run_repaired` does (search `projection_run_repaired` in `Database.swift`), with `'activity_revision'` and `'activity_settlement'` appended to the CHECK list and the same column list, using `foreignKeyChecks: .deferred` as `v55-outcome-sealed-reward` does. Keep row ids (`INSERT … SELECT *`), because correction and receipt tables store run ids.

- [ ] **Step 4: Run** — `--filter "MigrationLedgerTests|MigrationPortabilityTests|ActivityIdentityTests|SQLiteProjectionStoreTests"` → PASS.

- [ ] **Step 5: Commit** — `git commit -m "persistence: activity_revision projection reason (v59)"` with `Database.swift`, `Stores.swift` and both tests.

---

### Task 3: Candidates and the resolver replace direct founding

**Files:**
- Create: `Sources/IronroadPersistence/SQLiteActivityIdentity.swift`
- Modify: `Sources/IronroadPersistence/SQLiteStores.swift` (the stage-2 loop in `commitScore`), `Sources/IronroadPersistence/SQLiteHealthActivityStore.swift`
- Test: `Tests/IronroadPersistenceTests/ActivityIdentityTests.swift`

**Interfaces:**
- Produces:

```swift
struct ActivityResolution: Equatable {
    enum Kind: Equatable {
        case founded(ActivityScore)
        case linked(activityID: String, revision: Int)
        case pending(activityID: String)
        case duplicate(activityID: String)
    }
    let kind: Kind
    /// Earliest instant the caller's replay must start from; nil for pending and duplicate.
    let replayAnchor: Date?
}
func resolveActivity(_ request: ActivityAwardRequest, causeKey: String, recordedAt: Date,
                     rules: ActivityMatching.Rules = .v1, failpoint: ActivityRevisionFailpoint = .none,
                     in db: Database, for user: UserID) throws -> ActivityResolution
func readMatchCandidates(for newcomer: ActivityRecord, rules: ActivityMatching.Rules,
                         in db: Database, for user: UserID) throws -> [ActivityMatching.Candidate]
```

- Behaviour: `duplicate` if the record id exists. Otherwise read candidates (SQL window prefilter on `activity_type`, other `source`, `link_state IN ('founding','linked','separated')`, `window_end >= newcomer.window_start − grace − 1 day` and `window_start <= newcomer.window_end + grace`; then `ActivityMatching.decide`). `.found` → stage 2's `writeFoundingActivity`. `.sure` → `linkRecord(…, cause: .linked, causeKey: "link:\(recordID)")` (Task 4). `.doubtful` → insert the record with `link_state = 'pending'` against the candidate's activity; no revision, no XP.
- Callers: the Hevy commit replaces `writeFoundingActivity` with `resolveActivity` and replays from `min(occurredAt, resolution anchors…)`; the Health store rolls nothing (Task 5's settlement is the only place loot is rolled), replays from the anchor for `.founded` and `.linked`, and returns `linkState` `.founding`, `.linked` or `.pending` in its receipt (pending: `baseXP: []`).

- [ ] **Step 1: Write the failing tests** — append to `ActivityIdentityTests`. Shared helpers:

```swift
private let t0 = Date(timeIntervalSince1970: 86_400 * 20_350 + 9.5 * 3600)

private func hevyRow(_ index: Int = 4, active: Double? = 300, metres: Double? = 1000) -> ActivityAwardRequest {
    ActivityAwardRequest(record: ActivityRecord(
        recordID: "hevy-w-\(index)", source: .hevy, sourceWorkoutID: "w", activity: .rowing,
        windowStart: t0, windowEnd: t0.addingTimeInterval(5400), windowIsExact: false, occurredAt: t0.addingTimeInterval(5400),
        activeSeconds: active, elapsedSeconds: nil, distanceMetres: metres, averageWatts: nil), rulesVersion: 6)
}

private func healthRow(_ id: String = "health-a", start: Double = 3000, active: Double? = 305, metres: Double? = 990,
                       watts: Double? = nil) -> ActivityAwardRequest {
    ActivityAwardRequest(record: ActivityRecord(
        recordID: id, source: .health, sourceWorkoutID: id, activity: .rowing,
        windowStart: t0.addingTimeInterval(start), windowEnd: t0.addingTimeInterval(start + 320), windowIsExact: true,
        occurredAt: t0.addingTimeInterval(start + 320), activeSeconds: active, elapsedSeconds: 320,
        distanceMetres: metres, averageWatts: watts), rulesVersion: 6)
}

@discardableResult
private func arrive(_ request: ActivityAwardRequest, _ database: IronroadDatabase) throws -> ActivityResolution {
    try database.writer.write { db in
        let resolution = try resolveActivity(request, causeKey: "test:\(request.record.recordID)",
                                             recordedAt: request.record.occurredAt, in: db, for: .owner)
        if let anchor = resolution.replayAnchor {
            try performReplay(anchor: anchor, reason: .activityRevision, now: t0.addingTimeInterval(86_400), in: db, for: .owner)
        }
        return resolution
    }
}

private func state(_ database: IronroadDatabase) throws -> (activities: Int, paidIDs: Set<String>, base: [String: Double]) {
    try database.writer.read { db in
        (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")!,
         Set(try String.fetchAll(db, sql: "SELECT DISTINCT workout_id FROM xp_event WHERE workout_id LIKE 'activity-%'")),
         try Row.fetchAll(db, sql: "SELECT skill, SUM(base_xp) AS b FROM activity_award_skill GROUP BY skill")
            .reduce(into: [:]) { $0[$1["skill"] as String] = $1["b"] as Double })
    }
}
```

  Tests:

```swift
    @Test func crossSourceOrderDoesNotDoubleAward() throws {
        for order in [[hevyRow(), healthRow()], [healthRow(), hevyRow()]] {
            let database = try IronroadDatabase.inMemory()
            for request in order { try arrive(request, database) }
            let result = try state(database)
            #expect(result.activities == 1 && result.paidIDs.count == 1)
            let records = try database.writer.read { db in
                try String.fetchAll(db, sql: "SELECT link_state FROM activity_record ORDER BY link_state")
            }
            #expect(records == ["founding", "linked"])
        }
    }

    @Test func linkedAwardIsIndependentOfArrivalOrder() throws {
        let a = try IronroadDatabase.inMemory(), b = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), a); try arrive(healthRow(watts: 110), a)
        try arrive(healthRow(watts: 110), b); try arrive(hevyRow(), b)
        #expect(try state(a).base == state(b).base)
        #expect(try state(a).base["conditioning"] != nil)
    }

    @Test func doubtfulCandidateIsPaidOnceAndAsks() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), database)
        let before = try state(database)
        #expect(try arrive(healthRow(metres: 800), database).kind == .pending(activityID: "activity-hevy-w-4"))
        #expect(try state(database).base == before.base)
        #expect(try state(database).activities == 1)
    }

    @Test func unansweredQuestionStaysCountedOnceThroughReplay() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), database); try arrive(healthRow(metres: 800), database)
        try database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: t0.addingTimeInterval(86_400 * 30), in: db, for: .owner)
        }
        #expect(try state(database).paidIDs == ["activity-hevy-w-4"])
    }

    @Test func historicalRowsWithoutIdentityAreNeverMatched() async throws {
        let database = try IronroadDatabase.inMemory()
        // A legacy v5 Health award for the same row, recorded before the switch.
        let source = DerivedAwardSources.source(id: "healthkit.workout.conditioning")!
        _ = try await SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 }).record(
            DerivedAwardRequest(awardID: "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", source: source.id,
                                skill: .conditioning, xp: 500, occurredAt: t0.addingTimeInterval(3320), formulaVersion: 5),
            source: source, receivedAt: t0.addingTimeInterval(3320), for: .owner)
        guard case .founded = try arrive(hevyRow(), database).kind else { Issue.record("expected a new activity"); return }
    }
```

- [ ] **Step 2: Run** — `--filter ActivityIdentityTests` → compile failure (`resolveActivity`).

- [ ] **Step 3: Implement** `readMatchCandidates`, `resolveActivity` and the two call-site changes as specified. `linkRecord` is Task 4's; stub it here as `fatalError("Task 4")` only if you are doing Task 3 alone, and do not commit the stub — Tasks 3 and 4 may be committed together.

- [ ] **Step 4: Run** — `--filter "ActivityIdentityTests|SQLiteActivityAwardTests|SQLiteHealthActivityStoreTests|ActivityIngestIntegrationTests"` → PASS.

- [ ] **Step 5: Commit** — `git commit -m "persistence: resolve each arriving record as found, linked or pending"`.

---

### Task 4: Linking re-prices under the stamped rules, as an audited revision

**Files:**
- Modify: `Sources/IronroadPersistence/SQLiteActivityIdentity.swift`
- Test: `Tests/IronroadPersistenceTests/ActivityIdentityTests.swift`

**Interfaces:**
- Produces: `func linkRecord(_ record: ActivityRecord, rulesVersion: Int, toActivity activityID: String, cause: ActivityRevisionCause, causeKey: String, existingPendingRecord: Bool, recordedAt: Date, in db: Database, for user: UserID) throws -> (revision: Int, anchor: Date)`.
- Steps inside: insert (or update from `pending`) the record as `linked`; load the current payer; `newPayer = ActivityMatching.payingRecord(currentPayer, record, rules: rulesVersion's activity rules)`; if the payer changed, `score = ActivityScoring.score(newPayer.evidence(flexibilityMinutesEarlierToday: flexibilityMinutesEarlier(than: activity.occurredAt, excludingActivityID: activityID …)), version: supported(rulesVersion of the activity))`, replace `activity_award_skill`, update `activity` (`revision + 1`, `scored_record_id`, `method`, `explanation`, `speed_factor`); always insert the `activity_revision` row with the cause and key; return the anchor `activity.occurred_at`. Never change `occurred_at`, `scoring_version`, `rules_version`, `founding_base_xp`. Extend `flexibilityMinutesEarlier` with an `excludingActivityID:` parameter so an activity's own records never count as "earlier today".

- [ ] **Step 1: Write the failing tests**:

```swift
    @Test func richerLateEvidenceRevisesTheAwardEitherWay() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(active: 300, metres: nil), database)          // duration estimate
        let estimated = try state(database).base["conditioning"]!
        try arrive(healthRow(), database)                                 // distance with time
        let measured = try state(database).base["conditioning"]!
        #expect(measured != estimated)
        let revisions = try database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT revision, cause, scored_record_id FROM activity_revision ORDER BY revision")
        }
        #expect(revisions.map { $0["cause"] as String } == ["initial", "linked"])
        #expect((revisions[1]["scored_record_id"] as String) == "health-a")
    }

    @Test func linkWithoutAChangeStillAuditsBothSources() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(healthRow(), database)
        let before = try state(database).base
        try arrive(hevyRow(), database)                                  // same rank, Health keeps paying
        #expect(try state(database).base == before)
        #expect(try database.writer.read { db in try Int.fetchOne(db, sql: "SELECT MAX(revision) FROM activity_revision") } == 2)
    }

    @Test func linkRevisionEarlierThanTheIngestAnchorIsReplayed() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(healthRow(metres: nil), database)                    // Health founds at t0+3320, active time only
        try database.writer.write { db in
            // The Hevy commit replays from its own end (t0+5400), later than the activity.
            let resolution = try resolveActivity(hevyRow(), causeKey: "k", recordedAt: t0.addingTimeInterval(5400), in: db, for: .owner)
            let anchor = min(t0.addingTimeInterval(5400), resolution.replayAnchor ?? .distantFuture)
            try performReplay(anchor: anchor, reason: .hevyImport, now: t0.addingTimeInterval(5400), in: db, for: .owner)
        }
        let paid = try database.writer.read { db in
            try Double.fetchOne(db, sql: "SELECT xp FROM xp_event WHERE workout_id = 'activity-health-a' AND skill = 'conditioning'")
        }
        let expectedBase = try ActivityScoring.score(hevyRow().record.evidence(), version: .v6).skillShares[.conditioning]!
        let p = ScoringVersion.v6.levelMultiplier(forLevel: 1)
        #expect(abs((paid ?? 0) - expectedBase * p) < 1e-6)
    }
```

  And, for owner decision 1 (the tier follows the founding record and a link never moves it):

```swift
    @Test func linkNeverChangesTheEnergyTier() throws {
        let hevyFirst = try IronroadDatabase.inMemory(), healthFirst = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), hevyFirst); try arrive(healthRow(), hevyFirst)
        try arrive(healthRow(), healthFirst); try arrive(hevyRow(), healthFirst)
        func tier(_ database: IronroadDatabase) throws -> String? {
            try database.writer.read { db in try String.fetchOne(db, sql: "SELECT energy_workout_id FROM activity") }
        }
        #expect(try tier(hevyFirst) == "w")
        #expect(try tier(healthFirst) == nil)
    }
```

- [ ] **Step 2: Run** — `--filter ActivityIdentityTests` → FAIL.
- [ ] **Step 3: Implement** `linkRecord` as specified.
- [ ] **Step 4: Run** — `--filter "ActivityIdentityTests|ActivityIngestIntegrationTests|SQLiteHealthActivityStoreTests"` → PASS.
- [ ] **Step 5: Commit** — `git commit -m "persistence: linking pays the richer evidence as an audited revision"`.

---

### Task 5: Settlement: one loot roll per activity, the same whichever record arrives first

Owner decision 2 (27 September 2026): loot must be the same whichever app's record arrives first. Rolling when the first record arrives cannot meet that: Health-first would roll against Health's figures and Hevy-first against Hevy's, and a link afterwards cannot un-deliver a pet. So no activity rolls anything when it is founded (stage 2 never did; stage 3 was amended to match). Instead each activity is **settled once**, and settlement rolls its loot from inputs that do not depend on arrival order.

**When an activity settles** (first of these, checked inside every activity write and by a background service):
- *Complete:* it holds a `founding` or `linked` record from both sources and no `pending` record. No further record can join it (one record per source), so its figures are final. This happens in the same transaction as the link or the *Same* answer.
- *Due:* `now ≥ settle_after`, where `settle_after = founding record's occurred_at + 6 hours` [ASSUMPTION — settlement window, owner question 10]. A single-source activity (most Watch workouts, every general-cardio row) settles here. A Health workout that reaches the server more than six hours late settles as soon as it is resolved.
- *Held:* never while its Hevy workout's Energy outcome is `pending` (addendum Task A3), because Kinetics are priced from credited XP. Production's `immediateNeutral` policy makes this instant.

**What settlement does**, in one transaction:
1. `seedKey` = the activity's `founding` and `linked` record ids, sorted, joined by `|`. `seed = FNV1a64.hash(Array("\(user.rawValue)|\(seedKey)".utf8))`; `var stream = SeededStream(seed: seed, name: "activity-loot")`; unit roll `Double(stream.next() >> 11) / 9_007_199_254_740_992`.
2. `draws = SessionRewardDraws.draw(baseXPBySkill: <activity_award_skill>, occurredAt: activity.occurred_at, clueScrollRules:, dropRoll: unit)`, then the equipment pilot rolls from the same stream, `writeEquipmentPilotRolls(workoutID: activityID, baseWorkoutXP: <sum>, acquiredAt: occurred_at, pilotDropRoll: unit, …)`.
3. Insert `activity_settlement` (cause, seed key, loot base, record ids, `settled_at`).
4. `recordSessionRewards` (stage 3) with those draws: drops (materialised by the replay it calls, from these rolls), pets, clue-scroll judging and issue, Kinetics forge (eligible XP after the addendum's Energy rule), the Roadwarden's arrival when the settled set holds a Health record and Endurance XP (`proofID: "derived-" + <Health workout UUID>`), and an outcome with its pushes only when the activity holds no Hevy record. An activity that holds a Hevy record opens no outcome of its own: it appears inside its Hevy workout's entry (owner decision 6; stage 5 shows its loot there). `beforeTotals` are `projectionState(before: <the activity's entry>, at: occurred_at, …).totals`.

Everything in steps 1–4 is a function of the settled record set and its base XP, so two arrival orders that reach the same set before settlement produce identical loot. After settlement nothing re-rolls or re-prices loot: a late link or a later *Same* still revises XP (D5), but drops reconcile from `activity_settlement.loot_base_xp`, not the revised base, and pets, clue scrolls and Kinetics stand. That is the one case where arrival order can still show, and it is audited: the settlement row names the records it saw.

**Files:**
- Modify: `Sources/IronroadPersistence/Database.swift` (Task 2's migration gains the settlement schema)
- Create: `Sources/IronroadPersistence/SQLiteActivitySettlement.swift`
- Modify: `Sources/IronroadPersistence/SQLiteActivityIdentity.swift` (`resolveActivity` and `linkRecord` settle when complete or due), `Sources/IronroadPersistence/SQLiteActivityAwards.swift` (`writeFoundingActivity` sets `settle_after`), `Sources/IronroadPersistence/SQLiteProjectionStore.swift` (drop reconciliation reads `loot_base_xp` for activity ids; unsettled activities reconcile nothing)
- Create: `Sources/IronroadServer/ActivitySettlementService.swift` (pattern: `RecoveryEnergyXPTimeoutService.swift`); modify `ServerConfiguration.swift` (`ACTIVITY_SETTLEMENT_INTERVAL_SECONDS`, default 300, 0 disables), `ServerComposition.swift`, `Stores.swift` (`ActivitySettlementStore`)
- Test: `Tests/IronroadPersistenceTests/ActivitySettlementTests.swift`, `Tests/IronroadServerTests/ServerConfigurationTests.swift`

**Interfaces:**
- Schema (added to Task 2's migration): `ALTER TABLE activity ADD COLUMN settle_after DOUBLE` then `UPDATE activity SET settle_after = occurred_at + 21600`; `CREATE TABLE activity_settlement (user_id TEXT NOT NULL, activity_id TEXT NOT NULL, cause TEXT NOT NULL CHECK (cause IN ('complete', 'deadline', 'waived')), seed_key TEXT NOT NULL, loot_base_xp DOUBLE NOT NULL CHECK (loot_base_xp >= 0), settled_at DOUBLE NOT NULL, PRIMARY KEY (user_id, activity_id))`; `'activity_settlement'` joins the `projection_run` reason CHECK beside `'activity_revision'`, and `ProjectionReason.activitySettlement = "activity_settlement"`.
- `public enum ActivitySettlement { public static let windowSeconds: Double = 6 * 3600; public static func seed(user: UserID, recordIDs: [String]) -> UInt64 }` in Core (`Sources/IronroadCore/ActivitySettlement.swift`), so the seed rule is pure and tested on its own.
- `enum ActivitySettlementCause: String { case complete, deadline, waived }`
- `@discardableResult func settleActivity(_ activityID: String, now: Date, rules: HealthSessionRewardRules, finalizer: SQLiteWorkoutOutcomeFinalizer, eventID: String, waive: Bool = false, in db: Database, for user: UserID) throws -> ActivitySettlementCause?` — nil when already settled, not yet complete or due, or held by pending Energy. `waive: true` (stage 5's correction) writes the row with cause `waived` and rolls nothing.
- `func settleDueActivities(now: Date, …, in db: Database, for user: UserID) throws -> Int`, in `activity_id` order.
- `public protocol ActivitySettlementStore: Sendable { func settleDue(now: Date, for user: UserID) async throws -> Int }`.

- [ ] **Step 1: Write the failing tests** — create `Tests/IronroadPersistenceTests/ActivitySettlementTests.swift`. Reuse the `hevyRow`, `healthRow`, `arrive` and `state` helpers from `ActivityIdentityTests` (move them to a shared `ActivityIdentityTestSupport.swift` in this task).

```swift
import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

/// Loot of one activity with every id stripped, so two databases whose
/// activities were founded by different records can be compared.
private func loot(_ database: IronroadDatabase) throws -> [String] {
    try database.writer.read { db in
        let id = try String.fetchOne(db, sql: "SELECT activity_id FROM activity_settlement") ?? ""
        return try Row.fetchAll(db, sql: "SELECT entry_index, roll FROM session_drop_roll WHERE workout_id = ? ORDER BY entry_index", arguments: [id]).map(\.description)
            + Row.fetchAll(db, sql: "SELECT item_id, quantity, roll, chance FROM session_drop WHERE workout_id = ? ORDER BY item_id", arguments: [id]).map(\.description)
            + Row.fetchAll(db, sql: "SELECT skill, roll, chance FROM skill_pet ORDER BY skill").map(\.description)
            + Row.fetchAll(db, sql: "SELECT current_units, eligible_units, forged FROM kinetics_forge WHERE workout_id = ?", arguments: [id]).map(\.description)
            + Row.fetchAll(db, sql: "SELECT item_id, base_workout_xp FROM equipment_pilot_roll WHERE workout_id = ? ORDER BY item_id", arguments: [id]).map(\.description)
            + Row.fetchAll(db, sql: "SELECT template FROM clue_scroll WHERE source_ref = ?", arguments: [id]).map(\.description)
            + Row.fetchAll(db, sql: "SELECT seed_key, loot_base_xp, cause FROM activity_settlement").map(\.description)
    }
}

private func settleDue(_ database: IronroadDatabase, at now: Date) throws -> Int {
    try database.writer.write { db in
        try settleDueActivities(now: now, rules: .init(clueScrollRules: .default, randomEventsEnabled: false, randomEventRules: .default),
                                finalizer: SQLiteWorkoutOutcomeFinalizer(content: EnglishWorkoutOutcomeContentV1(), deliveryCreationEnabled: false),
                                in: db, for: .owner)
    }
}

@Suite("Activity settlement: one loot roll per activity")
struct ActivitySettlementTests {

    @Test func seedDependsOnlyOnTheSettledRecordSet() {
        let a = ActivitySettlement.seed(user: .owner, recordIDs: ["hevy-w-4", "health-a"])
        let b = ActivitySettlement.seed(user: .owner, recordIDs: ["health-a", "hevy-w-4"])
        #expect(a == b)
        #expect(a != ActivitySettlement.seed(user: .owner, recordIDs: ["hevy-w-4"]))
    }

    @Test func nothingIsRolledBeforeSettlement() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), database)
        #expect(try loot(database).isEmpty)
        #expect(try settleDue(database, at: t0.addingTimeInterval(5400 + 6 * 3600 - 1)) == 0)
    }

    @Test func lootIsIdenticalWhicheverRecordArrivesFirst() throws {
        let hevyFirst = try IronroadDatabase.inMemory(), healthFirst = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), hevyFirst); try arrive(healthRow(watts: 110), hevyFirst)
        try arrive(healthRow(watts: 110), healthFirst); try arrive(hevyRow(), healthFirst)
        let snapshot = try loot(hevyFirst)
        #expect(!snapshot.isEmpty)
        #expect(snapshot == (try loot(healthFirst)))
    }

    @Test func lootIsIdenticalWhenADoubtfulMatchIsAnsweredSameInEitherOrder() throws {
        func run(_ order: [ActivityAwardRequest], question: String) throws -> [String] {
            let database = try IronroadDatabase.inMemory()
            for request in order { try arrive(request, database) }
            _ = try database.writer.write { db in
                try answerActivityQuestion(recordID: question, answer: .same, answeredAt: t0.addingTimeInterval(9000), in: db, for: .owner)
            }
            return try loot(database)
        }
        let a = try run([hevyRow(), healthRow(metres: 800)], question: "health-a")
        let b = try run([healthRow(metres: 800), hevyRow()], question: "hevy-w-4")
        #expect(!a.isEmpty && a == b)
    }

    @Test func aCompleteActivitySettlesInTheLinkingTransaction() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), database); try arrive(healthRow(), database)
        #expect(try database.writer.read { db in try String.fetchOne(db, sql: "SELECT cause FROM activity_settlement") } == "complete")
    }

    @Test func aSingleSourceActivitySettlesOnceAtTheDeadline() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), database)
        let due = t0.addingTimeInterval(5400 + 6 * 3600)
        #expect(try settleDue(database, at: due) == 1)
        let first = try loot(database)
        #expect(try settleDue(database, at: due.addingTimeInterval(3600)) == 0)
        try database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: due.addingTimeInterval(7200), in: db, for: .owner)
        }
        #expect(try loot(database) == first)
        #expect(try database.writer.read { db in try String.fetchOne(db, sql: "SELECT cause FROM activity_settlement") } == "deadline")
    }

    @Test func pendingQuestionHoldsSettlementUntilAnsweredOrDue() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), database); try arrive(healthRow(metres: 800), database)
        #expect(try loot(database).isEmpty)
        #expect(try settleDue(database, at: t0.addingTimeInterval(5400 + 6 * 3600)) == 1)
    }

    @Test func lateLinkAfterSettlementLeavesLootStanding() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(active: 300, metres: nil), database)
        _ = try settleDue(database, at: t0.addingTimeInterval(5400 + 6 * 3600))
        let settled = try loot(database)
        let baseBefore = try state(database).base
        try arrive(healthRow(), database)                          // arrives a day late
        #expect(try state(database).base != baseBefore)            // XP still follows D5
        #expect(try loot(database) == settled)                     // loot does not
    }

    @Test func separateAnswerGivesTheSecondActivityItsOwnLoot() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), database); try arrive(healthRow(metres: 800), database)
        _ = try database.writer.write { db in
            try answerActivityQuestion(recordID: "health-a", answer: .separate, answeredAt: t0.addingTimeInterval(9000), in: db, for: .owner)
        }
        #expect(try settleDue(database, at: t0.addingTimeInterval(86_400)) == 2)
        let keys = try database.writer.read { db in try String.fetchAll(db, sql: "SELECT seed_key FROM activity_settlement ORDER BY seed_key") }
        #expect(keys == ["health-a", "hevy-w-4"])
    }

    @Test func hevyActivityWaitsForItsWorkoutsEnergy() throws {
        let database = try IronroadDatabase.inMemory()
        // Seed a pending recovery_energy_xp_outcome for workout "w" (as SQLiteRecoveryEnergyXPStore's tests do).
        try database.writer.write { db in try seedPendingEnergy(workoutID: "w", in: db) }
        try arrive(hevyRow(), database); try arrive(healthRow(), database)
        #expect(try loot(database).isEmpty)
        try database.writer.write { db in try finalizeEnergy(workoutID: "w", numerator: 1, denominator: 1, in: db) }
        #expect(try settleDue(database, at: t0.addingTimeInterval(9000)) == 1)
    }

    @Test func hevyHeldActivityOpensNoOutcomeOfItsOwnButHealthOnlyDoes() throws {
        let hevyHeld = try IronroadDatabase.inMemory(), healthOnly = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), hevyHeld); try arrive(healthRow(), hevyHeld)
        try arrive(healthRow(), healthOnly)
        _ = try settleDue(healthOnly, at: t0.addingTimeInterval(86_400))
        func outcomes(_ database: IronroadDatabase) throws -> Int {
            try database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_outcome_event WHERE workout_id LIKE 'activity-%'")! }
        }
        #expect(try outcomes(hevyHeld) == 0)
        #expect(try outcomes(healthOnly) == 1)
    }
}
```

  `seedPendingEnergy` and `finalizeEnergy` are small helpers in the shared support file, written against `recovery_energy_xp_outcome`'s real columns (read `SQLiteRecoveryEnergyXPStore.swift`). Confirm the outcome table's name (`openAndFinishHealthOutcome` in `SQLiteHealthOutcome.swift`) and the finaliser's initialiser, and correct the tests, not the code, if they differ.

  Add the Roadwarden arrival test (moved here from stage 3):

```swift
    @Test func roadwardenArrivesAtSettlementWhicheverOrder() async throws {
        let rules = RandomEventRules(arrivalChancePercent: 100, cosmeticChancePercent: 100)
        func sourceRef(_ order: [ActivityAwardRequest]) async throws -> String? {
            let database = try IronroadDatabase.inMemory()
            try await SQLiteRandomEventStore(database: database, enabled: true)
                .setCapability(.init(roadwardenHealth: true), at: t0, for: .owner)
            for request in order { try arrive(request, database, randomEvents: rules) }
            return try await database.writer.read { db in try String.fetchOne(db, sql: "SELECT source_ref FROM random_event") }
        }
        let run = (hevyRow(activity: .running, active: 1800, metres: 5000), healthRow(activity: .running, active: 1805, metres: 4990))
        let a = try await sourceRef([run.0, run.1]), b = try await sourceRef([run.1, run.0])
        #expect(a == "derived-a" && a == b)
    }
```

  (Give the shared `hevyRow`/`healthRow` helpers an `activity:` parameter, the `arrive` helper a `randomEvents:` parameter threaded into settlement, and the Health helper a UUID-shaped `sourceWorkoutID` so the proof id is `derived-<uuid>`; update the expected value accordingly.)

- [ ] **Step 2: Run to confirm failure** — `--filter "ActivitySettlementTests|ServerConfigurationTests"` → compile failure (`settleDueActivities`).

- [ ] **Step 3: Implement** the schema additions, `ActivitySettlement` in Core, `settleActivity` / `settleDueActivities` as specified, the calls from `resolveActivity`, `linkRecord` and `answerActivityQuestion` (after their own writes, `settleActivity(activityID, now: recordedAt, …)`), the drop-reconciliation change in `performReplay` (activity ids use `activity_settlement.loot_base_xp`; unsettled activity ids are skipped, so replay never mints their loot), and the service with its configuration test (`activitySettlementIntervalDefaultsToFiveMinutesAndZeroDisables`).

- [ ] **Step 4: Run** — `./scripts/test.sh --scratch-path "$SPM" --filter "ActivitySettlementTests|ActivityIdentityTests|SQLiteHealthActivityStoreTests|SQLiteDerivedAward|SQLiteRandomEventStore|ServerConfigurationTests"` → PASS.

- [ ] **Step 5: Commit** — `git commit -m "persistence: settle each activity once, with loot seeded by its record set"`.

---

### Task 6: D5 — what a revision moves, what stands, and atomicity

**Files:**
- Modify: `Sources/IronroadPersistence/SQLiteKineticsStore.swift:66-74` (`reconcileKinetics` skips `activity-` ids)
- Modify: `Sources/IronroadPersistence/SQLiteActivityIdentity.swift` (a failpoint seam)
- Test: `Tests/IronroadPersistenceTests/ActivityIdentityTests.swift`

**Interfaces:**
- Produces: `enum ActivityRevisionFailpoint: Sendable { case none, afterRevisionRow }`, threaded as a parameter of `linkRecord` and `answerActivityQuestion` (default `.none`), throwing `ActivityRevisionFailpointError.injected` at that point, like `SQLiteTerminalOutcomeFailpoint`.
- `reconcileKinetics`: `SELECT workout_id FROM kinetics_forge WHERE user_id = ? AND workout_id NOT LIKE 'activity-%'`. An activity's forge was priced once, at founding, and stands (D5). Drops already reconcile against `founding_base_xp` (stage 3).

- [ ] **Step 1: Write the failing tests**:

```swift
    @Test func revisionLeavesKineticsAndDropsStanding() async throws {
        let database = try IronroadDatabase.inMemory()
        // Health founds first with rewards, from duration only: an estimate
        // of 140 × (320 / 60) × 0.5 ≈ 373 base XP for rowing.
        let uuid = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"
        let submission = HealthActivitySubmission(
            submissionID: "health-\(uuid)", workoutUUID: uuid, sourceRevision: 1, activity: .rowing,
            startedAt: t0.addingTimeInterval(3000), endedAt: t0.addingTimeInterval(3320),
            activeSeconds: nil, distanceMetres: nil, averageWatts: nil, method: .durationEstimate,
            heartRateBaseXP: nil, formulaVersion: 6)
        let record = try HealthActivities.validate(submission, now: t0.addingTimeInterval(3400))
        _ = try await SQLiteHealthActivityStore(database: database, dropRoll: { 0 }, pilotDropRoll: { 0.999 })
            .record(submission, record: record, receivedAt: t0.addingTimeInterval(3400), for: .owner)
        // Settle it at its deadline so there is loot to protect (Task 5).
        #expect(try settleDue(database, at: t0.addingTimeInterval(3320 + 6 * 3600)) == 1)
        func rewards() async throws -> [String] {
            try await database.writer.read { db in
                try Row.fetchAll(db, sql: "SELECT * FROM kinetics_forge ORDER BY workout_id").map(\.description)
                    + Row.fetchAll(db, sql: "SELECT * FROM session_drop ORDER BY workout_id, item_id").map(\.description)
                    + Row.fetchAll(db, sql: "SELECT * FROM skill_pet ORDER BY skill").map(\.description)
            }
        }
        let before = try await rewards()
        #expect(!before.isEmpty)
        let baseBefore = try state(database).base["conditioning"]!
        // A slow Hevy row, 500 m in 5:00 (speed factor 0.5, 175 base XP):
        // nothing comparable, so it is doubtful; Same makes it pay, because
        // distance with time outranks duration only. The award falls.
        try arrive(hevyRow(active: 300, metres: 500), database)
        _ = try await database.writer.write { db in
            try answerActivityQuestion(recordID: "hevy-w-4", answer: .same, answeredAt: t0.addingTimeInterval(9000), in: db, for: .owner)
        }
        try await database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: t0.addingTimeInterval(86_400), in: db, for: .owner)
        }
        #expect(try state(database).base["conditioning"]! < baseBefore)
        #expect(try await rewards() == before)
    }
```

  This test calls Task 7's `answerActivityQuestion`: write it now and commit it with Task 7, or move it there. Its first assertion (the award fell) is what makes the second one meaningful.

```swift
    @Test func revisionIsNotANewSession() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(active: 300, metres: nil), database)
        let before = try database.writer.read { db in
            (try Double.fetchOne(db, sql: "SELECT occurred_at FROM activity")!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM correction_outcome")!)
        }
        try arrive(healthRow(), database)
        let after = try database.writer.read { db in
            (try Double.fetchOne(db, sql: "SELECT occurred_at FROM activity")!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM correction_outcome")!)
        }
        #expect(after == before)
    }

    @Test func correctionIsAtomicAndIdempotent() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(active: 300, metres: nil), database)
        let snapshot = try database.writer.read { db in try Row.fetchAll(db, sql: "SELECT * FROM xp_event ORDER BY id").map(\.description) }
        #expect(throws: ActivityRevisionFailpointError.injected) {
            try database.writer.write { db in
                _ = try resolveActivity(healthRow(), causeKey: "k", recordedAt: t0, failpoint: .afterRevisionRow, in: db, for: .owner)
            }
        }
        #expect(try database.writer.read { db in try Row.fetchAll(db, sql: "SELECT * FROM xp_event ORDER BY id").map(\.description) } == snapshot)
        #expect(try database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity_record") } == 1)
        try arrive(healthRow(), database)
        try arrive(healthRow(), database)
        #expect(try database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity_revision") } == 2)
    }

    @Test func replayFromScratchMatchesIncrementalState() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(3, active: 300, metres: nil), database)
        try arrive(hevyRow(4), database)
        try arrive(healthRow(), database)
        try arrive(healthRow("health-b", start: 3400, metres: 700), database)
        func projected() throws -> [String] {
            try database.writer.read { db in
                try Row.fetchAll(db, sql: "SELECT workout_id, skill, xp FROM xp_event ORDER BY workout_id, skill").map(\.description)
                    + Row.fetchAll(db, sql: "SELECT workout_id, skill, xp_bonus FROM muscle_memory_event ORDER BY workout_id, skill").map(\.description)
            }
        }
        let incremental = try projected()
        try database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: t0.addingTimeInterval(86_400), in: db, for: .owner)
        }
        #expect(try projected() == incremental)
    }
```

  Confirm the correction table's name (`recordCorrection` in `SQLiteCorrectionStore.swift`) and fix `correction_outcome` if it differs. `resolveActivity` already declares `failpoint:` (Task 3's signature); define `ActivityRevisionFailpoint` in Task 3's file so it compiles there.

- [ ] **Step 2: Run** — `--filter ActivityIdentityTests` → FAIL.
- [ ] **Step 3: Implement** the Kinetics exclusion and the failpoint.
- [ ] **Step 4: Run** — `--filter "ActivityIdentityTests|SQLiteKinetics|Kinetics|SQLiteDerivedAward"` → PASS; the legacy Kinetics reconciliation tests for Hevy edits must still pass unchanged.
- [ ] **Step 5: Commit** — `git commit -m "persistence: revisions move XP only; one-off rewards stand (D5)"`.

---

### Task 7: "Same activity?" answers

**Files:**
- Modify: `Sources/IronroadPersistence/SQLiteActivityIdentity.swift`
- Modify: `Sources/IronroadServer/Stores.swift` (protocol), `WebhookRouter.swift` (route), `Sources/IronroadPersistence/SQLiteStoreSet.swift` (construction), `ServerStores.swift`, `ServerComposition.swift`
- Create: `Sources/IronroadCore/ActivityQuestions.swift`
- Test: `Tests/IronroadPersistenceTests/ActivityIdentityTests.swift`, `Tests/IronroadServerTests/ActivityAnswerRouteTests.swift`

**Interfaces:**
- Core: `public enum ActivityAnswer: String, Codable, Sendable { case same, separate }`; `public struct ActivityAnswerRequest: Codable, Sendable, Equatable { public let answer: ActivityAnswer }`; `public struct ActivityAnswerReceiptPayload: Codable, Sendable, Equatable { recordID, answer, activityIDs: [String], duplicate: Bool }`.
- Persistence: `func answerActivityQuestion(recordID: String, answer: ActivityAnswer, answeredAt: Date, failpoint: ActivityRevisionFailpoint = .none, in db: Database, for user: UserID) throws -> ActivityAnswerOutcome` with `enum ActivityAnswerOutcome: Equatable { case answered(ActivityAnswerReceiptPayload), duplicate(ActivityAnswerReceiptPayload), conflict, notFound }`. Cause key `answer:<recordID>`; a revision with that key already present → `duplicate` when the answer matches (Same → cause `confirmedSame`; Separate → cause `separated`), else `conflict`. A record not in `pending` and without that key → `notFound`. Same → `linkRecord(…, cause: .confirmedSame, existingPendingRecord: true)`; Separate → set `link_state = 'separated'` and found `activity-<recordID>` with cause `separated` through the stage-2 writer, then replay from the earlier of the two anchors. No one-off rewards.
- Server: `public protocol ActivityAnswerStore: Sendable { func answer(recordID: String, _ request: ActivityAnswerRequest, answeredAt: Date, for user: UserID) async throws -> ActivityAnswerOutcome }`; route `POST /activities/questions/:recordID/answer`, app-write scope, exact keys `["answer"]`, 503 unless `ACTIVITY_SCORING_ENABLED`, 200 / 404 `activity_question_not_found` / 409 `activity_answer_conflict`.

- [ ] **Step 1: Write the failing tests** (persistence):

```swift
    @Test func sameAnswerLinksAndRevises() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(active: 300, metres: nil), database)
        try arrive(healthRow(active: 250), database)                     // active 17 % apart: doubtful
        let outcome = try database.writer.write { db in
            try answerActivityQuestion(recordID: "health-a", answer: .same, answeredAt: t0.addingTimeInterval(9000), in: db, for: .owner)
        }
        guard case .answered = outcome else { Issue.record("\(outcome)"); return }
        #expect(try database.writer.read { db in try String.fetchOne(db, sql: "SELECT link_state FROM activity_record WHERE record_id = 'health-a'") } == "linked")
        #expect(try state(database).activities == 1)
    }

    @Test func separateAnswerPaysTheSecondAsItsOwnAward() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), database)
        try arrive(healthRow(metres: 800), database)
        _ = try database.writer.write { db in
            try answerActivityQuestion(recordID: "health-a", answer: .separate, answeredAt: t0.addingTimeInterval(9000), in: db, for: .owner)
        }
        let result = try state(database)
        #expect(result.activities == 2)
        #expect(result.paidIDs == ["activity-hevy-w-4", "activity-health-a"])
        let rewards = try database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM session_drop_roll WHERE workout_id = 'activity-health-a'")
        }
        #expect(rewards == 0)
    }

    @Test func answersAreIdempotentAndFinal() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), database)
        try arrive(healthRow(metres: 800), database)
        func answer(_ a: ActivityAnswer) throws -> ActivityAnswerOutcome {
            try database.writer.write { db in
                try answerActivityQuestion(recordID: "health-a", answer: a, answeredAt: t0.addingTimeInterval(9000), in: db, for: .owner)
            }
        }
        guard case .answered = try answer(.separate) else { Issue.record("first"); return }
        guard case .duplicate = try answer(.separate) else { Issue.record("repeat"); return }
        #expect(try answer(.same) == .conflict)
        #expect(try state(database).activities == 2)
    }
```

  Route tests (pattern: stage 3's `HealthActivityRouteTests`): `answerRouteIsUnavailableWhileTheFlagIsOff`, `answerIsRecorded`, `unknownRecordIs404`, `secondDifferentAnswerIs409`, `extraKeyIsRefused`.

- [ ] **Step 2: Run** — `--filter "ActivityIdentityTests|ActivityAnswerRouteTests"` → FAIL.
- [ ] **Step 3: Implement** as specified.
- [ ] **Step 4: Run** — same filter → PASS.
- [ ] **Step 5: Commit** — `git commit -m "server: answer Same activity? once, audited, behind the activity flag"`.

---

### Task 8: Verification, handover and release

- [ ] **Step 1:** `./scripts/test.sh --scratch-path "$SPM"` → green; iOS and Watch compile gates → `BUILD SUCCEEDED`.
- [ ] **Step 2:** Update `docs/superpowers/plans/2026-09-19-source-agnostic-activity-scoring.md` Phase 3 with a pointer to this plan's *matching rule* section as the literal D4 contract (the spec asked for it before wiring). Add a dated `HANDOVER.md` paragraph: the rule, the 5-minute grace, the tie-break, settlement and its six-hour window, the answer route, and that stages 2–4 are all still off.
- [ ] **Step 3:** `python3 tools/roadmap/claim.py in-activity-identity --release branch --evidence Tests/IronroadPersistenceTests/ActivityIdentityTests.swift`
- [ ] **Step 4:** Commit `HANDOVER.md`, the spec edit and `docs/roadmap`: `git commit -m "Roadmap: in-activity-identity on branch: one activity, one award"`.

## Acceptance criteria (each is a named test above)

| Invariant | Test |
|---|---|
| Either arrival order: one activity, one paid award, both sources retained | `crossSourceOrderDoesNotDoubleAward` |
| Same base XP whichever arrived first | `linkedAwardIsIndependentOfArrivalOrder` |
| Overlap alone never links; different types stay separate | `overlapAloneDoesNotMerge` |
| Two rows in one Hevy session stay distinct | `twoRowsInOneSessionStayDistinct`, `twoRecordsFromOneSourceNeverMatch` |
| Doubtful: paid once, asked; unanswered stays once | `doubtfulCandidateIsPaidOnceAndAsks`, `unansweredQuestionStaysCountedOnceThroughReplay` |
| Final figure wins, up or down, audited | `richerLateEvidenceRevisesTheAwardEitherWay`, `linkWithoutAChangeStillAuditsBothSources` |
| One-off rewards stand; not a new session | `revisionLeavesKineticsAndDropsStanding`, `revisionIsNotANewSession` |
| Atomic and idempotent | `correctionIsAtomicAndIdempotent`, `answersAreIdempotentAndFinal` |
| Replay is deterministic | `replayFromScratchMatchesIncrementalState`, `decisionIgnoresCandidateOrder`, `linkRevisionEarlierThanTheIngestAnchorIsReplayed` |
| History is never matched retrospectively | `historicalRowsWithoutIdentityAreNeverMatched` |
| Loot is the same whichever record arrives first (owner decision 2) | `lootIsIdenticalWhicheverRecordArrivesFirst`, `lootIsIdenticalWhenADoubtfulMatchIsAnsweredSameInEitherOrder`, `roadwardenArrivesAtSettlementWhicheverOrder` |
| Loot is rolled once, never before settlement, never again | `nothingIsRolledBeforeSettlement`, `aSingleSourceActivitySettlesOnceAtTheDeadline`, `lateLinkAfterSettlementLeavesLootStanding` |
| Settlement waits for completeness, the deadline and Energy | `aCompleteActivitySettlesInTheLinkingTransaction`, `pendingQuestionHoldsSettlementUntilAnsweredOrDue`, `hevyActivityWaitsForItsWorkoutsEnergy` |
| Separate activities have separate loot; Hevy-held ones show inside the workout | `separateAnswerGivesTheSecondActivityItsOwnLoot`, `hevyHeldActivityOpensNoOutcomeOfItsOwnButHealthOnlyDoes` |
| The Energy tier never moves on a link | `linkNeverChangesTheEnergyTier` |

## Self-review record

- Spec coverage: D4 in full (Tasks 1, 3, 7); D5 in full (Tasks 4, 6); owner decision 2 (Task 5); Phase 3 table rows "Hevy ingest", "Health outbox", "Provider retry", "Same source identity; changed evidence, or richer linked record", "Unproven overlap" (Tasks 3–6). "Operator requests today's correction" is stage 5.
- Type consistency: `ActivityMatching.decide`, `resolveActivity`, `linkRecord`, `answerActivityQuestion`, `ActivityAnswer`, `ActivityRevisionFailpoint` are used identically across tasks and by the stage 5 plan.
