# Activity scoring, stage 1 — the shared scorer Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Put Ollie's signed-off activity-scoring rules into `IronroadCore` as a pure, versioned scorer (`ActivityScoring`) carried by a new registered scoring version, v6, without changing what any live workout, award or app scores today.

**Architecture:** Port the calibration candidate (`Sources/IronroadCalibration/Activity/`) into Core as `ActivityScoring`, with its constants carried on `ScoringVersion` as a new optional `activity` field. v6 is v5 plus those rules. It is registered so the server will accept it later, but `ScoringVersion.current` stays v5, so nothing ingests under it until stage 5 switches it on. User-facing explanations are an enumerable copy table registered with `DisplayCopyRegistry`. A cross-check test proves that Core reproduces the signed-off calibration report exactly.

**Tech Stack:** Swift 6.2, Swift Testing, SwiftPM package (`Package.swift`), `IronroadCore` (no new dependencies).

**Spec:** `docs/superpowers/plans/2026-09-19-source-agnostic-activity-scoring.md` (section *Decisions taken — 22 September 2026*, amended at Phase 1 sign-off), `qa/calibration/activity-scoring/report.md`, `docs/product/2026-09-22-activity-scoring-amendment.md`.

## Global Constraints

- `ScoringVersion.current` stays `v5` throughout this stage; `Tests/IronroadServerTests/ScoringWorkoutProcessorTests.swift:155` (`#expect(ScoringVersion.current == .v5)`) must keep passing unchanged.
- v1–v5 are frozen: no field of an existing version changes value (decision 5).
- No change under `Sources/IronroadServer`, `Sources/IronroadPersistence`, `Sources/HevyKit`, `Apps/` in this stage.
- Constants are exactly the signed-off ones: speed-factor floor 0.4, cap 1.5; duration-estimate discount 0.5; assumed maximal MET 10; Conditioning/Endurance boundary 600 active seconds; Flexibility 68 base XP a credited minute, 60 full-rate minutes and 30 half-rate minutes a day; muscle and opposite-cardio share 0.33; per-activity reference paces and METs as in `ActivityCandidateConstants.swift`.
- Heart rate never contributes when a performance path applies; methods are never combined by `max`.
- UK English user copy; every user-facing string is registered in `DisplayCopyRegistry` and passes `DisplayCopyPolicy`.
- Storage: build and test from the external-SSD worktree with `--cache-path "/Volumes/2TB SSD_Storage/MacOffload/Development/Cache/swiftpm"`.
- Keep shell commands short and single-purpose; never chain a deletion into a command.

## The five stages (this plan details stage 1)

| Stage | Roadmap node | Delivers | Switched on? |
|---|---|---|---|
| 1 | `pr-activity-scorer` | Shared scorer and v6 in Core (this plan) | No live effect |
| 2 | `in-hevy-activity` | Hevy distance/duration rows scored through the shared scorer on the server, behind `ACTIVITY_SCORING_ENABLED` (off) | Off |
| 3 | `pr-health-activity` | Phone Health workouts scored through the shared scorer; multi-skill derived awards and the D6 workout summary on the wire | Off |
| 4 | `in-activity-identity` | Cross-source linking, "Same activity?" candidates, audited revisions (D4, D5) | Off |
| 5 | `sh-activity-receipts` | Explained receipts on phone and Watch, v6 becomes current, the 19 September correction, flag on | On |

Stages 2 and 3 stay off until stage 4 exists, because before linking, a row logged in both apps would pay twice. Each later stage gets its own plan written against the code as it then stands.

## File structure

- Create `Sources/IronroadCore/ActivityScoring.swift`: the public types (`ActivityType`, `ActivitySource`, `ActivityEvidence`, `ActivityScoreMethod`, `ActivityScore`) and `ActivityScoring.score(_:version:)`.
- Create `Sources/IronroadCore/ActivityScoringRules.swift`: `ActivityScoring.Rules`, `ActivityScoring.Entry`, `ActivityScoring.SkillRule`, the registry, and `Rules.v6`.
- Create `Sources/IronroadCore/ActivityScoreCopy.swift`: the enumerable explanation copy.
- Modify `Sources/IronroadCore/ScoringVersion.swift`: add the `activity` field and `v6`, register it.
- Modify `Sources/IronroadCore/DisplayCopyRegistry.swift:150-152`: register `ActivityScoreCopy` in the `ingest` context.
- Create `Tests/IronroadCoreTests/ActivityScoringTests.swift`, `Tests/IronroadCoreTests/ScoringVersionV6Tests.swift`.
- Modify `Tests/IronroadCoreTests/DisplayCopyRegistryTests.swift`: add the copy-enumeration test.
- Create `Tests/IronroadCalibrationTests/ActivityScoringMatchesSignOffTests.swift`.

---

### Task 1: Explanation copy, registered for review

**Files:**
- Create: `Sources/IronroadCore/ActivityScoreCopy.swift`
- Modify: `Sources/IronroadCore/DisplayCopyRegistry.swift:150-152`
- Test: `Tests/IronroadCoreTests/DisplayCopyRegistryTests.swift`

**Interfaces:**
- Produces: `public enum ActivityScoreCopy: String, Sendable, Equatable, CaseIterable` with `public var message: String`. Cases used by Task 3: `scoredFromDistance`, `scoredFromPower`, `scoredFromHeartRate`, `estimatedFromDuration`, `scoredFromFlexibilityMinutes`, `noDurationRecorded`, `noEvidenceRecorded`, `invalidMeasurement`, `zeroActiveTime`, `distanceWithoutActiveTime`, `activeLongerThanElapsed`, `invalidHeartRateReference`, `heartRateUnscoreable`.

- [ ] **Step 1: Write the failing test** — append to `Tests/IronroadCoreTests/DisplayCopyRegistryTests.swift`, inside the existing suite, after `ingestCopyIsEnumerated`:

```swift
    @Test("Every ActivityScoreCopy case appears in the ingest context")
    func activityScoreCopyIsEnumerated() {
        let ingestStrings = Set(
            DisplayCopyRegistry.allDisplayStrings()
                .filter { $0.context == "ingest" }
                .map(\.text)
        )
        #expect(!ActivityScoreCopy.allCases.isEmpty)
        for copy in ActivityScoreCopy.allCases {
            #expect(
                ingestStrings.contains(copy.message),
                "\(copy) (\"\(copy.message)\") is missing from the ingest context"
            )
        }
    }
```

- [ ] **Step 2: Run it to confirm it fails**

Run: `./scripts/test.sh --cache-path "/Volumes/2TB SSD_Storage/MacOffload/Development/Cache/swiftpm" --filter DisplayCopyRegistryTests`
Expected: compile failure, `cannot find 'ActivityScoreCopy' in scope`.

- [ ] **Step 3: Create `Sources/IronroadCore/ActivityScoreCopy.swift`**

```swift
import Foundation

/// Every sentence the activity scorer can give as the reason for an award,
/// shown on the workout receipt. Gathered into one enumerable type, like
/// `IngestCopy`, so `DisplayCopyRegistry`'s "ingest" context scans every one
/// and `DisplayCopyPolicy` holds them to the app's speech rules. Figures such
/// as the speed factor travel beside the explanation in `ActivityScore`,
/// never interpolated into it, so each message stays a fixed string.
public enum ActivityScoreCopy: String, Sendable, Equatable, CaseIterable {
    case scoredFromDistance
    case scoredFromPower
    case scoredFromHeartRate
    case estimatedFromDuration
    case scoredFromFlexibilityMinutes
    case noDurationRecorded
    case noEvidenceRecorded
    case invalidMeasurement
    case zeroActiveTime
    case distanceWithoutActiveTime
    case activeLongerThanElapsed
    case invalidHeartRateReference
    case heartRateUnscoreable

    public var message: String {
        switch self {
        case .scoredFromDistance:
            "Scored from distance and time against this activity's reference pace."
        case .scoredFromPower:
            "Scored from recorded power against this activity's reference pace."
        case .scoredFromHeartRate:
            "No distance or power was recorded, so this was scored from heart rate."
        case .estimatedFromDuration:
            "Estimated from duration, at half the rate a measured session earns."
        case .scoredFromFlexibilityMinutes:
            "Scored from minutes practised, on the daily Flexibility curve."
        case .noDurationRecorded:
            "No duration was recorded, so this session could not be scored."
        case .noEvidenceRecorded:
            "No distance, power, heart rate or duration was recorded, so this session could not be scored."
        case .invalidMeasurement:
            "A measurement was negative or unreadable, so this session was not scored."
        case .zeroActiveTime:
            "The active time was recorded as zero, so this session was not scored."
        case .distanceWithoutActiveTime:
            "Distance was recorded without an active time, so this session was not scored."
        case .activeLongerThanElapsed:
            "The active time was longer than the whole session, so this session was not scored."
        case .invalidHeartRateReference:
            "The heart-rate reference was unreadable, so this session was not scored."
        case .heartRateUnscoreable:
            "The heart-rate readings could not be scored, so this session was not scored."
        }
    }
}
```

- [ ] **Step 4: Register it** — in `Sources/IronroadCore/DisplayCopyRegistry.swift`, replace

```swift
        registerLocked(context: "ingest") {
            IngestCopy.allCases.map(\.message)
        }
```

with

```swift
        registerLocked(context: "ingest") {
            IngestCopy.allCases.map(\.message) + ActivityScoreCopy.allCases.map(\.message)
        }
```

- [ ] **Step 5: Run the copy tests**

Run: `./scripts/test.sh --cache-path "/Volumes/2TB SSD_Storage/MacOffload/Development/Cache/swiftpm" --filter DisplayCopyRegistryTests`
Expected: PASS, including `everyRegisteredStringPasses` (the speech-rule check). If the policy rejects a message, reword that message; do not weaken the policy.

- [ ] **Step 6: Commit**

```bash
git add Sources/IronroadCore/ActivityScoreCopy.swift Sources/IronroadCore/DisplayCopyRegistry.swift Tests/IronroadCoreTests/DisplayCopyRegistryTests.swift
git commit -m "core: activity-score explanation copy, registered for the speech rules"
```

---

### Task 2: Activity types, rules and scoring version 6

**Files:**
- Create: `Sources/IronroadCore/ActivityScoring.swift` (types only in this task)
- Create: `Sources/IronroadCore/ActivityScoringRules.swift`
- Modify: `Sources/IronroadCore/ScoringVersion.swift`
- Test: `Tests/IronroadCoreTests/ScoringVersionV6Tests.swift`

**Interfaces:**
- Consumes: `CardioXP.Constants`, `CardioXP.pointsPerMinute(atIntensityPercent:constants:)`, `Skill`.
- Produces:
  - `public enum ActivityType: String, Sendable, Codable, CaseIterable` — `rowing, running, walking, hiking, swimming, cycling, elliptical, stairClimbing, intervals, crossTraining, mixedCardio, jumpRope, tennis, badminton, golf, pilates, yoga`.
  - `public enum ActivitySource: String, Sendable, Codable, CaseIterable` — `hevy, health`.
  - `public enum ActivityScoring` (namespace) with nested `SkillRule`, `Entry`, `Rules`, and `Rules.v6`.
  - `Entry.referenceMinuteXP(cardio: CardioXP.Constants, assumedMaximalMET: Double) -> Double?` and `Entry.referenceMinuteXPForPower(cardio:assumedMaximalMET:) -> Double?`.
  - `ScoringVersion.activity: ActivityScoring.Rules?` and `ScoringVersion.v6`.

- [ ] **Step 1: Write the failing test** — create `Tests/IronroadCoreTests/ScoringVersionV6Tests.swift`:

```swift
import Foundation
import Testing
@testable import IronroadCore

@Suite("Scoring version 6 carries the activity rules")
struct ScoringVersionV6Tests {

    @Test func v6IsRegisteredButNotCurrent() {
        #expect(ScoringVersion.supported(id: 6) == .v6)
        #expect(ScoringVersion.current == .v5)
    }

    @Test func v6IsV5PlusActivityRules() {
        let v5 = ScoringVersion.v5
        let v6 = ScoringVersion.v6
        #expect(v6.id == 6)
        #expect(v6.lifting == v5.lifting)
        #expect(v6.levelMultiplierCoefficient == v5.levelMultiplierCoefficient)
        #expect(v6.strengthExponent == v5.strengthExponent)
        #expect(v6.skillsTakingLevelMultiplier == v5.skillsTakingLevelMultiplier)
        #expect(v6.muscleMemory == v5.muscleMemory)
        #expect(v6.decay == v5.decay)
        #expect(v6.cardio == v5.cardio)
        #expect(v6.activity == .v6)
    }

    @Test func earlierVersionsHaveNoActivityRules() {
        for version in [ScoringVersion.v1, .v2, .v3, .v4, .v5] {
            #expect(version.activity == nil, "v\(version.id) must stay frozen")
        }
    }

    @Test func everyActivityOutsideFlexibilityHasARegistryEntry() {
        let rules = ActivityScoring.Rules.v6
        for activity in ActivityType.allCases where activity != .pilates && activity != .yoga {
            #expect(rules.registry[activity] != nil, "\(activity) has no v6 entry")
        }
    }

    /// The signed-off "How a reference minute is priced" table.
    @Test func referenceMinutesArePricedByIntensity() throws {
        let rules = ActivityScoring.Rules.v6
        let cardio = ScoringVersion.v6.cardio
        func rate(_ activity: ActivityType) throws -> Double {
            try #require(rules.registry[activity]?.referenceMinuteXP(cardio: cardio, assumedMaximalMET: rules.assumedMaximalMET))
        }
        #expect(try rate(.rowing) == 140)
        #expect(try rate(.running) == 210)
        #expect(try rate(.walking) == 70)
        #expect(try rate(.hiking) == 70)
        #expect(try rate(.swimming) == 140)
        #expect(try rate(.cycling) == 210)
        let cyclingPower = try #require(
            rules.registry[.cycling]?.referenceMinuteXPForPower(cardio: cardio, assumedMaximalMET: rules.assumedMaximalMET)
        )
        #expect(cyclingPower == 140)
    }

    @Test func rowingReferencePowerIsConcept2AtTwoThirty() throws {
        let watts = try #require(ActivityScoring.Rules.v6.registry[.rowing]?.referenceWatts)
        #expect(abs(watts - 103.7037) < 0.001)
    }
}
```

- [ ] **Step 2: Run it to confirm it fails**

Run: `./scripts/test.sh --cache-path "/Volumes/2TB SSD_Storage/MacOffload/Development/Cache/swiftpm" --filter ScoringVersionV6Tests`
Expected: compile failure, `type 'ScoringVersion' has no member 'v6'`.

- [ ] **Step 3: Create `Sources/IronroadCore/ActivityScoring.swift`** with the shared types (the `score` function arrives in Task 3):

```swift
import Foundation

/// The kind of activity, whichever app recorded it. Hevy templates and
/// HealthKit activity types both map into this one vocabulary at their own
/// boundary; an activity neither maps is reported by that adapter as not
/// scored, so the scorer only ever sees types it has rules for.
public enum ActivityType: String, Sendable, Codable, CaseIterable {
    case rowing, running, walking, hiking, swimming, cycling
    case elliptical, stairClimbing, intervals, crossTraining, mixedCardio, jumpRope
    case tennis, badminton, golf
    case pilates, yoga
}

/// Which app supplied the evidence. Recorded for receipts and linking only:
/// decision D1 forbids the source from changing a score.
public enum ActivitySource: String, Sendable, Codable, CaseIterable {
    case hevy, health
}

/// The rules and scorer for recorded activities (the 22 September 2026
/// decisions, signed off in `qa/calibration/activity-scoring/report.md`).
public enum ActivityScoring {}
```

- [ ] **Step 4: Create `Sources/IronroadCore/ActivityScoringRules.swift`**

```swift
import Foundation

extension ActivityScoring {

    /// Which cardio skill an activity credits (decision D3).
    public enum SkillRule: String, Sendable, Equatable {
        case alwaysEndurance
        case alwaysConditioning
        /// Conditioning up to `Rules.conditioningMaxContinuousSeconds` of
        /// scored active time, Endurance beyond it.
        case durationDependent
    }

    /// One activity's rules. Every figure's source is in
    /// `qa/calibration/activity-scoring/sources.md` and the report's
    /// proposed-constants table.
    public struct Entry: Sendable, Equatable {
        /// Nil when the activity has no distance measure.
        public let referenceSpeedMetresPerSecond: Double?
        /// Nil when the activity has no power measure.
        public let referenceWatts: Double?
        /// Compendium MET for the duration estimate.
        public let met: Double
        /// Compendium MET at the reference pace; prices the reference minute.
        public let metAtReferencePace: Double?
        /// Compendium MET at the reference power where that is a different
        /// Compendium category (cycling indoors); otherwise the pace MET.
        public let metAtReferencePower: Double?
        public let skillRule: SkillRule
        /// Running only (decision 17): the cardio skill the rule did not
        /// choose still receives `Rules.muscleShare`.
        public let creditsOppositeCardioSkill: Bool
        /// Decision 17's muscle groups, each paid `Rules.muscleShare`.
        public let muscles: Set<Skill>

        public init(
            referenceSpeedMetresPerSecond: Double? = nil,
            referenceWatts: Double? = nil,
            met: Double,
            metAtReferencePace: Double? = nil,
            metAtReferencePower: Double? = nil,
            skillRule: SkillRule,
            creditsOppositeCardioSkill: Bool = false,
            muscles: Set<Skill> = []
        ) {
            self.referenceSpeedMetresPerSecond = referenceSpeedMetresPerSecond
            self.referenceWatts = referenceWatts
            self.met = met
            self.metAtReferencePace = metAtReferencePace
            self.metAtReferencePower = metAtReferencePower
            self.skillRule = skillRule
            self.creditsOppositeCardioSkill = creditsOppositeCardioSkill
            self.muscles = muscles
        }

        /// What a minute at the reference pace pays: the heart-rate path's
        /// points at this activity's intensity × its points rate, so the
        /// performance and heart-rate methods agree at the reference and
        /// decision 39's balance with lifting holds.
        public func referenceMinuteXP(cardio: CardioXP.Constants, assumedMaximalMET: Double) -> Double? {
            Self.minuteXP(met: metAtReferencePace, cardio: cardio, assumedMaximalMET: assumedMaximalMET)
        }

        public func referenceMinuteXPForPower(cardio: CardioXP.Constants, assumedMaximalMET: Double) -> Double? {
            Self.minuteXP(met: metAtReferencePower ?? metAtReferencePace, cardio: cardio, assumedMaximalMET: assumedMaximalMET)
        }

        static func minuteXP(met: Double?, cardio: CardioXP.Constants, assumedMaximalMET: Double) -> Double? {
            guard let met else { return nil }
            return CardioXP.pointsPerMinute(
                atIntensityPercent: reservePercent(met: met, assumedMaximalMET: assumedMaximalMET),
                constants: cardio
            ) * cardio.mepScale
        }

        /// ACSM: percent of heart-rate reserve ≈ percent of VO2 reserve,
        /// `(MET − 1) ÷ (maximal MET − 1)`, clamped to 0–100.
        static func reservePercent(met: Double, assumedMaximalMET: Double) -> Double {
            min(max((met - 1) / (assumedMaximalMET - 1) * 100, 0), 100)
        }
    }

    public struct Rules: Sendable, Equatable {
        public let speedFactorFloor: Double
        public let speedFactorCap: Double
        public let durationEstimateDiscount: Double
        /// Assumption, accepted at sign-off (FRIEND registry brackets 8–14).
        public let assumedMaximalMET: Double
        public let conditioningMaxContinuousSeconds: Double
        public let flexibilityXPPerMinute: Double
        public let flexibilityFullMinutesPerDay: Double
        public let flexibilityHalfMinutesPerDay: Double
        public let pilatesCoreShare: Double
        public let muscleShare: Double
        public let registry: [ActivityType: Entry]

        /// The rules Ollie signed off on 22 September 2026.
        public static let v6 = Rules(
            speedFactorFloor: 0.4,
            speedFactorCap: 1.5,
            durationEstimateDiscount: 0.5,
            assumedMaximalMET: 10,
            conditioningMaxContinuousSeconds: 600,
            flexibilityXPPerMinute: 68,
            flexibilityFullMinutesPerDay: 60,
            flexibilityHalfMinutesPerDay: 30,
            pilatesCoreShare: 0.5,
            muscleShare: 0.33,
            registry: [
                // Concept2's published formula at 2:30/500 m: 2.80 ÷ (s/m)³.
                .rowing: Entry(
                    referenceSpeedMetresPerSecond: 500.0 / 150.0,
                    referenceWatts: 2.80 / pow(150.0 / 500.0, 3),
                    met: 7.5, metAtReferencePace: 7.5,
                    skillRule: .durationDependent,
                    muscles: [.back, .hamstrings, .core]
                ),
                .running: Entry(
                    referenceSpeedMetresPerSecond: 1000.0 / 360.0,
                    met: 9.3, metAtReferencePace: 9.3,
                    skillRule: .durationDependent,
                    creditsOppositeCardioSkill: true,
                    muscles: [.calves, .quads, .hamstrings]
                ),
                .walking: Entry(
                    referenceSpeedMetresPerSecond: 5.6 * 1000 / 3600,
                    met: 4.8, metAtReferencePace: 4.8,
                    skillRule: .alwaysEndurance,
                    muscles: [.calves, .quads, .glutes]
                ),
                .hiking: Entry(
                    referenceSpeedMetresPerSecond: 5.0 * 1000 / 3600,
                    met: 6.0, metAtReferencePace: 6.0,
                    skillRule: .alwaysEndurance,
                    muscles: [.calves, .quads, .glutes]
                ),
                .swimming: Entry(
                    referenceSpeedMetresPerSecond: 100.0 / 120.0,
                    met: 8.0, metAtReferencePace: 8.0,
                    skillRule: .durationDependent,
                    muscles: [.back, .shoulders, .core]
                ),
                .cycling: Entry(
                    referenceSpeedMetresPerSecond: 25.0 * 1000 / 3600,
                    referenceWatts: 150,
                    met: 8.0, metAtReferencePace: 10.0, metAtReferencePower: 8.0,
                    skillRule: .durationDependent,
                    muscles: [.quads, .glutes]
                ),
                .elliptical: Entry(met: 5.0, skillRule: .durationDependent),
                .stairClimbing: Entry(met: 9.3, skillRule: .durationDependent),
                .intervals: Entry(met: 7.0, skillRule: .alwaysConditioning),
                // Assumption, accepted at sign-off: no 2024 Compendium figure.
                .crossTraining: Entry(met: 5.0, skillRule: .durationDependent),
                // Assumption, accepted at sign-off: no 2024 Compendium figure.
                .mixedCardio: Entry(met: 5.0, skillRule: .durationDependent),
                .jumpRope: Entry(met: 11.0, skillRule: .durationDependent),
                .tennis: Entry(met: 8.0, skillRule: .alwaysConditioning),
                .badminton: Entry(met: 5.5, skillRule: .alwaysConditioning),
                .golf: Entry(met: 4.3, skillRule: .alwaysConditioning),
            ]
        )
    }
}
```

- [ ] **Step 5: Add the field and v6 to `Sources/IronroadCore/ScoringVersion.swift`**

  Add after the `cardio` property (near line 28):

```swift
    /// The recorded-activity rules (`ActivityScoring`). Nil for v1–v5,
    /// which predate them; activity evidence is only scored under a version
    /// that carries them.
    public let activity: ActivityScoring.Rules?
```

  Add `activity: ActivityScoring.Rules? = nil` as the last init parameter and `self.activity = activity` in the init body, leaving every existing call site untouched.

  Add after `v5`:

```swift
    /// v5 plus the recorded-activity rules Ollie signed off on
    /// 22 September 2026 (`qa/calibration/activity-scoring/report.md`).
    /// Registered so the server accepts it before any client stamps it;
    /// `current` moves to v6 only when the activity rollout is switched on.
    public static let v6 = ScoringVersion(
        id: 6, lifting: v5.lifting, levelMultiplierCoefficient: v5.levelMultiplierCoefficient,
        strengthExponent: v5.strengthExponent, skillsTakingLevelMultiplier: v5.skillsTakingLevelMultiplier,
        muscleMemory: v5.muscleMemory, decay: v5.decay, cardio: v5.cardio,
        activity: .v6
    )
```

  Add `v6.id: v6` to `registry`. Leave `current` returning `v5`.

- [ ] **Step 6: Run the version tests**

Run: `./scripts/test.sh --cache-path "/Volumes/2TB SSD_Storage/MacOffload/Development/Cache/swiftpm" --filter ScoringVersionV6Tests`
Expected: PASS (6 tests).

- [ ] **Step 7: Run the full suite** (the existing `current == .v5` pin and every `supported(id:)` caller must be unaffected)

Run: `./scripts/test.sh --cache-path "/Volumes/2TB SSD_Storage/MacOffload/Development/Cache/swiftpm"`
Expected: all pass.

- [ ] **Step 8: Commit**

```bash
git add Sources/IronroadCore/ActivityScoring.swift Sources/IronroadCore/ActivityScoringRules.swift Sources/IronroadCore/ScoringVersion.swift Tests/IronroadCoreTests/ScoringVersionV6Tests.swift
git commit -m "core: activity rules and scoring version 6, registered but not current"
```

---

### Task 3: The scorer

**Files:**
- Modify: `Sources/IronroadCore/ActivityScoring.swift`
- Test: `Tests/IronroadCoreTests/ActivityScoringTests.swift`

**Interfaces:**
- Consumes: Task 1's `ActivityScoreCopy`; Task 2's `ActivityType`, `ActivitySource`, `ActivityScoring.Rules`, `Entry`, `ScoringVersion.v6`; `CardioXP.HeartRateSegment`, `CardioXP.HeartRateReference`, `CardioXP.mepTotal(segments:reference:constants:)`.
- Produces (stage 2–5 build on these exact names):
  - `public struct ActivityEvidence: Sendable, Equatable` — `activity: ActivityType`, `source: ActivitySource`, `activeSeconds: Double?`, `elapsedSeconds: Double?`, `distanceMetres: Double?`, `averageWatts: Double?`, `heartRateSegments: [CardioXP.HeartRateSegment]?`, `heartRateReference: CardioXP.HeartRateReference?`, `flexibilityMinutesEarlierToday: Double` (default 0).
  - `public enum ActivityScoreMethod: String, Sendable, Codable, CaseIterable` — `performanceDistance, performancePower, heartRateFallback, durationEstimate, flexibilityMinutes, insufficientEvidence, invalid`.
  - `public struct ActivityScore: Sendable, Equatable` — `method`, `baseXP: Double`, `skillShares: [Skill: Double]`, `explanation: ActivityScoreCopy`, `speedFactor: Double?`.
  - `public static func ActivityScoring.score(_ evidence: ActivityEvidence, version: ScoringVersion) throws -> ActivityScore`; throws `ActivityScoring.Error.versionHasNoActivityRules(versionID: Int)` only when `version.activity` is nil.

- [ ] **Step 1: Write the failing tests** — create `Tests/IronroadCoreTests/ActivityScoringTests.swift`:

```swift
import Foundation
import Testing
@testable import IronroadCore

@Suite("Activity scoring under v6")
struct ActivityScoringTests {

    private func score(_ evidence: ActivityEvidence) throws -> ActivityScore {
        try ActivityScoring.score(evidence, version: .v6)
    }

    private func row(metres: Double, seconds: Double, source: ActivitySource = .hevy) -> ActivityEvidence {
        ActivityEvidence(activity: .rowing, source: source, activeSeconds: seconds, distanceMetres: metres)
    }

    // MARK: The 19 September row

    /// 1,000 m in 5:00 is exactly the 2:30/500 m reference: 5 reference
    /// minutes × 140 (rowing's MET 7.5 → 72.2 % reserve → band 3 → 4 points
    /// × 35). Conditioning takes it all (300 s ≤ 600 s); back, hamstrings
    /// and core take 0.33 each.
    @Test func nineteenSeptemberRow() throws {
        let result = try score(row(metres: 1000, seconds: 300))
        #expect(result.method == .performanceDistance)
        #expect(abs(result.baseXP - 700) < 1e-9)
        #expect(abs((result.skillShares[.conditioning] ?? 0) - 700) < 1e-9)
        for muscle in [Skill.back, .hamstrings, .core] {
            #expect(abs((result.skillShares[muscle] ?? 0) - 231) < 1e-9)
        }
        #expect(result.explanation == .scoredFromDistance)
        #expect(result.speedFactor == 1)
    }

    // MARK: Invariants from the plan

    @Test func sameDistanceFasterNeverLosesXP() throws {
        let times: [Double] = [360, 300, 240, 200, 150]
        let xp = try times.map { try score(row(metres: 1000, seconds: $0)).baseXP }
        for (slower, faster) in zip(xp, xp.dropFirst()) {
            #expect(faster >= slower)
        }
        // 200 s and 150 s are both past 1.5× the reference speed.
        #expect(abs(xp[3] - xp[4]) < 1e-9)
        #expect(abs(xp[4] - 1050) < 1e-9)
    }

    @Test func moreDistanceAtSamePaceEarnsMore() throws {
        let short = try score(row(metres: 1000, seconds: 300)).baseXP
        let long = try score(row(metres: 2000, seconds: 600)).baseXP
        #expect(abs(long - 2 * short) < 1e-9)
    }

    @Test func performanceCreditSurvivesLowerHeartRate() throws {
        let reference = CardioXP.HeartRateReference(maximumHeartRate: 190, restingHeartRate: 60)
        func withHeartRate(_ bpm: Double?) -> ActivityEvidence {
            ActivityEvidence(
                activity: .rowing, source: .health, activeSeconds: 300, distanceMetres: 1000,
                heartRateSegments: bpm.map { [CardioXP.HeartRateSegment(beatsPerMinute: $0, duration: 300)] },
                heartRateReference: bpm == nil ? nil : reference
            )
        }
        let high = try score(withHeartRate(175))
        let low = try score(withHeartRate(110))
        let none = try score(withHeartRate(nil))
        #expect(high == low)
        #expect(low == none)
        #expect(none.method == .performanceDistance)
    }

    @Test func equalEvidenceAcrossSourcesScoresEqually() throws {
        #expect(try score(row(metres: 1000, seconds: 300, source: .hevy)) == score(row(metres: 1000, seconds: 300, source: .health)))
    }

    @Test func embeddedCardioUsesItsOwnEvidence() throws {
        let alone = row(metres: 1000, seconds: 300)
        var inside = alone
        inside.elapsedSeconds = 90 * 60
        #expect(try score(alone) == score(inside))
    }

    @Test func walkingEarnsLessThanRunningOverTheSameDistance() throws {
        let walk = try score(ActivityEvidence(activity: .walking, source: .health, activeSeconds: 5000 / (5.6 / 3.6), distanceMetres: 5000))
        let run = try score(ActivityEvidence(activity: .running, source: .health, activeSeconds: 1800, distanceMetres: 5000))
        #expect(walk.baseXP < run.baseXP)
        #expect(abs(run.baseXP - 6300) < 1e-6)
    }

    @Test func powerPathMatchesPaceAtTheReference() throws {
        let ride = try score(ActivityEvidence(activity: .cycling, source: .health, activeSeconds: 2400, averageWatts: 150))
        #expect(ride.method == .performancePower)
        #expect(abs(ride.baseXP - 5600) < 1e-6)
    }

    // MARK: Validation

    @Test func invalidRecordsNeverScore() throws {
        let cases: [(ActivityEvidence, ActivityScoreCopy)] = [
            (ActivityEvidence(activity: .rowing, source: .hevy, activeSeconds: 300, distanceMetres: -1), .invalidMeasurement),
            (ActivityEvidence(activity: .rowing, source: .hevy, activeSeconds: .nan, distanceMetres: 1000), .invalidMeasurement),
            (ActivityEvidence(activity: .rowing, source: .hevy, activeSeconds: 0, distanceMetres: 1000), .zeroActiveTime),
            (ActivityEvidence(activity: .rowing, source: .hevy, distanceMetres: 1000), .distanceWithoutActiveTime),
            (ActivityEvidence(activity: .rowing, source: .hevy, activeSeconds: 600, elapsedSeconds: 300, distanceMetres: 1000), .activeLongerThanElapsed),
        ]
        for (evidence, reason) in cases {
            let result = try score(evidence)
            #expect(result.method == .invalid)
            #expect(result.baseXP == 0)
            #expect(result.skillShares.isEmpty)
            #expect(result.explanation == reason)
        }
    }

    @Test func versionWithoutActivityRulesThrows() {
        #expect(throws: ActivityScoring.Error.versionHasNoActivityRules(versionID: 5)) {
            try ActivityScoring.score(row(metres: 1000, seconds: 300), version: .v5)
        }
    }

    // MARK: Duration estimate and heart rate

    @Test func durationOnlyHasAnExplicitPolicy() throws {
        // MET 8.0 → band 3 → 4 points × 35 × 60 minutes × 0.5 = 4,200.
        let tennis = try score(ActivityEvidence(activity: .tennis, source: .health, elapsedSeconds: 3600))
        #expect(tennis.method == .durationEstimate)
        #expect(abs(tennis.baseXP - 4200) < 1e-9)
        #expect(tennis.skillShares == [.conditioning: 4200])
        #expect(tennis.explanation == .estimatedFromDuration)

        let nothing = try score(ActivityEvidence(activity: .tennis, source: .health))
        #expect(nothing.method == .insufficientEvidence)
        #expect(nothing.explanation == .noEvidenceRecorded)
    }

    @Test func heartRateScoresOnlyWithoutPerformance() throws {
        // 150 bpm, max 190, rest 60 → 69.2 % reserve → band 2 → 3 points × 35 × 60.
        let tennis = try score(ActivityEvidence(
            activity: .tennis, source: .health, activeSeconds: 3600,
            heartRateSegments: [CardioXP.HeartRateSegment(beatsPerMinute: 150, duration: 3600)],
            heartRateReference: CardioXP.HeartRateReference(maximumHeartRate: 190, restingHeartRate: 60)
        ))
        #expect(tennis.method == .heartRateFallback)
        #expect(abs(tennis.baseXP - 6300) < 1e-6)
    }

    // MARK: Skill split

    @Test func conditioningBoundaryAtTenMinutes() throws {
        let tenMinutes = try score(row(metres: 2000, seconds: 600))
        let justOver = try score(row(metres: 2000, seconds: 601))
        #expect(tenMinutes.skillShares[.conditioning] != nil && tenMinutes.skillShares[.endurance] == nil)
        #expect(justOver.skillShares[.endurance] != nil && justOver.skillShares[.conditioning] == nil)
    }

    @Test func walksAndHikesAreAlwaysEndurance() throws {
        for activity in [ActivityType.walking, .hiking] {
            let short = try score(ActivityEvidence(activity: activity, source: .health, activeSeconds: 120, distanceMetres: 150))
            #expect(short.skillShares[.endurance] != nil)
            #expect(short.skillShares[.conditioning] == nil)
        }
    }

    @Test func runningAlsoCreditsTheOtherCardioSkill() throws {
        let run = try score(ActivityEvidence(activity: .running, source: .health, activeSeconds: 1800, distanceMetres: 5000))
        #expect(abs((run.skillShares[.endurance] ?? 0) - 6300) < 1e-6)
        #expect(abs((run.skillShares[.conditioning] ?? 0) - 2079) < 1e-6)
    }

    // MARK: Flexibility

    @Test func flexibilityFollowsTheDailyCurve() throws {
        func yoga(_ minutes: Double, earlier: Double = 0) throws -> Double {
            try score(ActivityEvidence(
                activity: .yoga, source: .health, activeSeconds: minutes * 60,
                flexibilityMinutesEarlierToday: earlier
            )).baseXP
        }
        #expect(abs(try yoga(45) - 3060) < 1e-9)
        #expect(abs(try yoga(60) - 4080) < 1e-9)
        #expect(abs(try yoga(90) - (60 + 15) * 68) < 1e-9)
        #expect(abs(try yoga(120) - (60 + 15) * 68) < 1e-9)
        // A second 30-minute session after 45 earlier: 15 full + 15 half.
        #expect(abs(try yoga(30, earlier: 45) - (15 + 7.5) * 68) < 1e-9)
    }

    @Test func pilatesSplitsCoreAndFlexibility() throws {
        let pilates = try score(ActivityEvidence(activity: .pilates, source: .health, activeSeconds: 3600))
        #expect(pilates.skillShares == [.core: 2040, .flexibility: 2040])
    }
}
```

- [ ] **Step 2: Run them to confirm they fail**

Run: `./scripts/test.sh --cache-path "/Volumes/2TB SSD_Storage/MacOffload/Development/Cache/swiftpm" --filter ActivityScoringTests`
Expected: compile failure, `cannot find 'ActivityEvidence' in scope`.

- [ ] **Step 3: Add the evidence, result and scorer to `Sources/IronroadCore/ActivityScoring.swift`** — replace `public enum ActivityScoring {}` with:

```swift
/// Everything one recorded activity supplies, whichever app it came from.
/// Missing (`nil`) and zero are different: zero active time is invalid,
/// while no active time only rules out the performance methods.
public struct ActivityEvidence: Sendable, Equatable {
    public var activity: ActivityType
    public var source: ActivitySource
    public var activeSeconds: Double?
    public var elapsedSeconds: Double?
    public var distanceMetres: Double?
    public var averageWatts: Double?
    public var heartRateSegments: [CardioXP.HeartRateSegment]?
    public var heartRateReference: CardioXP.HeartRateReference?
    /// Flexibility minutes already credited on this local day, so a second
    /// session continues decision 8's daily curve instead of restarting it.
    public var flexibilityMinutesEarlierToday: Double

    public init(
        activity: ActivityType,
        source: ActivitySource,
        activeSeconds: Double? = nil,
        elapsedSeconds: Double? = nil,
        distanceMetres: Double? = nil,
        averageWatts: Double? = nil,
        heartRateSegments: [CardioXP.HeartRateSegment]? = nil,
        heartRateReference: CardioXP.HeartRateReference? = nil,
        flexibilityMinutesEarlierToday: Double = 0
    ) {
        self.activity = activity
        self.source = source
        self.activeSeconds = activeSeconds
        self.elapsedSeconds = elapsedSeconds
        self.distanceMetres = distanceMetres
        self.averageWatts = averageWatts
        self.heartRateSegments = heartRateSegments
        self.heartRateReference = heartRateReference
        self.flexibilityMinutesEarlierToday = flexibilityMinutesEarlierToday
    }
}

public enum ActivityScoreMethod: String, Sendable, Codable, CaseIterable {
    case performanceDistance
    case performancePower
    case heartRateFallback
    case durationEstimate
    case flexibilityMinutes
    case insufficientEvidence
    case invalid
}

/// One activity's base XP (before the level multiplier and every other
/// session modifier) and where it goes.
public struct ActivityScore: Sendable, Equatable {
    public let method: ActivityScoreMethod
    public let baseXP: Double
    public let skillShares: [Skill: Double]
    public let explanation: ActivityScoreCopy
    /// Speed ÷ reference speed after the floor and cap, on the distance path.
    public let speedFactor: Double?

    static func unscored(_ method: ActivityScoreMethod, _ explanation: ActivityScoreCopy) -> ActivityScore {
        ActivityScore(method: method, baseXP: 0, skillShares: [:], explanation: explanation, speedFactor: nil)
    }
}

/// The rules and scorer for recorded activities (the 22 September 2026
/// decisions, signed off in `qa/calibration/activity-scoring/report.md`).
public enum ActivityScoring {

    public enum Error: Swift.Error, Sendable, Equatable {
        /// A caller asked a pre-v6 version to score an activity; the version
        /// choice is the caller's bug, not a property of the evidence.
        case versionHasNoActivityRules(versionID: Int)
    }

    /// Scores one activity. An unscoreable record is data, returned as
    /// `.invalid` or `.insufficientEvidence` with its reason, never thrown.
    /// Order: validate; flexibility for yoga and Pilates; then distance,
    /// power, heart rate, duration estimate. The first that applies is the
    /// only one used (decision D1: never combined, never `max`).
    public static func score(_ evidence: ActivityEvidence, version: ScoringVersion) throws -> ActivityScore {
        guard let rules = version.activity else {
            throw Error.versionHasNoActivityRules(versionID: version.id)
        }
        if let reason = invalidityReason(for: evidence) {
            return .unscored(.invalid, reason)
        }
        if evidence.activity == .yoga || evidence.activity == .pilates {
            return scoreFlexibility(evidence, rules: rules)
        }
        // Every non-flexibility ActivityType has an entry; ScoringVersionV6Tests pins it.
        guard let entry = rules.registry[evidence.activity] else {
            return .unscored(.insufficientEvidence, .noEvidenceRecorded)
        }
        let cardio = version.cardio

        if let referenceSpeed = entry.referenceSpeedMetresPerSecond,
           let distance = evidence.distanceMetres,
           let active = evidence.activeSeconds,
           let rate = entry.referenceMinuteXP(cardio: cardio, assumedMaximalMET: rules.assumedMaximalMET) {
            let factor = clamp(distance / active / referenceSpeed, rules.speedFactorFloor, rules.speedFactorCap)
            let baseXP = rate * (distance / referenceSpeed / 60) * factor
            return ActivityScore(
                method: .performanceDistance, baseXP: baseXP,
                skillShares: shares(baseXP, entry: entry, activeSeconds: active, rules: rules),
                explanation: .scoredFromDistance, speedFactor: factor
            )
        }

        // Power grows with roughly the cube of speed on an erg or a bike, so
        // the cube root turns a power ratio into the pace path's speed factor.
        if let referenceWatts = entry.referenceWatts,
           let watts = evidence.averageWatts,
           let active = evidence.activeSeconds,
           let rate = entry.referenceMinuteXPForPower(cardio: cardio, assumedMaximalMET: rules.assumedMaximalMET) {
            let factor = clamp(pow(watts / referenceWatts, 1.0 / 3.0), rules.speedFactorFloor, rules.speedFactorCap)
            let baseXP = rate * (active / 60) * factor * factor
            return ActivityScore(
                method: .performancePower, baseXP: baseXP,
                skillShares: shares(baseXP, entry: entry, activeSeconds: active, rules: rules),
                explanation: .scoredFromPower, speedFactor: nil
            )
        }

        if let segments = evidence.heartRateSegments, !segments.isEmpty,
           let reference = evidence.heartRateReference {
            guard let points = try? CardioXP.mepTotal(segments: segments, reference: reference, constants: cardio) else {
                return .unscored(.invalid, .heartRateUnscoreable)
            }
            let baseXP = points * cardio.mepScale
            let seconds = segments.reduce(0) { $0 + $1.duration }
            return ActivityScore(
                method: .heartRateFallback, baseXP: baseXP,
                skillShares: shares(baseXP, entry: entry, activeSeconds: seconds, rules: rules),
                explanation: .scoredFromHeartRate, speedFactor: nil
            )
        }

        // Compendium intensities already average an activity's normal
        // pauses, so elapsed time counts whole (Ollie, 22 September 2026).
        if let seconds = evidence.activeSeconds ?? evidence.elapsedSeconds,
           let perMinute = Entry.minuteXP(met: entry.met, cardio: cardio, assumedMaximalMET: rules.assumedMaximalMET) {
            let baseXP = perMinute * (seconds / 60) * rules.durationEstimateDiscount
            return ActivityScore(
                method: .durationEstimate, baseXP: baseXP,
                skillShares: shares(baseXP, entry: entry, activeSeconds: seconds, rules: rules),
                explanation: .estimatedFromDuration, speedFactor: nil
            )
        }

        return .unscored(.insufficientEvidence, .noEvidenceRecorded)
    }

    // MARK: - Validation

    private static func invalidityReason(for evidence: ActivityEvidence) -> ActivityScoreCopy? {
        let measurements = [
            evidence.activeSeconds, evidence.elapsedSeconds, evidence.distanceMetres,
            evidence.averageWatts, evidence.flexibilityMinutesEarlierToday,
        ]
        if measurements.contains(where: { $0.map { !$0.isFinite || $0 < 0 } ?? false }) {
            return .invalidMeasurement
        }
        if let reference = evidence.heartRateReference {
            if !reference.maximumHeartRate.isFinite || reference.maximumHeartRate <= 0 {
                return .invalidHeartRateReference
            }
            if let resting = reference.restingHeartRate, !resting.isFinite || resting < 0 {
                return .invalidHeartRateReference
            }
        }
        if let segments = evidence.heartRateSegments,
           segments.contains(where: {
               !$0.beatsPerMinute.isFinite || $0.beatsPerMinute < 0 || !$0.duration.isFinite || $0.duration < 0
           }) {
            return .invalidMeasurement
        }
        if evidence.activeSeconds == 0 {
            return .zeroActiveTime
        }
        if let distance = evidence.distanceMetres, distance > 0, evidence.activeSeconds == nil {
            return .distanceWithoutActiveTime
        }
        if let active = evidence.activeSeconds, let elapsed = evidence.elapsedSeconds, active > elapsed {
            return .activeLongerThanElapsed
        }
        return nil
    }

    // MARK: - Flexibility

    /// Decision 8's daily curve at the Flexibility rate: the day's first 60
    /// minutes in full, the next 30 at half, nothing after. A session is
    /// credited the curve's growth from the minutes already credited today.
    private static func scoreFlexibility(_ evidence: ActivityEvidence, rules: Rules) -> ActivityScore {
        guard let seconds = evidence.activeSeconds ?? evidence.elapsedSeconds else {
            return .unscored(.insufficientEvidence, .noDurationRecorded)
        }
        func credited(_ minutes: Double) -> Double {
            min(minutes, rules.flexibilityFullMinutesPerDay)
                + 0.5 * min(max(minutes - rules.flexibilityFullMinutesPerDay, 0), rules.flexibilityHalfMinutesPerDay)
        }
        let before = evidence.flexibilityMinutesEarlierToday
        let baseXP = (credited(before + seconds / 60) - credited(before)) * rules.flexibilityXPPerMinute
        let skillShares: [Skill: Double] = evidence.activity == .pilates
            ? [.core: baseXP * rules.pilatesCoreShare, .flexibility: baseXP * (1 - rules.pilatesCoreShare)]
            : [.flexibility: baseXP]
        return ActivityScore(
            method: .flexibilityMinutes, baseXP: baseXP, skillShares: skillShares,
            explanation: .scoredFromFlexibilityMinutes, speedFactor: nil
        )
    }

    // MARK: - Skill split

    /// Decision D3's cardio skill takes all of the base XP; decision 17's
    /// muscles, and running's other cardio skill, take `muscleShare` each.
    private static func shares(_ baseXP: Double, entry: Entry, activeSeconds: Double, rules: Rules) -> [Skill: Double] {
        let chosen: Skill = switch entry.skillRule {
        case .alwaysEndurance: .endurance
        case .alwaysConditioning: .conditioning
        case .durationDependent: activeSeconds <= rules.conditioningMaxContinuousSeconds ? .conditioning : .endurance
        }
        var result: [Skill: Double] = [chosen: baseXP]
        if entry.creditsOppositeCardioSkill {
            result[chosen == .endurance ? .conditioning : .endurance, default: 0] += baseXP * rules.muscleShare
        }
        for muscle in entry.muscles {
            result[muscle, default: 0] += baseXP * rules.muscleShare
        }
        return result
    }

    private static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
        min(max(value, low), high)
    }
}
```

  Note: `ActivityScore.init` is the memberwise initialiser, internal to Core; later stages construct scores only through `score(_:version:)`.

- [ ] **Step 4: Run the scorer tests**

Run: `./scripts/test.sh --cache-path "/Volumes/2TB SSD_Storage/MacOffload/Development/Cache/swiftpm" --filter ActivityScoringTests`
Expected: PASS (17 tests).

- [ ] **Step 5: Commit**

```bash
git add Sources/IronroadCore/ActivityScoring.swift Tests/IronroadCoreTests/ActivityScoringTests.swift
git commit -m "core: shared activity scorer built to the signed-off rules"
```

---

### Task 4: Prove Core ships exactly what was signed off

**Files:**
- Create: `Tests/IronroadCalibrationTests/ActivityScoringMatchesSignOffTests.swift`

**Interfaces:**
- Consumes: `ActivityScoring.score(_:version:)` with `.v6` (Task 3); `ActivityCandidate.score(_:constants:)` with `ActivityCandidate.Constants.candidate` and `ActivityCandidate.Evidence` / `ActivityType` / `Method` (existing, `Sources/IronroadCalibration/Activity/`).

- [ ] **Step 1: Write the test** — every fixture in the signed-off report, scored by both, must agree on method, base XP and every skill share:

```swift
import Foundation
import IronroadCore
import Testing
@testable import IronroadCalibration

/// The report Ollie signed off on 22 September 2026 was produced by the
/// calibration candidate. Core's scorer is what will ship. This suite
/// fails if the two ever disagree on a fixture from that report.
@Suite("Core activity scoring matches the signed-off calibration")
struct ActivityScoringMatchesSignOffTests {

    private struct Fixture {
        let name: String
        let activity: ActivityType
        let active: Double?
        let elapsed: Double?
        let distance: Double?
        let watts: Double?
        let segments: [CardioXP.HeartRateSegment]?
        let reference: CardioXP.HeartRateReference?

        init(
            _ name: String, _ activity: ActivityType, active: Double? = nil, elapsed: Double? = nil,
            distance: Double? = nil, watts: Double? = nil,
            segments: [CardioXP.HeartRateSegment]? = nil, reference: CardioXP.HeartRateReference? = nil
        ) {
            self.name = name
            self.activity = activity
            self.active = active
            self.elapsed = elapsed
            self.distance = distance
            self.watts = watts
            self.segments = segments
            self.reference = reference
        }
    }

    private static let heartRate = [CardioXP.HeartRateSegment(beatsPerMinute: 150, duration: 3600)]
    private static let reference = CardioXP.HeartRateReference(maximumHeartRate: 190, restingHeartRate: 60)

    private static let fixtures: [Fixture] = [
        Fixture("row 1,000 m 6:00", .rowing, active: 360, distance: 1000),
        Fixture("row 1,000 m 5:00", .rowing, active: 300, distance: 1000),
        Fixture("row 1,000 m 4:00", .rowing, active: 240, distance: 1000),
        Fixture("row 1,000 m 3:20", .rowing, active: 200, distance: 1000),
        Fixture("row 1,000 m 2:30", .rowing, active: 150, distance: 1000),
        Fixture("row 2,000 m 10:00", .rowing, active: 600, distance: 2000),
        Fixture("run 5 km 30:00", .running, active: 1800, distance: 5000),
        Fixture("run 5 km 25:00", .running, active: 1500, distance: 5000),
        Fixture("swim 1 km 20:00", .swimming, active: 1200, distance: 1000),
        Fixture("swim 1 km 16:40", .swimming, active: 1000, distance: 1000),
        Fixture("walk 5 km 53:34", .walking, active: 3214, distance: 5000),
        Fixture("hike 10 km 2:00:00", .hiking, active: 7200, distance: 10000),
        Fixture("ride 40 min 150 W", .cycling, active: 2400, watts: 150),
        Fixture("ride 40 min 225 W", .cycling, active: 2400, watts: 225),
        Fixture("tennis 60 min heart rate", .tennis, active: 3600, segments: heartRate, reference: reference),
        Fixture("tennis 60 min duration only", .tennis, elapsed: 3600),
        Fixture("badminton 90 min elapsed", .badminton, elapsed: 5400),
        Fixture("golf 4 h elapsed", .golf, elapsed: 14400),
        Fixture("elliptical 45 min", .elliptical, elapsed: 2700),
        Fixture("HIIT 30 min", .intervals, elapsed: 1800),
        Fixture("yoga 45 min", .yoga, active: 2700),
        Fixture("Pilates 60 min", .pilates, active: 3600),
        Fixture("negative distance", .rowing, active: 300, distance: -1),
    ]

    private static func candidateType(_ type: ActivityType) -> ActivityCandidate.ActivityType {
        switch type {
        case .rowing: .rowing
        case .running: .running
        case .walking: .walking
        case .hiking: .hiking
        case .swimming: .swimming
        case .cycling: .cycling
        case .elliptical: .elliptical
        case .stairClimbing: .stairClimbing
        case .intervals: .intervals
        case .crossTraining: .crossTraining
        case .mixedCardio: .mixedCardio
        case .jumpRope: .jumpRope
        case .tennis: .tennis
        case .badminton: .badminton
        case .golf: .golf
        case .pilates: .pilates
        case .yoga: .yoga
        }
    }

    private static func coreMethod(_ method: ActivityCandidate.Method) -> ActivityScoreMethod? {
        switch method {
        case .performanceDistance: .performanceDistance
        case .performancePower: .performancePower
        case .heartRateFallback: .heartRateFallback
        case .durationEstimate: .durationEstimate
        case .flexibilityMinutes: .flexibilityMinutes
        case .insufficientEvidence: .insufficientEvidence
        case .invalid: .invalid
        case .unsupported: nil
        }
    }

    @Test(arguments: fixtures.indices)
    func coreMatchesCandidate(index: Int) throws {
        let fixture = Self.fixtures[index]
        let core = try ActivityScoring.score(
            ActivityEvidence(
                activity: fixture.activity, source: .health,
                activeSeconds: fixture.active, elapsedSeconds: fixture.elapsed,
                distanceMetres: fixture.distance, averageWatts: fixture.watts,
                heartRateSegments: fixture.segments, heartRateReference: fixture.reference
            ),
            version: .v6
        )
        let candidate = ActivityCandidate.score(
            ActivityCandidate.Evidence(
                activity: Self.candidateType(fixture.activity), source: .health,
                activeSeconds: fixture.active, elapsedSeconds: fixture.elapsed,
                distanceMetres: fixture.distance, averageWatts: fixture.watts,
                heartRateSegments: fixture.segments, heartRateReference: fixture.reference
            ),
            constants: .candidate
        )
        #expect(core.method == Self.coreMethod(candidate.method), "\(fixture.name): method")
        #expect(abs(core.baseXP - candidate.baseXP) < 1e-9, "\(fixture.name): \(core.baseXP) vs \(candidate.baseXP)")
        #expect(Set(core.skillShares.keys) == Set(candidate.skillShares.keys), "\(fixture.name): skills")
        for (skill, share) in candidate.skillShares {
            #expect(abs((core.skillShares[skill] ?? .nan) - share) < 1e-9, "\(fixture.name): \(skill)")
        }
    }
}
```

  Before running, check `ActivityCandidate.Evidence`'s initialiser labels in `Sources/IronroadCalibration/Activity/ActivityCandidate.swift` and adjust the call above to match them exactly. If the candidate's `Method` has cases this switch does not list, add them.

- [ ] **Step 2: Run it**

Run: `./scripts/test.sh --cache-path "/Volumes/2TB SSD_Storage/MacOffload/Development/Cache/swiftpm" --filter ActivityScoringMatchesSignOffTests`
Expected: PASS for all 23 fixtures. A failure is a real disagreement between what shipped and what was signed off: fix Core to match the candidate, never the other way round, and never widen the tolerance.

- [ ] **Step 3: Run the full suite**

Run: `./scripts/test.sh --cache-path "/Volumes/2TB SSD_Storage/MacOffload/Development/Cache/swiftpm"`
Expected: all pass.

- [ ] **Step 4: Commit**

```bash
git add Tests/IronroadCalibrationTests/ActivityScoringMatchesSignOffTests.swift
git commit -m "calibration: pin Core's activity scorer to the signed-off report"
```

---

### Task 5: Record the stage and release it

**Files:**
- Modify: `HANDOVER.md` (one short paragraph under the newest dated entries)
- Modify: `docs/roadmap/tech-tree.json` via `tools/roadmap/claim.py` only

- [ ] **Step 1: Add a handover paragraph** at the top of `HANDOVER.md`'s dated entries:

```markdown
**ACTIVITY SCORING, STAGE 1 — 2026-09-22.** `IronroadCore` now carries the
signed-off activity rules as `ActivityScoring` and scoring version 6, which
is registered but not current: nothing ingests under it until stage 5 of
`docs/superpowers/plans/2026-09-22-activity-scoring-stage1-shared-scorer.md`
switches it on. `ActivityScoringMatchesSignOffTests` fails if Core ever
drifts from `qa/calibration/activity-scoring/report.md`.
```

- [ ] **Step 2: Release the stage node**

Run: `python3 tools/roadmap/claim.py pr-activity-scorer --release branch --evidence Sources/IronroadCore/ActivityScoring.swift Tests/IronroadCalibrationTests/ActivityScoringMatchesSignOffTests.swift`
Expected: `released pr-activity-scorer -> branch`.

- [ ] **Step 3: Commit**

```bash
git add HANDOVER.md docs/roadmap
git commit -m "Roadmap: pr-activity-scorer on branch: shared scorer and v6 in Core"
```

## Self-review record

- Spec coverage: D1 (performance leads, reference pace priced by intensity, speed factor, power) — Task 2 rules and Task 3 distance/power paths; D2 (duration estimate at half, no playing-time cut, unsupported types) — Task 3 and adapter responsibility noted in `ActivityType`'s doc; D3 (skill split, decision 17 muscles, Pilates/yoga, 68 a minute on the daily curve) — Task 3; decision 5 (frozen versions) — Task 2 tests; copy rules — Task 1. D4–D6 and the correction are stages 2–5 by design.
- Type consistency: `ActivityScoring.Rules.v6`, `ScoringVersion.v6`, `Entry.referenceMinuteXP(cardio:assumedMaximalMET:)`, `ActivityScore.explanation: ActivityScoreCopy` are used identically in Tasks 2–4.
