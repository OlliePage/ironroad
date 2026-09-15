# Timed Holds Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A set on a Hevy `duration` template (plank, wall sit, dead hang and the like) earns lifting XP under a new scoring version 3, as a bodyweight set whose repetitions are its seconds divided by three; versions 1 and 2 replay exactly as today.

**Architecture:** One new optional constant on `LiftingXP.Constants` (`holdSecondsPerRepetition`, nil in v1 and v2, 3 in v3) and one shared pure function (`LiftingXP.holdRepetitions`) that both the ingest adapter (`WorkoutAdapter`) and the replay reconstruction (`SQLiteProjectionStore.readAdaptedExercises`) call. `HevyExerciseType` gains `.timed` for `"duration"` so the three distance and step types stay not-lifting. No schema change, no client change.

**Tech Stack:** Swift 6 package (`swift test` through `./scripts/test.sh`), swift-testing (`@Test`, `#expect`, `#require`), GRDB SQLite. Modules: `HevyKit` (Hevy models, adapter), `IronroadCore` (engine, versions, copy), `IronroadServer` (processor), `IronroadPersistence` (projection store).

**Spec:** `docs/superpowers/specs/2026-09-14-timed-holds-design.md`

## Global Constraints

- Work only inside `/Users/ollie/Developer/ironroad/.claude/worktrees/bodyweight-exercise-xp-bug-ca4b09` on branch `claude/bodyweight-exercise-xp-bug-ca4b09`. Never edit `/Users/ollie/Developer/ironroad` (the shared checkout). Never run `git stash`.
- The roadmap node `pr-timed-holds` is already claimed on this branch; do not run `claim.py` again and do not edit `docs/roadmap/`.
- Every code change follows a failing test. Run tests with `./scripts/test.sh --jobs 4 --filter '<SuiteName>'` from the worktree root; the build cache is warm.
- Copy is UK English and never an accusation. The one new message is exactly: `Missing or invalid hold time. This effort hasn’t been scored.` (curly apostrophe, as the neighbouring messages use).
- The tempo constant is exactly `3` seconds per repetition, only in `ScoringVersion.v3`. `v1` and `v2` keep `holdSecondsPerRepetition == nil`.
- `HevyExerciseType.timed` is only `"duration"`. `"distance_duration"`, `"steps_duration"`, `"floors_duration"` stay `.timeOrDistance` and stay `.notLifting`.
- Commit after every task with the trailer `Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>`.

---

### Task 1: `HevyExerciseType.timed` and its load

**Files:**
- Modify: `Sources/HevyKit/HevyExerciseType.swift` (enum cases, `init(rawValue:)`, `resolveLoad`)
- Test: `Tests/HevyKitTests/HevyExerciseTypeTests.swift`

**Interfaces:**
- Produces: `HevyExerciseType.timed` (Hevy `"duration"`); `resolveLoad(type: .timed, setWeightKilograms:configuration:)` returns `.load(bodyMass)` through the existing `positiveLoad` guard.

- [ ] **Step 1: Write the failing tests**

In `Tests/HevyKitTests/HevyExerciseTypeTests.swift`, change the `"duration"` row of the `knownTypes` arguments and add a test after `timeOrDistance()`:

```swift
        ("duration", .timed),
```

```swift
    @Test("A timed hold works against body mass, whatever weight Hevy logged")
    func timedHoldLoad() {
        #expect(
            resolveLoad(type: .timed, setWeightKilograms: nil, configuration: bodyweightConfiguration)
                == .load(80)
        )
        #expect(
            resolveLoad(type: .timed, setWeightKilograms: 20, configuration: bodyweightConfiguration)
                == .load(80)
        )
        guard case .unscorable(let reason) = resolveLoad(
            type: .timed,
            setWeightKilograms: nil,
            configuration: BodyweightConfiguration(bodyMassKilograms: 0)
        ) else {
            Issue.record("A zero body mass must not score a hold")
            return
        }
        #expect(reason == IngestCopy.resolvedLoadNotPositive.message)
    }
```

Add `import IronroadCore` at the top of the test file if it is not already imported (it is needed for `IngestCopy`).

- [ ] **Step 2: Run the suite to see it fail**

Run: `./scripts/test.sh --jobs 4 --filter 'HevyExerciseTypeTests'`
Expected: compile error, `type 'HevyExerciseType' has no member 'timed'`.

- [ ] **Step 3: Add the case, the mapping and the load**

In `Sources/HevyKit/HevyExerciseType.swift` replace the `timeOrDistance` case and its comment with two cases:

```swift
    /// Timed work with no distance: Hevy's `duration` templates. A hold
    /// (plank, wall sit, dead hang) scores as a bodyweight set when the
    /// scoring version sets `LiftingXP.Constants.holdSecondsPerRepetition`;
    /// which templates can score is decided by the muscle-group gate, so a
    /// `duration` template tagged `cardio` or `full_body` still scores
    /// nothing (`docs/superpowers/specs/2026-09-14-timed-holds-design.md`).
    case timed
    /// Distance, step or floor work. Cardio's, from Health; never lifting XP.
    case timeOrDistance
```

In `init(rawValue:)` replace the four-string case with:

```swift
        case "duration":
            self = .timed
        case "distance_duration", "steps_duration", "floors_duration":
            self = .timeOrDistance
```

In `resolveLoad` add, before `case .timeOrDistance:`:

```swift
    case .timed:
        // The body is the load, as for `bodyweightReps`. A weight Hevy
        // happens to carry on a timed set is not part of the hold.
        return positiveLoad(bodyMass)

```

- [ ] **Step 4: Run the suite to see it pass**

Run: `./scripts/test.sh --jobs 4 --filter 'HevyExerciseTypeTests'`
Expected: all tests pass, including the 10-case `knownTypes` table.

- [ ] **Step 5: Commit**

```bash
git add Sources/HevyKit/HevyExerciseType.swift Tests/HevyKitTests/HevyExerciseTypeTests.swift
git commit -m "HevyExerciseType: duration templates are timed holds that work against body mass

Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>"
```

---

### Task 2: The tempo constant and the repetition maths

**Files:**
- Modify: `Sources/IronroadCore/LiftingXP.swift` (`Constants`, `validate`, new static function)
- Create: `Tests/IronroadCoreTests/TimedHoldTests.swift`

**Interfaces:**
- Produces: `LiftingXP.Constants.holdSecondsPerRepetition: Double?` (init parameter, default `nil`); `LiftingXP.holdRepetitions(durationSeconds: Double?, secondsPerRepetition: Double) -> Double?`.

- [ ] **Step 1: Write the failing tests**

Create `Tests/IronroadCoreTests/TimedHoldTests.swift`:

```swift
import Foundation
import Testing

@testable import IronroadCore

/// A timed hold is a bodyweight set whose repetitions are its seconds over
/// a tempo (`docs/superpowers/specs/2026-09-14-timed-holds-design.md`).
/// The maths lives in one function so ingest and replay cannot disagree.
@Suite("Timed holds")
struct TimedHoldTests {
    private let sessionDate = Date(timeIntervalSince1970: 2_000_000_000)

    @Test("Hold seconds divide by the tempo into repetitions")
    func repetitionsFromSeconds() throws {
        #expect(LiftingXP.holdRepetitions(durationSeconds: 51, secondsPerRepetition: 3) == 17)
        let plank = try #require(LiftingXP.holdRepetitions(durationSeconds: 41, secondsPerRepetition: 3))
        #expect(abs(plank - 41.0 / 3) < 1e-12)
    }

    @Test("A missing or invalid duration scores no repetitions", arguments: [
        nil, 0.0, -5.0, Double.nan, Double.infinity
    ] as [Double?])
    func invalidDuration(seconds: Double?) {
        #expect(LiftingXP.holdRepetitions(durationSeconds: seconds, secondsPerRepetition: 3) == nil)
    }

    @Test("An invalid tempo scores no repetitions", arguments: [0.0, -3.0, Double.nan, Double.infinity])
    func invalidTempo(tempo: Double) {
        #expect(LiftingXP.holdRepetitions(durationSeconds: 40, secondsPerRepetition: tempo) == nil)
    }

    @Test("The default constants do not score holds")
    func defaultConstantsHaveNoTempo() {
        #expect(LiftingXP.Constants.default.holdSecondsPerRepetition == nil)
    }

    @Test("Constants reject a non-positive or non-finite tempo", arguments: [0.0, -1.0, Double.nan])
    func constantsRejectBadTempo(tempo: Double) {
        let constants = LiftingXP.Constants(holdSecondsPerRepetition: tempo)
        #expect(throws: LiftingXP.Error.invalidConstants) {
            try LiftingXP.calculate(exercises: [], at: sessionDate, constants: constants)
        }
    }

    @Test("A hold expressed as repetitions scores through the ordinary engine")
    func holdScoresAsBodyweightSet() throws {
        let reps = try #require(LiftingXP.holdRepetitions(durationSeconds: 51, secondsPerRepetition: 3))
        let result = try LiftingXP.calculate(
            exercises: [
                .init(
                    id: "plank",
                    sets: [.init(weightKilograms: 80, repetitions: reps, kind: .normal)],
                    attribution: [.init(skill: .core, share: 1)]
                )
            ],
            at: sessionDate
        )
        let best = 80 * (1 + reps / 30)
        let expected = reps * 100 * pow(80 / best, 2.5)
        #expect(abs((result.xpBySkill[.core] ?? 0) - expected) < 1e-9)
        #expect(abs((result.rollingBestsByExerciseID["plank"]?.peak ?? 0) - best) < 1e-9)
        #expect(result.setResults.first?.isScored == true)
    }
}
```

- [ ] **Step 2: Run the suite to see it fail**

Run: `./scripts/test.sh --jobs 4 --filter 'TimedHoldTests'`
Expected: compile error, `type 'LiftingXP' has no member 'holdRepetitions'` (and no `holdSecondsPerRepetition` parameter).

- [ ] **Step 3: Add the constant, its validation and the function**

In `Sources/IronroadCore/LiftingXP.swift`, inside `Constants`, add the stored property after `secondsPerDay`:

```swift
        /// Seconds of a timed hold that count as one repetition, so a set on
        /// a Hevy `duration` template scores as a bodyweight set. Nil means
        /// holds are not scored; `ScoringVersion.v1` and `.v2` keep nil so
        /// their stamped workouts replay unchanged, `.v3` sets 3
        /// (`docs/superpowers/specs/2026-09-14-timed-holds-design.md`).
        public var holdSecondsPerRepetition: Double?
```

Add the init parameter last, `holdSecondsPerRepetition: Double? = nil`, and assign it: `self.holdSecondsPerRepetition = holdSecondsPerRepetition`.

Add the function to `LiftingXP` after `estimatedOneRepMax`:

```swift
    /// The repetition count a timed hold scores as: its seconds divided by
    /// the version's tempo. Nil for a missing, non-finite or non-positive
    /// duration, or a tempo that is not finite and positive. `WorkoutAdapter`
    /// (ingest) and `SQLiteProjectionStore` (replay) both call this, so the
    /// two cannot disagree about a hold.
    public static func holdRepetitions(
        durationSeconds: Double?,
        secondsPerRepetition: Double
    ) -> Double? {
        guard secondsPerRepetition.isFinite, secondsPerRepetition > 0,
              let seconds = durationSeconds, seconds.isFinite, seconds > 0
        else { return nil }
        return seconds / secondsPerRepetition
    }
```

In `validate(_:)`, extend the `guard` so a set tempo must be finite and positive. Add this clause inside the existing `guard` condition list, before `else`:

```swift
              constants.holdSecondsPerRepetition.map({ $0.isFinite && $0 > 0 }) ?? true
```

- [ ] **Step 4: Run the suite to see it pass**

Run: `./scripts/test.sh --jobs 4 --filter 'TimedHoldTests|LiftingXPTests'`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add Sources/IronroadCore/LiftingXP.swift Tests/IronroadCoreTests/TimedHoldTests.swift
git commit -m "LiftingXP: an optional hold tempo and the seconds-to-repetitions maths

Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>"
```

---

### Task 3: Scoring version 3

**Files:**
- Modify: `Sources/IronroadCore/ScoringVersion.swift`
- Test: `Tests/IronroadCoreTests/ScoringVersionTests.swift`, `Tests/IronroadServerTests/ScoringWorkoutProcessorTests.swift:111`

**Interfaces:**
- Produces: `ScoringVersion.v3` (id 3, v2 plus `holdSecondsPerRepetition: 3`); `ScoringVersion.current == .v3`; `registry[3] == .v3`.

- [ ] **Step 1: Write the failing tests**

In `Tests/IronroadCoreTests/ScoringVersionTests.swift` add after `v2IsTheGrills()`:

```swift
    @Test("v3 is v2 plus a three-second hold tempo")
    func v3IsV2PlusHolds() {
        let v2 = ScoringVersion.v2
        let v3 = ScoringVersion.v3

        #expect(v3.id == 3)
        #expect(v3.lifting.holdSecondsPerRepetition == 3)
        #expect(v2.lifting.holdSecondsPerRepetition == nil)
        #expect(ScoringVersion.v1.lifting.holdSecondsPerRepetition == nil)

        var v2LiftingWithHolds = v2.lifting
        v2LiftingWithHolds.holdSecondsPerRepetition = 3
        #expect(v3.lifting == v2LiftingWithHolds)

        #expect(v3.levelMultiplierCoefficient == v2.levelMultiplierCoefficient)
        #expect(v3.strengthExponent == v2.strengthExponent)
        #expect(v3.skillsTakingLevelMultiplier == v2.skillsTakingLevelMultiplier)
        #expect(v3.muscleMemory == v2.muscleMemory)
        #expect(v3.decay == v2.decay)
        #expect(v3.cardio == v2.cardio)
    }
```

In the same file, the registry test (around line 86) gains `#expect(ScoringVersion.registry[ScoringVersion.v3.id] == ScoringVersion.v3)`, and the `current` assertion (around line 102) becomes `#expect(ScoringVersion.current == ScoringVersion.v3)`.

In `Tests/IronroadServerTests/ScoringWorkoutProcessorTests.swift` line 111, change `#expect(ScoringVersion.current == .v2)` to `#expect(ScoringVersion.current == .v3)`. The arithmetic assertion two lines below still holds: v3 has v2's base, P and strength term.

- [ ] **Step 2: Run the suites to see them fail**

Run: `./scripts/test.sh --jobs 4 --filter 'ScoringVersionTests'`
Expected: compile error, `type 'ScoringVersion' has no member 'v3'`.

- [ ] **Step 3: Register v3**

In `Sources/IronroadCore/ScoringVersion.swift` add after `v2`:

```swift
    /// Version 2 plus timed holds: a set on a Hevy `duration` template
    /// scores as a bodyweight set whose repetitions are its seconds divided
    /// by three (`docs/superpowers/specs/2026-09-14-timed-holds-design.md`).
    /// Every other constant is v2's, so a v2 workout re-scored under v3
    /// produces the same XP unless its stored input carries a hold.
    public static let v3 = ScoringVersion(
        id: 3,
        lifting: LiftingXP.Constants(workingSetScale: 250, holdSecondsPerRepetition: 3),
        levelMultiplierCoefficient: v2.levelMultiplierCoefficient,
        strengthExponent: v2.strengthExponent,
        skillsTakingLevelMultiplier: v2.skillsTakingLevelMultiplier,
        muscleMemory: v2.muscleMemory,
        decay: v2.decay,
        cardio: v2.cardio
    )
```

Change `current` to return `v3` and its comment's first sentence to: `Newly ingested workouts use v3: the approved v2 formula plus timed holds.` Keep the rest of that comment. Add `v3.id: v3` to `registry`.

- [ ] **Step 4: Run the suites to see them pass**

Run: `./scripts/test.sh --jobs 4 --filter 'ScoringVersionTests|ScoringWorkoutProcessorTests|StrengthCalibrationTests|ProjectionTests'`
Expected: all pass. If `StrengthCalibrationTests` or `ProjectionTests` fail because they iterate the registry, read the failure: they must pin `v3`'s outputs to `v2`'s where no hold is present, not be silenced.

- [ ] **Step 5: Commit**

```bash
git add Sources/IronroadCore/ScoringVersion.swift Tests/IronroadCoreTests/ScoringVersionTests.swift Tests/IronroadServerTests/ScoringWorkoutProcessorTests.swift
git commit -m "ScoringVersion: v3 scores timed holds; new workouts stamp v3

Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>"
```

---

### Task 4: The hold-time message

**Files:**
- Modify: `Sources/IronroadCore/IngestCopy.swift`
- Test: `Tests/IronroadCoreTests/DisplayCopyRegistryTests.swift` (existing `ingestCopyIsEnumerated` covers the new case through `allCases`)

**Interfaces:**
- Produces: `IngestCopy.missingOrInvalidHoldTime.message == "Missing or invalid hold time. This effort hasn’t been scored."`

- [ ] **Step 1: Write the failing test**

Add to `Tests/IronroadCoreTests/TimedHoldTests.swift`:

```swift
    @Test("A hold without a valid time has its own reason")
    func holdTimeMessage() {
        #expect(IngestCopy.missingOrInvalidHoldTime.message
            == "Missing or invalid hold time. This effort hasn’t been scored.")
        #expect(IngestCopy.allCases.contains(.missingOrInvalidHoldTime))
    }
```

- [ ] **Step 2: Run to see it fail**

Run: `./scripts/test.sh --jobs 4 --filter 'TimedHoldTests'`
Expected: compile error, `has no member 'missingOrInvalidHoldTime'`.

- [ ] **Step 3: Add the case**

In `Sources/IronroadCore/IngestCopy.swift` add `case missingOrInvalidHoldTime` directly after `case missingOrInvalidRepetitions`, and in `message` add after the `.missingOrInvalidRepetitions` return:

```swift
        case .missingOrInvalidHoldTime:
            return "Missing or invalid hold time. This effort hasn’t been scored."
```

Update the type's doc comment: after "`SQLiteWorkoutHistoryStore` all read from here now" nothing changes; add one sentence at the end of the first paragraph: `\`missingOrInvalidHoldTime\` is the timed-hold counterpart of \`missingOrInvalidRepetitions\`.`

- [ ] **Step 4: Run to see it pass**

Run: `./scripts/test.sh --jobs 4 --filter 'TimedHoldTests|DisplayCopyRegistryTests'`
Expected: all pass, including `ingestCopyIsEnumerated`.

- [ ] **Step 5: Commit**

```bash
git add Sources/IronroadCore/IngestCopy.swift Tests/IronroadCoreTests/TimedHoldTests.swift
git commit -m "IngestCopy: a reason for a hold with no valid time

Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>"
```

---

### Task 5: The adapter scores holds when the constants say so

**Files:**
- Modify: `Sources/HevyKit/WorkoutAdapter.swift` (`adapt` signature, the type gate, the per-set repetition guard)
- Test: `Tests/HevyKitTests/WorkoutAdapterTests.swift`

**Interfaces:**
- Consumes: `HevyExerciseType.timed`, `LiftingXP.holdRepetitions`, `LiftingXP.Constants.holdSecondsPerRepetition`, `IngestCopy.missingOrInvalidHoldTime`.
- Produces: `WorkoutAdapter.adapt(workout:templates:configuration:attributionConstants:lifting:)` with `lifting: LiftingXP.Constants = .default` as the last parameter.

- [ ] **Step 1: Write the failing tests**

In `Tests/HevyKitTests/WorkoutAdapterTests.swift` add two helpers below `hevySet`:

```swift
private let holdConstants = LiftingXP.Constants(holdSecondsPerRepetition: 3)

private func holdSet(_ seconds: Double?, _ type: HevySetType? = .normal) -> HevySet {
    HevySet(type: type, durationSeconds: seconds)
}
```

Replace the existing `durationExercise()` test with these six:

```swift
    @Test("A timed hold is skipped when the constants set no tempo")
    func timedHoldWithoutTempoIsSkipped() {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(title: "Plank", exerciseTemplateID: "t3", sets: [holdSet(41)])
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: ["t3": exerciseTemplate(id: "t3", type: "duration", primary: .abdominals)],
            configuration: adapterConfiguration
        )

        #expect(result.exercises.isEmpty)
        #expect(result.skipped.count == 1)
        #expect(result.skipped[0].reason == IngestCopy.timedOrMeasuredNotScored.message)
        #expect(result.skipped[0].sourceSetIndex == nil)
    }

    @Test("A timed hold scores as a bodyweight set of seconds over the tempo")
    func timedHoldScoresAsBodyweightSet() throws {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(title: "Plank", exerciseTemplateID: "t3", sets: [
                holdSet(51), holdSet(30), holdSet(31, .failure)
            ])
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: ["t3": exerciseTemplate(id: "t3", type: "duration", primary: .abdominals)],
            configuration: adapterConfiguration,
            lifting: holdConstants
        )

        #expect(result.skipped.isEmpty)
        let exercise = try #require(result.exercises.first)
        #expect(exercise.id == "t3")
        #expect(exercise.attribution == [.init(skill: .core, share: 1)])
        #expect(exercise.sets.map(\.weightKilograms) == [80, 80, 80])
        #expect(exercise.sets.map(\.kind) == [.normal, .normal, .failure])
        let reps = exercise.sets.map(\.repetitions)
        #expect(reps.count == 3)
        #expect(abs(reps[0] - 17) < 1e-12)
        #expect(abs(reps[1] - 10) < 1e-12)
        #expect(abs(reps[2] - 31.0 / 3) < 1e-12)
        #expect(result.setSourcesByExerciseID["t3"]?.map(\.sourceSetIndex) == [0, 1, 2])
    }

    @Test("A hold without a valid time is skipped with its own reason")
    func holdWithoutTimeIsSkipped() throws {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(title: "Plank", exerciseTemplateID: "t3", sets: [
                holdSet(nil), holdSet(0), holdSet(40)
            ])
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: ["t3": exerciseTemplate(id: "t3", type: "duration", primary: .abdominals)],
            configuration: adapterConfiguration,
            lifting: holdConstants
        )

        let exercise = try #require(result.exercises.first)
        #expect(exercise.sets.count == 1)
        #expect(abs(exercise.sets[0].repetitions - 40.0 / 3) < 1e-12)
        #expect(result.skipped.map(\.sourceSetIndex) == [0, 1])
        #expect(result.skipped.allSatisfy { $0.reason == IngestCopy.missingOrInvalidHoldTime.message })
        #expect(result.setSourcesByExerciseID["t3"]?.map(\.sourceSetIndex) == [2])
    }

    @Test("Distance work stays unscored under a hold tempo")
    func distanceWorkStaysUnscored() {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(title: "Running", exerciseTemplateID: "t4", sets: [
                HevySet(type: .normal, distanceMeters: 5000, durationSeconds: 1500)
            ])
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: ["t4": exerciseTemplate(id: "t4", type: "distance_duration", primary: .cardio)],
            configuration: adapterConfiguration,
            lifting: holdConstants
        )

        #expect(result.exercises.isEmpty)
        #expect(result.skipped.map(\.reason) == [IngestCopy.timedOrMeasuredNotScored.message])
    }

    @Test("An unrecognised set type on a hold stays a marked, unscored row")
    func unrecognisedHoldSetStaysMarked() throws {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(title: "Plank", exerciseTemplateID: "t3", sets: [
                holdSet(40, .unknown("tempo")), holdSet(40)
            ])
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: ["t3": exerciseTemplate(id: "t3", type: "duration", primary: .abdominals)],
            configuration: adapterConfiguration,
            lifting: holdConstants
        )

        let exercise = try #require(result.exercises.first)
        #expect(exercise.sets.count == 2)
        #expect(exercise.sets[0].kind == .unrecognised("tempo"))
        #expect(exercise.sets[0].repetitions == 0)
        #expect(exercise.sets[1].kind == .normal)
        #expect(result.skipped.isEmpty)
    }

    @Test("A hold on a template with no mapped muscle group scores nothing")
    func holdWithoutMappedMuscleScoresNothing() {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(title: "Jump Rope", exerciseTemplateID: "t5", sets: [holdSet(600)])
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: ["t5": exerciseTemplate(id: "t5", type: "duration", primary: .cardio)],
            configuration: adapterConfiguration,
            lifting: holdConstants
        )

        #expect(result.exercises.isEmpty)
        #expect(result.skipped.map(\.reason) == [IngestCopy.noMuscleGroupMapping.message])
        #expect(result.unmappedMuscleGroups == [.cardio])
    }
```

- [ ] **Step 2: Run the suite to see it fail**

Run: `./scripts/test.sh --jobs 4 --filter 'WorkoutAdapterTests'`
Expected: compile error, `extra argument 'lifting' in call`.

- [ ] **Step 3: Teach the adapter about holds**

In `Sources/HevyKit/WorkoutAdapter.swift` change the signature:

```swift
    public static func adapt(
        workout: HevyWorkout,
        templates: [String: HevyExerciseTemplate],
        configuration: BodyweightConfiguration,
        attributionConstants: MuscleGroupAttribution.Constants = .default,
        lifting: LiftingXP.Constants = .default
    ) -> AdaptedWorkout {
```

Directly after the existing `if type == .timeOrDistance { ... continue }` block add:

```swift
            // A timed hold scores only under a version that sets a tempo.
            // Earlier versions skip it exactly as they always did, so their
            // stamped workouts replay unchanged (decision 5).
            if type == .timed, lifting.holdSecondsPerRepetition == nil {
                skipped.append(SkippedExercise(
                    exerciseTitle: title,
                    templateID: templateID,
                    reason: IngestCopy.timedOrMeasuredNotScored.message,
                    sourceExerciseIndex: sourceExerciseIndex
                ))
                continue
            }
```

In the per-set loop, replace the block that begins `guard let reps = set.reps, reps.isFinite, reps > 0 else {` and ends with its `continue }` with:

```swift
                let reps: Double
                if type == .timed, let tempo = lifting.holdSecondsPerRepetition {
                    guard let held = LiftingXP.holdRepetitions(
                        durationSeconds: set.durationSeconds,
                        secondsPerRepetition: tempo
                    ) else {
                        skipped.append(SkippedExercise(
                            exerciseTitle: title,
                            templateID: templateID,
                            reason: IngestCopy.missingOrInvalidHoldTime.message,
                            sourceExerciseIndex: sourceExerciseIndex,
                            sourceSetIndex: sourceSetIndex
                        ))
                        continue
                    }
                    reps = held
                } else {
                    guard let logged = set.reps, logged.isFinite, logged > 0 else {
                        skipped.append(SkippedExercise(
                            exerciseTitle: title,
                            templateID: templateID,
                            reason: IngestCopy.missingOrInvalidRepetitions.message,
                            sourceExerciseIndex: sourceExerciseIndex,
                            sourceSetIndex: sourceSetIndex
                        ))
                        continue
                    }
                    reps = logged
                }
```

The `resolveLoad` switch that follows needs no change: `.timed` now returns body mass.

- [ ] **Step 4: Run the suite to see it pass**

Run: `./scripts/test.sh --jobs 4 --filter 'WorkoutAdapterTests|HevyExerciseTypeTests'`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add Sources/HevyKit/WorkoutAdapter.swift Tests/HevyKitTests/WorkoutAdapterTests.swift
git commit -m "WorkoutAdapter: timed holds become bodyweight sets when the version sets a tempo

Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>"
```

---

### Task 6: The processor scores holds under the stamped version

**Files:**
- Modify: `Sources/IronroadServer/ScoringWorkoutProcessor.swift` (`processSerially` around lines 623–720, `makeScoringInput` around line 917)
- Test: `Tests/IronroadServerTests/ScoringWorkoutProcessorTests.swift`

**Interfaces:**
- Consumes: `WorkoutAdapter.adapt(... lifting:)`, `ScoringVersion.v3`.
- Produces: the stamped version is resolved before adaptation; `makeScoringInput(workout:adapted:templates:modifiers:bodyMassKilograms:equipmentBoosts:version:)` keeps `.timed` exercises only when `version.lifting.holdSecondsPerRepetition != nil`.

- [ ] **Step 1: Write the failing tests**

In `Tests/IronroadServerTests/ScoringWorkoutProcessorTests.swift` add helpers below `benchWorkout`:

```swift
private func plankTemplate() -> HevyExerciseTemplate {
    HevyExerciseTemplate(
        id: "t2",
        title: "Plank",
        type: "duration",
        primaryMuscleGroup: .abdominals,
        secondaryMuscleGroups: [],
        isCustom: false
    )
}

private func plankWorkout(id: String = "w2") -> HevyWorkout {
    HevyWorkout(
        id: id,
        startTime: "2026-09-14T10:00:00Z",
        exercises: [
            HevyExercise(
                title: "Plank",
                exerciseTemplateID: "t2",
                sets: [
                    HevySet(type: .normal, durationSeconds: 51),
                    HevySet(type: .normal, durationSeconds: 30),
                    HevySet(type: .normal, durationSeconds: 31)
                ]
            )
        ]
    )
}

private func makePlankProcessor(
    store: RecordingWorkoutScoreStore,
    version: ScoringVersion = .current
) -> ScoringWorkoutProcessor {
    ScoringWorkoutProcessor(
        fetchWorkout: { _ in plankWorkout() },
        templates: StubTemplates(values: ["t2": plankTemplate()]),
        scoreStore: store,
        configuration: scoringConfiguration,
        scoringVersion: version
    )
}
```

Add two tests inside the suite:

```swift
    @Test("A timed hold scores core XP under the current version, with its duration in the drill-down")
    func timedHoldScoresCore() async throws {
        let store = RecordingWorkoutScoreStore()
        try await makePlankProcessor(store: store).process(workoutID: "w2")

        let commit = try #require(await store.commits.first)
        #expect(Set(commit.xpBySkill.keys) == [.core])
        let core = try #require(commit.xpBySkill[.core])

        // The spec's worked example: 80 kg, first session, core at level 1.
        let reps = [51.0, 30.0, 31.0].map { $0 / 3 }
        let best = 80 * (1 + reps[0] / 30)
        let p = 1 + 9 * pow(1.0 / 99, 2)
        let expected = reps.reduce(0.0) { total, r in
            let strength = sqrt((80 * (1 + r / 30)) / 80)
            return total + r * 250 * pow(80 / best, 2.5) * strength * p
        }
        #expect(abs(core - expected) < 1e-6)
        #expect(abs((commit.rollingBests["t2"]?.peak ?? 0) - best) < 1e-9)

        let sets = try #require(commit.workout?.exercises.first?.sets)
        #expect(sets.map(\.durationSeconds) == [51, 30, 31])
        #expect(sets.map(\.weightKilograms) == [nil, nil, nil])
        #expect(sets.map(\.repetitions) == [nil, nil, nil])
        #expect(sets.allSatisfy(\.isScored))
        #expect(sets.allSatisfy { $0.message == nil })
        #expect(sets[0].totalXP > sets[1].totalXP)
    }

    @Test("A timed hold scores nothing under version 2 and the set says why")
    func timedHoldUnscoredUnderV2() async throws {
        let store = RecordingWorkoutScoreStore()
        try await makePlankProcessor(store: store, version: .v2).process(workoutID: "w2")

        let commit = try #require(await store.commits.first)
        #expect(commit.xpBySkill.isEmpty)
        #expect(commit.rollingBests["t2"] == nil)
        let sets = try #require(commit.workout?.exercises.first?.sets)
        #expect(sets.count == 3)
        #expect(sets.allSatisfy { !$0.isScored })
        #expect(sets.allSatisfy { $0.message == IngestCopy.timedOrMeasuredNotScored.message })
        #expect(sets.map(\.durationSeconds) == [51, 30, 31])
    }
```

- [ ] **Step 2: Run the suite to see it fail**

Run: `./scripts/test.sh --jobs 4 --filter 'ScoringWorkoutProcessorTests'`
Expected: `timedHoldScoresCore` fails (`commit.xpBySkill` is empty because the adapter still gets `.default` constants); `timedHoldUnscoredUnderV2` passes already.

- [ ] **Step 3: Resolve the version first and pass its constants**

In `Sources/IronroadServer/ScoringWorkoutProcessor.swift`, `processSerially`:

1. Cut the block that begins with the comment `// The version this workout is stamped with, resolved once and used` and ends with the `guard ScoringVersion.supported(id: stampedScoringVersion.id) == stampedScoringVersion else { throw ... }` closing brace. Paste it, unchanged, directly before `let mass: Double`.
2. Change the adapt call to pass the constants:

```swift
        let adapted = WorkoutAdapter.adapt(
            workout: workout,
            templates: templatesByID,
            configuration: BodyweightConfiguration(bodyMassKilograms: mass),
            lifting: stampedScoringVersion.lifting
        )
```

3. Change the `makeScoringInput` call to pass `version: stampedScoringVersion` as its last argument, and the function itself:

```swift
    private func makeScoringInput(
        workout: HevyWorkout, adapted: AdaptedWorkout, templates: [String: HevyExerciseTemplate],
        modifiers: [String: [Skill: Double]], bodyMassKilograms: Double, equipmentBoosts: [EquipmentXPBoost],
        version: ScoringVersion
    ) -> WorkoutScoringInput {
```

and its type switch:

```swift
                switch HevyExerciseType(rawValue: template.type) {
                case .unrecognised, .timeOrDistance: return nil
                // A hold is replay input only under a version that scores it,
                // so a v1 or v2 ingest writes exactly what it wrote before.
                case .timed where version.lifting.holdSecondsPerRepetition == nil: return nil
                default: break
                }
```

- [ ] **Step 4: Run the suites to see them pass**

Run: `./scripts/test.sh --jobs 4 --filter 'ScoringWorkoutProcessorTests'`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add Sources/IronroadServer/ScoringWorkoutProcessor.swift Tests/IronroadServerTests/ScoringWorkoutProcessorTests.swift
git commit -m "ScoringWorkoutProcessor: adapt under the stamped version so v3 scores holds and keeps them for replay

Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>"
```

---

### Task 7: Replay rebuilds a hold from its stored seconds

**Files:**
- Modify: `Sources/IronroadPersistence/SQLiteProjectionStore.swift` (`validateScoringInput` around line 270, `readAdaptedExercises` around line 429 and its call around line 371)
- Test: `Tests/IronroadPersistenceTests/ScoringReplayAgreementTests.swift`

**Interfaces:**
- Consumes: `LiftingXP.holdRepetitions`, `IngestCopy.missingOrInvalidHoldTime`, `ScoringVersion.v3`, `SQLiteProjectionStore.rescore(toScoringVersion:operationID:now:for:)`, `ScoringWorkoutProcessor.reingest(workoutID:causeKey:at:)`.
- Produces: `readAdaptedExercises(workoutID:input:useHistoricalLoad:mass:lifting:db:user:)` with a new `lifting: LiftingXP.Constants` parameter; `validateScoringInput` accepts `.timed`.

- [ ] **Step 1: Write the failing tests**

In `Tests/IronroadPersistenceTests/ScoringReplayAgreementTests.swift` extend the `fixture` helper with a `durationSeconds` parameter. Its new signature and set line:

```swift
    private func fixture(id: String, type: String, weight: Double?, at endedAt: Date? = nil, reps: Double = 8,
                         setCount: Int = 1, durationSeconds: Double? = nil) -> HevyWorkout {
```

```swift
                    HevySet(type: .normal, weightKg: weight, reps: durationSeconds == nil ? reps : nil,
                            durationSeconds: durationSeconds)
```

Add three tests after `bodyweightReplayUsesResolvedLoad`:

```swift
    @Test("A timed hold replays to the same XP from its stored seconds")
    func timedHoldReplaysFromStoredSeconds() async throws {
        let database = try IronroadDatabase.inMemory()
        let workout = fixture(id: "hold", type: "duration", weight: nil, durationSeconds: 51)
        try await processor(database: database, workout: workout, type: "duration", muscle: .abdominals)
            .process(workoutID: "hold")
        let before = try await snapshot(database)
        #expect((before.xp["hold/core/earned"] ?? 0) > 0)
        #expect(abs((before.bests["exercise"]?.peak ?? -1) - 80 * (1 + 17.0 / 30)) < 1e-9)
        _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
            .replay(fromDate: nil, reason: .devReplay, now: date, for: .owner)
        expectSame(before, try await snapshot(database))
        let detail = try #require(try await SQLiteWorkoutHistoryStore(database: database)
            .workout(id: "hold", for: .owner))
        let set = try #require(detail.exercises.first?.sets.first)
        #expect(set.weightKilograms == nil)
        #expect(set.repetitions == nil)
        #expect(set.durationSeconds == 51)
        #expect(set.isScored)
    }

    @Test("A hold ingested under version 2 scores nothing and replays unchanged")
    func timedHoldUnderV2StaysUnscored() async throws {
        let database = try IronroadDatabase.inMemory()
        let workout = fixture(id: "hold-v2", type: "duration", weight: nil, durationSeconds: 51)
        try await processor(database: database, workout: workout, type: "duration", version: .v2, muscle: .abdominals)
            .process(workoutID: "hold-v2")
        let before = try await snapshot(database)
        #expect((before.xp["hold-v2/core/earned"] ?? 0) == 0)
        #expect(before.bests["exercise"] == nil)
        _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
            .replay(fromDate: nil, reason: .devReplay, now: date, for: .owner)
        expectSame(before, try await snapshot(database))
        let detail = try #require(try await SQLiteWorkoutHistoryStore(database: database)
            .workout(id: "hold-v2", for: .owner))
        let set = try #require(detail.exercises.first?.sets.first)
        #expect(!set.isScored)
        #expect(set.message == IngestCopy.timedOrMeasuredNotScored.message)
    }

    @Test("A named rescore to v3 changes nothing until a re-ingest fetches the hold again")
    func rescoreThenReingestScoresTheDroppedHold() async throws {
        let database = try IronroadDatabase.inMemory()
        let workout = fixture(id: "dropped", type: "duration", weight: nil, durationSeconds: 51)
        try await processor(database: database, workout: workout, type: "duration", version: .v2, muscle: .abdominals)
            .process(workoutID: "dropped")
        let ingested = try await snapshot(database)
        #expect((ingested.xp["dropped/core/earned"] ?? 0) == 0)

        _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
            .rescore(toScoringVersion: 3, operationID: "timed-holds-v3", now: date, for: .owner)
        expectSame(ingested, try await snapshot(database))
        let stamp = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT scoring_version FROM workout_log WHERE workout_id = 'dropped'")
        }
        #expect(stamp == 3)

        _ = try await processor(database: database, workout: workout, type: "duration", muscle: .abdominals)
            .reingest(workoutID: "dropped", causeKey: "hevy-edit-after-v3", at: date)
        let reingested = try await snapshot(database)
        #expect((reingested.xp["dropped/core/earned"] ?? 0) > 0)
        #expect(abs((reingested.bests["exercise"]?.peak ?? -1) - 80 * (1 + 17.0 / 30)) < 1e-9)
        _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
            .replay(fromDate: nil, reason: .devReplay, now: date, for: .owner)
        expectSame(reingested, try await snapshot(database))
    }
```

If `processor(...)` in this file does not already accept `muscle:` with a `HevyMuscleGroup`, it does (see its signature); `.abdominals` maps to `.core`.

- [ ] **Step 2: Run the suite to see it fail**

Run: `./scripts/test.sh --jobs 4 --filter 'ScoringReplayAgreementTests'`
Expected: `timedHoldReplaysFromStoredSeconds` fails inside `replay` (the stored input's `duration` exercise is rejected by `validateScoringInput`, or the reconstructed set has zero repetitions). `timedHoldUnderV2StaysUnscored` passes. The rescore test fails at the re-ingest step or at replay for the same reason.

- [ ] **Step 3: Accept `.timed` and rebuild repetitions from seconds**

In `Sources/IronroadPersistence/SQLiteProjectionStore.swift`:

1. `validateScoringInput` needs no code change: `.timed` already falls into `default`. Add one comment line above the `switch`: `// A timed hold is valid replay input; a version without a tempo omits it at reconstruction rather than refusing the account.`

2. Give `readAdaptedExercises` a `lifting` parameter and read the seconds. New signature:

```swift
private func readAdaptedExercises(workoutID: String, input: WorkoutScoringInput?, useHistoricalLoad: Bool,
                                  mass: Double?, lifting: LiftingXP.Constants, db: Database, user: UserID) throws -> AdaptedProjectionExercises {
```

Change the `rawSets` query to select `duration_seconds` too:

```swift
    let rawSets = try Row.fetchAll(db, sql: "SELECT exercise_index, set_index, set_type, weight_kg, repetitions, duration_seconds FROM workout_set WHERE user_id = ? AND workout_id = ? ORDER BY exercise_index, set_index", arguments: [user.rawValue, workoutID])
```

Replace the two lines

```swift
            let kind = HevySetType(rawValue: rawSet["set_type"]).liftingSetKind
            let reps: Double = rawSet["repetitions"] ?? 0
```

with

```swift
            let kind = HevySetType(rawValue: rawSet["set_type"]).liftingSetKind
            let type = HevyExerciseType(rawValue: meta.exerciseType)
            var reps: Double = rawSet["repetitions"] ?? 0
            var isMarkedRow = false
            if case .unrecognised = kind { isMarkedRow = true }
            if type == .timed, !isMarkedRow {
                // The same maths as ingest, from the same stored seconds. A
                // version with no tempo (a rescore down to v1 or v2) leaves
                // the hold unscored rather than refusing the whole account.
                guard let tempo = lifting.holdSecondsPerRepetition else {
                    result.omittedSets[coordinate] = IngestCopy.timedOrMeasuredNotScored.message
                    continue
                }
                guard let held = LiftingXP.holdRepetitions(
                    durationSeconds: rawSet["duration_seconds"], secondsPerRepetition: tempo
                ) else {
                    result.omittedSets[coordinate] = IngestCopy.missingOrInvalidHoldTime.message
                    continue
                }
                reps = held
            }
```

In the `else` branch that calls `resolveLoad`, replace `type: HevyExerciseType(rawValue: meta.exerciseType)` with `type: type`.

3. At the call site (around line 371) pass `lifting: version.lifting`:

```swift
        let reconstructed = try readAdaptedExercises(workoutID: id, input: input, useHistoricalLoad: frozen || version.id == ScoringVersion.v1.id,
                                                   mass: mass, lifting: version.lifting, db: db, user: user)
```

- [ ] **Step 4: Run the suites to see them pass**

Run: `./scripts/test.sh --jobs 4 --filter 'ScoringReplayAgreementTests|SQLiteProjectionStoreTests|BodyMassCausalReplayTests|ScoringPersistenceIntegrationTests'`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add Sources/IronroadPersistence/SQLiteProjectionStore.swift Tests/IronroadPersistenceTests/ScoringReplayAgreementTests.swift
git commit -m "Projection replay rebuilds a timed hold from its stored seconds under the stamped version

Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>"
```

---

### Task 8: Pin the captured fixture's total level, and say so in the spec and handover

**Files:**
- Create: `Tests/IronroadPersistenceTests/CapturedFixtureTotalLevelTests.swift`
- Modify: `Tests/iOSUITests/IronroadWorkoutOutcomeAcceptanceTests.swift:58-59`
- Modify: `ironroad-app-spec.md` (Lifting XP section, after **Failure sets**)
- Modify: `HANDOVER.md` (a dated entry at the top of the list, after the paste-this paragraph and the lessons-learned note)

**Interfaces:**
- Consumes: `ScoringWorkoutProcessor`, `SQLiteWorkoutScoreStore`, `SQLiteSkillXPStore.totals(for:)`, `HevyWorkout`/`HevyExerciseTemplate` JSON decoding, the files `qa/fixtures/full-body-a.json` and `qa/fixtures/exercise-templates.json`.

- [ ] **Step 1: Write the fixture test that prints and pins the total level**

Create `Tests/IronroadPersistenceTests/CapturedFixtureTotalLevelTests.swift`:

```swift
import Foundation
import HevyKit
import IronroadCore
@testable import IronroadServer
import Testing

@testable import IronroadPersistence

/// The captured `full-body-a` workout at the runner's 80 kg default, scored
/// under `ScoringVersion.current` on a fresh account. The iOS acceptance
/// test `IronroadWorkoutOutcomeAcceptanceTests` pins the same number
/// against the QA server, so a formula change shows up here first.
@Suite("Captured fixture total level")
struct CapturedFixtureTotalLevelTests {
    private static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // IronroadPersistenceTests
        .deletingLastPathComponent()   // Tests
        .deletingLastPathComponent()   // repository root
        .appendingPathComponent("qa", isDirectory: true)
        .appendingPathComponent("fixtures", isDirectory: true)

    private struct FixtureTemplates: ExerciseTemplateProviding {
        let values: [String: HevyExerciseTemplate]
        func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
            values.filter { ids.contains($0.key) }
        }
    }

    @Test("full-body-a at 80 kg reaches the pinned total level under the current version")
    func fullBodyATotalLevel() async throws {
        let workout = try JSONDecoder().decode(
            HevyWorkout.self,
            from: Data(contentsOf: Self.fixtures.appendingPathComponent("full-body-a.json"))
        )
        let templates = try JSONDecoder().decode(
            [HevyExerciseTemplate].self,
            from: Data(contentsOf: Self.fixtures.appendingPathComponent("exercise-templates.json"))
        )
        let byID = Dictionary(uniqueKeysWithValues: templates.compactMap { template in
            template.id.map { ($0, template) }
        })
        let workoutID = try #require(workout.id)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let database = try IronroadDatabase.inMemory()
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout },
            templates: FixtureTemplates(values: byID),
            scoreStore: SQLiteWorkoutScoreStore(
                database: database, bodyMassResolver: { _, _, _ in 80 },
                workoutXPFinalizationPolicy: .immediateNeutral, now: { now }, user: .owner
            ),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80),
            dropRoll: { 0.999 }
        )
        try await processor.process(workoutID: workoutID)

        let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        let totalLevel = totals.reduce(0) { $0 + $1.level }
        let core = try #require(totals.first { $0.skill == .core })
        print("full-body-a total level under v\(ScoringVersion.current.id): \(totalLevel); core level \(core.level)")

        // v2 gave 151 (docs/operations/2026-09-09-workout-slice-release.md);
        // v3 scores the fixture's three planks, so core rises and the total
        // with it. Replace 0 with the printed number once, then keep it.
        #expect(totalLevel == 0)
        #expect(core.level > 1)
    }
}
```

- [ ] **Step 2: Run it, read the printed number**

Run: `./scripts/test.sh --jobs 4 --filter 'CapturedFixtureTotalLevelTests' 2>&1 | grep -E "full-body-a total level|passed|failed"`
Expected: FAIL on `totalLevel == 0`, with the line `full-body-a total level under v3: <N>; core level <C>` printed. `N` must be greater than 151 and `C` greater than 1. If `Skill.allCases` skills with no XP report level 1, the sum includes them; that is what `/skills` reports too.

Sanity check the number against v2 before trusting it: temporarily pass `scoringVersion: .v2` to the processor, run once, and confirm the printed total is exactly 151. Then remove that argument.

- [ ] **Step 3: Pin the number in both tests**

Replace `#expect(totalLevel == 0)` with `#expect(totalLevel == <N>)` and change the comment's last sentence to `v3 gives <N>.` In `Tests/iOSUITests/IronroadWorkoutOutcomeAcceptanceTests.swift:58-59` change `151` to `<N>` in both the assertion and its message, and append to the message: ` See CapturedFixtureTotalLevelTests.`

- [ ] **Step 4: Run the Swift test to see it pass**

Run: `./scripts/test.sh --jobs 4 --filter 'CapturedFixtureTotalLevelTests'`
Expected: PASS. (The iOS UI test is not part of `swift test`; it runs against the QA server in the release gate and is re-pinned here by arithmetic, which the release record must say.)

- [ ] **Step 5: Amend the spec and the handover**

In `ironroad-app-spec.md`, after the paragraph `**Failure sets** get a 1.15× multiplier.` insert:

```markdown
**Timed holds** (Hevy `duration` templates whose muscle groups map: plank, side
and reverse plank, hollow rock, L-sit, dead hang, wall sit) score as bodyweight
sets from scoring version 3: the load is body mass and the repetitions are the
hold's seconds divided by three, so the rolling best, intensity, warm-up cap,
failure multiplier, `P` and `S` all apply unchanged. A 41-second plank pays
about what 14 push-ups pay. Distance, step and floor work logged in Hevy is
never lifting XP; it is cardio's, from Health. Versions 1 and 2 skip holds, so
their stamped workouts replay as before
([design](docs/superpowers/specs/2026-09-14-timed-holds-design.md)).
```

In `HANDOVER.md`, insert this entry immediately before the `**IRONROAD MIGRATION — 2026-09-13.**` paragraph:

```markdown
**TIMED HOLDS — 2026-09-14.** Ollie's 41-second plank scored nothing because the
adapter skipped every Hevy `duration` template before reading a set; that was
MVP scope, never a formula decision. Scoring version 3 scores a hold as a
bodyweight set whose repetitions are its seconds divided by three (load is body
mass; everything downstream unchanged). Plank, side and reverse plank, hollow
rock, L-sit, dead hang and wall sit score; cardio-, full-body- and
other-tagged `duration` templates still map to no skill and stay unscored;
distance and step work stays cardio's. v1 and v2 replays are untouched. Read the
[design](docs/superpowers/specs/2026-09-14-timed-holds-design.md), which carries
the worked numbers and the rejected options. The September 14 session was
ingested under v2 with its planks dropped from the stored scoring input, so no
replay can recover them from the database: after the server is deployed, run
`ironroad-server rescore --to 3 --operation timed-holds-v3` (restamps and
replays; nothing changes) and then edit the session in Hevy (a note is enough)
so reconciliation re-ingests it under v3. Both steps are Ollie's. The captured
`full-body-a` fixture now reaches total level <N> at 80 kg (was 151), pinned in
`CapturedFixtureTotalLevelTests` and the iOS acceptance test.
```

Replace `<N>` with the pinned number.

- [ ] **Step 6: Commit**

```bash
git add Tests/IronroadPersistenceTests/CapturedFixtureTotalLevelTests.swift Tests/iOSUITests/IronroadWorkoutOutcomeAcceptanceTests.swift ironroad-app-spec.md HANDOVER.md
git commit -m "Timed holds: pin the captured fixture's v3 total level; record the rule in the spec and handover

Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>"
```

---

### Task 9: The whole gate

**Files:** none new.

- [ ] **Step 1: Run the full Swift suite**

Run: `./scripts/test.sh --jobs 4 2>&1 | tail -30`
Expected: every suite passes with nonzero counts and no skips. If a suite that pins v2 behaviour fails (for example one iterating `ScoringVersion.registry`), fix the pin so it states v3's actual, computed value; never widen a tolerance or skip.

- [ ] **Step 2: Compile the release server and the QA server**

Run: `swift build -c release --product ironroad-server 2>&1 | tail -3 && swift build --product ironroad-qa-server 2>&1 | tail -3`
Expected: both build.

- [ ] **Step 3: Report**

Write the test counts, the pinned total level and any test you had to change (with why) in your final message. Do not push, open a PR, or touch the roadmap; the coordinator does that.
