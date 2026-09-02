# MVP Server Ingest Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A deployed server that receives a Hevy webhook, scores the workout into per-skill XP, persists it durably, and exposes current levels over HTTP.

**Architecture:** The webhook receiver already exists and is tested; this plan fills the seam behind `WorkoutProcessor`. A pure adapter turns a `HevyWorkout` plus its exercise templates into `[LiftingXP.Exercise]`, the existing pure engine scores it, and the result is appended to SQLite on a Fly volume. Every store sits behind a protocol declared in `FitnessXPServer`, with the GRDB implementation isolated in a new `FitnessXPPersistence` target, so swapping SQLite for CloudKit later touches one target.

**Tech Stack:** Swift 6, Hummingbird 2.26, GRDB 7.11 (SQLite), AsyncHTTPClient, swift-testing, Fly.io.

> **Execution status (2026-09-01):** Implemented and deployed at
> `https://fitness-xp.fly.dev` as Fly app `fitness-xp` in `lhr`: one always-on
> `shared-cpu-1x` 256 MB machine and an encrypted 1 GB `fitness_xp_data` volume
> mounted at `/data`. Health checks pass, unauthenticated `/skills` returns 401,
> and a real Hevy workout posted to the production webhook moved `totalLevel`
> from 15 to 96. The remaining external step is registering
> `https://fitness-xp.fly.dev/webhooks/hevy` in Hevy developer settings with the
> `HEVY_WEBHOOK_SECRET` stored in the ignored local `.env`. The checkboxes below
> are retained as the original implementation trail, not live status.
> Post-acknowledgement failures are retried every five minutes by a
> lifecycle-managed worker. Its SQLite ownership operation atomically claims
> failed rows only; the zero-window in-flight recovery remains startup-only.

**Spec:** `fitness-xp-app-spec.md` (mechanics, formulas, constants) and `HANDOVER.md` (settled decisions, open questions, Hevy API details). Read both before starting.

## Global Constraints

- **Swift 6.1 or later.** Package platform floor is `.macOS(.v14)`; the deploy target is Linux, so nothing may use Apple-only frameworks outside `Apps/`.
- **XP is appended, never recomputed.** Never write an `UPDATE` against an XP row, and never recalculate a past session. Changing a constant affects only future sessions.
- **Ingest is idempotent on workout ID.** Hevy expects HTTP 200 within 5 seconds and resends otherwise.
- **Fail loudly.** Surface errors; never swallow one so that levels quietly stop moving.
- **Skills cap at 99.** `LevelCurve` already saturates there.
- **UK English** in all user-facing copy, including error messages.
- **Every constant is tunable.** Put new constants in a `Constants` struct with defaults, never inline at the call site.
- **No coaching.** The server reports; it never suggests what to train.
- **Body mass comes from configuration**, not HealthKit, on the server path. Decided for MVP: `BODY_MASS_KG` environment variable.
- **Store is SQLite on a Fly volume.** Decided for MVP. It must stay behind the protocols in Task 3 so CloudKit remains possible later.
- Tests run with `swift test` (or `./scripts/test.sh` on a machine without full Xcode). The suite must stay green at every commit.

---

### Task 0: Establish the real Hevy exercise types

The mapping in Task 1 keys off `HevyExerciseTemplate.type`, a bare string.
Guessing it wrongly would silently mis-score bodyweight work, so this task was
run against the live account before scoring was enabled.

**Observed 2026-09-01:** `weight_reps` (292), `reps_only` (112), `duration`
(24), `distance_duration` (14), `bodyweight_weighted` (10),
`short_distance_weight` (5), `bodyweight_assisted` (5), `steps_duration` (1),
and `floors_duration` (1). Thirteen custom templates were also found (eight
`reps_only`, five `weight_reps`) and are skipped by the adapter.

**Files:**
- Create: `scripts/list-exercise-types.sh`

**Interfaces:**
- Consumes: nothing.
- Produces: a confirmed list of `type` strings, used to fill the mapping table in Task 1.

- [ ] **Step 1: Write the script**

```bash
#!/usr/bin/env bash
#
# Print the distinct `type` values Hevy uses on this account's exercise
# templates, with a count of each. The XP engine keys bodyweight handling off
# this field, so the mapping must be built from real values rather than from
# assumption.
#
# Needs HEVY_API_KEY exported and jq installed. Never prints the key.

set -euo pipefail

: "${HEVY_API_KEY:?export HEVY_API_KEY first}"

page=1
pages=1
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT

while [ "$page" -le "$pages" ]; do
    response="$(printf 'api-key: %s\n' "$HEVY_API_KEY" | \
        curl -sS --header @- \
        "https://api.hevyapp.com/v1/exercise_templates?page=${page}&pageSize=100")"
    pages="$(printf '%s' "$response" | jq -r '.page_count // 1')"
    printf '%s' "$response" | jq -r '.exercise_templates[]? | .type' >> "$tmp"
    page=$((page + 1))
done

echo "Distinct exercise template types:"
sort "$tmp" | uniq -c | sort -rn

echo
echo "Custom templates (attribution comes from Hevy's standard library only):"
echo "  see is_custom in the API; custom or missing status is skipped by the scorer."
```

- [ ] **Step 2: Make it executable and run it**

```bash
chmod +x scripts/list-exercise-types.sh
export HEVY_API_KEY=…
./scripts/list-exercise-types.sh
```

Expected: the counted list recorded above. Record any new string rather than
mapping it by analogy — Task 1 uses observed values verbatim.

- [ ] **Step 3: Commit**

```bash
git add scripts/list-exercise-types.sh
git commit -m "Add a script to enumerate real Hevy exercise types"
```

**If a later run disagrees with Task 1's table:** leave the new value
unrecognised until its semantics are established, then update
`HevyExerciseType.init(rawValue:)` and its tests. Do not infer meaning from a
similar-looking name: append-only XP makes a guess permanent.

---

### Task 1: Exercise type and load resolution

Turns Hevy's `type` string into a load in kilograms. This is where the bodyweight decision lives: an exercise with no weight is scored against configured body mass rather than skipped.

**Files:**
- Create: `Sources/HevyKit/HevyExerciseType.swift`
- Test: `Tests/HevyKitTests/HevyExerciseTypeTests.swift`

**Interfaces:**
- Consumes: `HevyExerciseTemplate.type` (`String?`), `HevySet.weightKg` (`Double?`).
- Produces:
  - `public enum HevyExerciseType: Sendable, Equatable` with cases `weightAndReps`, `bodyweightReps`, `weightedBodyweight`, `assistedBodyweight`, `timeOrDistance`, `unrecognised(String)`, and `init(rawValue: String?)`.
  - `public struct BodyweightConfiguration: Sendable, Equatable` with `bodyMassKilograms: Double`.
  - `public enum LoadResolution: Sendable, Equatable` with cases `load(Double)`, `notLifting`, `unscorable(reason: String)`.
  - `public func resolveLoad(type:setWeightKilograms:configuration:) -> LoadResolution`.

- [ ] **Step 1: Write the failing test**

```swift
import FitnessXPCore
import Testing

@testable import HevyKit

private let config = BodyweightConfiguration(bodyMassKilograms: 80)

@Suite("Hevy exercise types")
struct HevyExerciseTypeTests {

    @Test("Known type strings map to their semantic case", arguments: [
        ("weight_reps", HevyExerciseType.weightAndReps),
        ("short_distance_weight", .weightAndReps),
        ("reps_only", .bodyweightReps),
        ("bodyweight_reps", .bodyweightReps),
        ("bodyweight_weighted", .weightedBodyweight),
        ("bodyweight_assisted", .assistedBodyweight),
        ("duration", .timeOrDistance),
        ("distance_duration", .timeOrDistance),
        ("steps_duration", .timeOrDistance),
        ("floors_duration", .timeOrDistance)
    ])
    func knownTypes(raw: String, expected: HevyExerciseType) {
        #expect(HevyExerciseType(rawValue: raw) == expected)
    }

    @Test("An unfamiliar type keeps its raw string rather than defaulting")
    func unknownType() {
        // Same rule as unrecognised set types: never guess, because XP is
        // append-only and a wrong guess is permanent.
        #expect(HevyExerciseType(rawValue: "isometric_hold") == .unrecognised("isometric_hold"))
        #expect(HevyExerciseType(rawValue: nil) == .unrecognised(""))
    }

    @Test("A loaded exercise uses the logged weight")
    func loadedExercise() {
        #expect(
            resolveLoad(type: .weightAndReps, setWeightKilograms: 100, configuration: config)
                == .load(100)
        )
    }

    @Test("A loaded exercise with no weight cannot be scored")
    func loadedExerciseMissingWeight() {
        guard case .unscorable = resolveLoad(
            type: .weightAndReps, setWeightKilograms: nil, configuration: config
        ) else {
            Issue.record("Expected .unscorable")
            return
        }
    }

    @Test("A bodyweight exercise is scored against configured body mass")
    func bodyweightExercise() {
        // The decision this task exists for: pull-ups and dips arrive with
        // weight_kg null, and scoring them on reps alone would break the
        // intensity model that stops light-weight farming.
        #expect(
            resolveLoad(type: .bodyweightReps, setWeightKilograms: nil, configuration: config)
                == .load(80)
        )
    }

    @Test("Added weight is added to body mass")
    func weightedBodyweight() {
        #expect(
            resolveLoad(type: .weightedBodyweight, setWeightKilograms: 20, configuration: config)
                == .load(100)
        )
        #expect(
            resolveLoad(type: .weightedBodyweight, setWeightKilograms: nil, configuration: config)
                == .load(80)
        )
    }

    @Test("Assistance is subtracted from body mass")
    func assistedBodyweight() {
        #expect(
            resolveLoad(type: .assistedBodyweight, setWeightKilograms: 30, configuration: config)
                == .load(50)
        )
    }

    @Test("Assistance at or beyond body mass is unscorable, not zero or negative")
    func overAssisted() {
        // A zero load would divide into an intensity of zero and score nothing
        // while looking successful; a negative one would raise to a fractional
        // power and produce NaN.
        guard case .unscorable = resolveLoad(
            type: .assistedBodyweight, setWeightKilograms: 80, configuration: config
        ) else {
            Issue.record("Expected .unscorable at full assistance")
            return
        }
    }

    @Test("Time and distance work is not lifting")
    func timeOrDistance() {
        // Endurance and conditioning are HealthKit's alone. A duration-based
        // Hevy entry must not create lifting-sourced cardio XP.
        #expect(
            resolveLoad(type: .timeOrDistance, setWeightKilograms: nil, configuration: config)
                == .notLifting
        )
    }

    @Test("An unrecognised type is unscorable and names itself")
    func unrecognisedIsUnscorable() {
        guard case .unscorable(let reason) = resolveLoad(
            type: .unrecognised("isometric_hold"), setWeightKilograms: 50, configuration: config
        ) else {
            Issue.record("Expected .unscorable")
            return
        }
        #expect(reason.contains("isometric_hold"))
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test 2>&1 | grep -E "error:|Test run"`
Expected: FAIL — `cannot find 'HevyExerciseType' in scope`.

- [ ] **Step 3: Write the implementation**

```swift
import Foundation

/// What Hevy's `type` field on an exercise template means for scoring.
///
/// The field is a bare string with no enum in the schema, exactly like set
/// types, so a value Hevy adds later must not be guessed at. `unrecognised`
/// carries the raw string and is never scored.
public enum HevyExerciseType: Sendable, Equatable {
    /// Load comes from the set's logged weight.
    case weightAndReps
    /// No weight is logged; the load is the body being moved.
    case bodyweightReps
    /// Body mass plus whatever was hung off a belt.
    case weightedBodyweight
    /// Body mass minus machine or band assistance.
    case assistedBodyweight
    /// Timed or measured work. Not lifting — endurance and conditioning come
    /// from HealthKit and must never be sourced from Hevy.
    case timeOrDistance
    case unrecognised(String)

    public init(rawValue: String?) {
        switch rawValue {
        case "weight_reps", "short_distance_weight": self = .weightAndReps
        case "reps_only", "bodyweight_reps": self = .bodyweightReps
        case "bodyweight_weighted": self = .weightedBodyweight
        case "bodyweight_assisted": self = .assistedBodyweight
        case "duration", "distance_duration", "steps_duration", "floors_duration":
            self = .timeOrDistance
        case let other: self = .unrecognised(other ?? "")
        }
    }
}

/// Body mass used to score exercises that move the body rather than a bar.
///
/// Configuration rather than HealthKit: the server scores lifting, and Health
/// data never leaves the phone. Set via `BODY_MASS_KG`.
public struct BodyweightConfiguration: Sendable, Equatable {
    public var bodyMassKilograms: Double

    public init(bodyMassKilograms: Double) {
        self.bodyMassKilograms = bodyMassKilograms
    }
}

public enum LoadResolution: Sendable, Equatable {
    case load(Double)
    /// Correctly ignored: not a lifting movement at all.
    case notLifting
    /// Cannot be scored, and the reason is worth surfacing.
    case unscorable(reason: String)
}

/// The load in kilograms a set worked against, or why it cannot be determined.
public func resolveLoad(
    type: HevyExerciseType,
    setWeightKilograms: Double?,
    configuration: BodyweightConfiguration
) -> LoadResolution {
    let bodyMass = configuration.bodyMassKilograms
    let added = setWeightKilograms ?? 0

    switch type {
    case .weightAndReps:
        guard let weight = setWeightKilograms, weight.isFinite, weight > 0 else {
            return .unscorable(reason: "No weight logged for a weighted exercise.")
        }
        return .load(weight)

    case .bodyweightReps:
        return positiveLoad(bodyMass)

    case .weightedBodyweight:
        return positiveLoad(bodyMass + added)

    case .assistedBodyweight:
        // Assistance at or beyond body mass leaves nothing being lifted. A
        // zero load scores nothing while looking successful; a negative one
        // raised to a fractional power is NaN.
        return positiveLoad(bodyMass - added)

    case .timeOrDistance:
        return .notLifting

    case .unrecognised(let raw):
        return .unscorable(reason: "Unrecognised exercise type ‘\(raw)’.")
    }
}

private func positiveLoad(_ value: Double) -> LoadResolution {
    guard value.isFinite, value > 0 else {
        return .unscorable(reason: "Resolved load was not a positive weight.")
    }
    return .load(value)
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test 2>&1 | tail -3`
Expected: PASS, test count increased by 10.

- [ ] **Step 5: Commit**

```bash
git add Sources/HevyKit/HevyExerciseType.swift Tests/HevyKitTests/HevyExerciseTypeTests.swift
git commit -m "Resolve exercise load, including bodyweight movements"
```

---

### Task 2: Workout adapter

Turns a fetched `HevyWorkout` plus its exercise templates into the pure engine's input. This is the last piece of translation between Hevy's vocabulary and the app's.

**Files:**
- Create: `Sources/HevyKit/WorkoutAdapter.swift`
- Test: `Tests/HevyKitTests/WorkoutAdapterTests.swift`

**Interfaces:**
- Consumes: `HevyWorkout`, `[String: HevyExerciseTemplate]`, `BodyweightConfiguration`, `MuscleGroupAttribution.attribution(for:constants:)`, `HevySetType.liftingSetKind`, `resolveLoad(type:setWeightKilograms:configuration:)`.
- Produces:
  - `public struct SkippedExercise: Sendable, Equatable` with `exerciseTitle: String`, `templateID: String?`, `reason: String`.
  - `public struct AdaptedWorkout: Sendable, Equatable` with `exercises: [LiftingXP.Exercise]`, `skipped: [SkippedExercise]`, `unmappedMuscleGroups: [HevyMuscleGroup]`.
  - `public enum WorkoutAdapter` with `static func adapt(workout:templates:configuration:) -> AdaptedWorkout`.

- [ ] **Step 1: Write the failing test**

```swift
import FitnessXPCore
import Testing

@testable import HevyKit

private let config = BodyweightConfiguration(bodyMassKilograms: 80)

private func template(
    id: String,
    type: String,
    primary: HevyMuscleGroup,
    secondary: [HevyMuscleGroup] = []
) -> HevyExerciseTemplate {
    HevyExerciseTemplate(
        id: id,
        title: id,
        type: type,
        primaryMuscleGroup: primary,
        secondaryMuscleGroups: secondary
    )
}

private func hevySet(_ weight: Double?, _ reps: Double?, _ type: HevySetType = .normal) -> HevySet {
    HevySet(type: type, weightKg: weight, reps: reps)
}

@Suite("Workout adapter")
struct WorkoutAdapterTests {

    @Test("A barbell exercise becomes a scorable exercise with attribution")
    func barbellExercise() {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(
                title: "Bench Press",
                exerciseTemplateID: "t1",
                sets: [hevySet(100, 5), hevySet(100, 5)]
            )
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: ["t1": template(id: "t1", type: "weight_reps", primary: .chest, secondary: [.triceps])],
            configuration: config
        )

        #expect(result.exercises.count == 1)
        let exercise = result.exercises[0]
        #expect(exercise.id == "t1")
        #expect(exercise.sets.count == 2)
        #expect(exercise.sets[0].weightKilograms == 100)
        #expect(exercise.attribution.map(\.skill) == [.chest, .triceps])
        #expect(exercise.attribution.map(\.share) == [1.0, 0.33])
        #expect(result.skipped.isEmpty)
    }

    @Test("A pull-up is scored against body mass")
    func bodyweightExercise() {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(title: "Pull Up", exerciseTemplateID: "t2", sets: [hevySet(nil, 8)])
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: ["t2": template(id: "t2", type: "reps_only", primary: .lats)],
            configuration: config
        )

        #expect(result.exercises.count == 1)
        #expect(result.exercises[0].sets[0].weightKilograms == 80)
        #expect(result.exercises[0].attribution.map(\.skill) == [.back])
    }

    @Test("Set types carry through, including unrecognised ones")
    func setTypesCarryThrough() {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(title: "Bench Press", exerciseTemplateID: "t1", sets: [
                hevySet(60, 10, .warmup),
                hevySet(100, 5, .normal),
                hevySet(100, 3, .failure),
                hevySet(90, 6, .unknown("cluster"))
            ])
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: ["t1": template(id: "t1", type: "weight_reps", primary: .chest)],
            configuration: config
        )

        #expect(result.exercises[0].sets.map(\.kind) == [
            .warmup, .normal, .failure, .unrecognised("cluster")
        ])
    }

    @Test("An exercise with no template is skipped, not guessed at")
    func missingTemplate() {
        // Attribution comes entirely from Hevy's template data. Without it
        // there is no defensible skill to credit.
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(title: "Mystery Lift", exerciseTemplateID: "t9", sets: [hevySet(100, 5)])
        ])
        let result = WorkoutAdapter.adapt(workout: workout, templates: [:], configuration: config)

        #expect(result.exercises.isEmpty)
        #expect(result.skipped.count == 1)
        #expect(result.skipped[0].exerciseTitle == "Mystery Lift")
        #expect(result.skipped[0].reason.contains("template"))
    }

    @Test("A duration exercise is skipped as not-lifting")
    func durationExercise() {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(title: "Plank", exerciseTemplateID: "t3", sets: [hevySet(nil, nil)])
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: ["t3": template(id: "t3", type: "duration", primary: .abdominals)],
            configuration: config
        )

        #expect(result.exercises.isEmpty)
        #expect(result.skipped.count == 1)
    }

    @Test("An exercise whose muscle groups map to nothing is skipped and reported")
    func unmappedMuscleGroups() {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(title: "Neck Curl", exerciseTemplateID: "t4", sets: [hevySet(20, 10)])
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: ["t4": template(id: "t4", type: "weight_reps", primary: .neck)],
            configuration: config
        )

        #expect(result.exercises.isEmpty)
        #expect(result.unmappedMuscleGroups == [.neck])
    }

    @Test("Sets with no reps are dropped, keeping the rest of the exercise")
    func setsWithoutReps() {
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(title: "Bench Press", exerciseTemplateID: "t1", sets: [
                hevySet(100, 5),
                hevySet(100, nil)
            ])
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: ["t1": template(id: "t1", type: "weight_reps", primary: .chest)],
            configuration: config
        )

        #expect(result.exercises[0].sets.count == 1)
    }

    @Test("The same template twice in one workout is merged into one exercise")
    func duplicateTemplate() {
        // LiftingXP throws on a duplicate exercise ID, and a workout with two
        // bench press entries is ordinary. Merging keeps one rolling-best per
        // exercise, which is what the engine expects.
        let workout = HevyWorkout(id: "w1", exercises: [
            HevyExercise(title: "Bench Press", exerciseTemplateID: "t1", sets: [hevySet(100, 5)]),
            HevyExercise(title: "Bench Press", exerciseTemplateID: "t1", sets: [hevySet(90, 8)])
        ])
        let result = WorkoutAdapter.adapt(
            workout: workout,
            templates: ["t1": template(id: "t1", type: "weight_reps", primary: .chest)],
            configuration: config
        )

        #expect(result.exercises.count == 1)
        #expect(result.exercises[0].sets.count == 2)
    }

    @Test("An empty workout adapts to nothing without error")
    func emptyWorkout() {
        let result = WorkoutAdapter.adapt(
            workout: HevyWorkout(id: "w1", exercises: []),
            templates: [:],
            configuration: config
        )
        #expect(result.exercises.isEmpty)
        #expect(result.skipped.isEmpty)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test 2>&1 | grep -E "error:" | head -3`
Expected: FAIL — `cannot find 'WorkoutAdapter' in scope`.

- [ ] **Step 3: Write the implementation**

```swift
import FitnessXPCore
import Foundation

/// An exercise that could not be scored, and why.
///
/// Surfaced rather than dropped: a session silently missing an exercise is
/// indistinguishable from one that was never logged, and XP is append-only so
/// it is never revisited.
public struct SkippedExercise: Sendable, Equatable {
    public let exerciseTitle: String
    public let templateID: String?
    public let reason: String

    public init(exerciseTitle: String, templateID: String?, reason: String) {
        self.exerciseTitle = exerciseTitle
        self.templateID = templateID
        self.reason = reason
    }
}

public struct AdaptedWorkout: Sendable, Equatable {
    public let exercises: [LiftingXP.Exercise]
    public let skipped: [SkippedExercise]
    public let unmappedMuscleGroups: [HevyMuscleGroup]

    public init(
        exercises: [LiftingXP.Exercise],
        skipped: [SkippedExercise],
        unmappedMuscleGroups: [HevyMuscleGroup]
    ) {
        self.exercises = exercises
        self.skipped = skipped
        self.unmappedMuscleGroups = unmappedMuscleGroups
    }
}

/// Translates a fetched Hevy workout into the pure engine's input.
///
/// Pure and synchronous: rolling-best state is attached later by the caller,
/// which is what keeps this testable without a database.
public enum WorkoutAdapter {

    public static func adapt(
        workout: HevyWorkout,
        templates: [String: HevyExerciseTemplate],
        configuration: BodyweightConfiguration,
        attributionConstants: MuscleGroupAttribution.Constants = .default
    ) -> AdaptedWorkout {

        var byTemplateID: [String: [LiftingXP.Set]] = [:]
        var order: [String] = []
        var attributionByTemplateID: [String: [LiftingXP.Attribution]] = [:]
        var skipped: [SkippedExercise] = []
        var unmapped: [HevyMuscleGroup] = []

        for exercise in workout.exercises ?? [] {
            let title = exercise.title ?? "Untitled exercise"

            guard let templateID = exercise.exerciseTemplateID,
                  let template = templates[templateID]
            else {
                skipped.append(SkippedExercise(
                    exerciseTitle: title,
                    templateID: exercise.exerciseTemplateID,
                    reason: "No exercise template was available, so there is nothing to attribute it to."
                ))
                continue
            }

            let type = HevyExerciseType(rawValue: template.type)
            if type == .timeOrDistance {
                skipped.append(SkippedExercise(
                    exerciseTitle: title,
                    templateID: templateID,
                    reason: "Timed or measured work is not scored as lifting."
                ))
                continue
            }

            let attribution = MuscleGroupAttribution.attribution(
                for: template,
                constants: attributionConstants
            )
            unmapped.append(contentsOf: attribution.unmapped)

            guard !attribution.isEmpty else {
                skipped.append(SkippedExercise(
                    exerciseTitle: title,
                    templateID: templateID,
                    reason: "None of its muscle groups map to a skill."
                ))
                continue
            }

            var sets: [LiftingXP.Set] = []
            for set in exercise.sets ?? [] {
                guard let reps = set.reps, reps.isFinite, reps > 0 else { continue }

                switch resolveLoad(
                    type: type,
                    setWeightKilograms: set.weightKg,
                    configuration: configuration
                ) {
                case .load(let load):
                    sets.append(LiftingXP.Set(
                        weightKilograms: load,
                        repetitions: reps,
                        kind: (set.type ?? .normal).liftingSetKind
                    ))
                case .notLifting:
                    continue
                case .unscorable(let reason):
                    skipped.append(SkippedExercise(
                        exerciseTitle: title,
                        templateID: templateID,
                        reason: reason
                    ))
                }
            }

            guard !sets.isEmpty else { continue }

            if byTemplateID[templateID] == nil {
                order.append(templateID)
                attributionByTemplateID[templateID] = attribution.shares.map {
                    LiftingXP.Attribution(skill: $0.skill, share: $0.share)
                }
            }
            byTemplateID[templateID, default: []].append(contentsOf: sets)
        }

        let exercises = order.map { templateID in
            LiftingXP.Exercise(
                id: templateID,
                sets: byTemplateID[templateID] ?? [],
                attribution: attributionByTemplateID[templateID] ?? []
            )
        }

        return AdaptedWorkout(
            exercises: exercises,
            skipped: skipped,
            unmappedMuscleGroups: unmapped
        )
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test 2>&1 | tail -3`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/HevyKit/WorkoutAdapter.swift Tests/HevyKitTests/WorkoutAdapterTests.swift
git commit -m "Adapt Hevy workouts into the lifting XP engine's input"
```

---

### Task 3: Store protocols and in-memory implementations

Declares the persistence seam before any SQLite exists, so the scoring processor in Task 8 can be written and tested against fakes, and so the CloudKit option stays open.

**Files:**
- Create: `Sources/FitnessXPServer/Stores.swift`
- Test: `Tests/FitnessXPServerTests/StoresTests.swift`

**Interfaces:**
- Consumes: `FitnessXPCore.Skill`, `FitnessXPCore.LiftingXP.RollingBest`, `FitnessXPCore.LevelCurve`.
- Produces:
  - `public enum XPKind: String, Sendable, Codable { case earned, granted }`
  - `public struct SkillTotals: Sendable, Equatable` with `skill`, `earned`, `granted`, `total`, `level`.
  - `public protocol RollingBestStore: Sendable` with `bests(forExerciseIDs:) async throws -> [String: LiftingXP.RollingBest]` and `save(_ bests: [String: LiftingXP.RollingBest]) async throws`.
  - `public protocol SkillXPStore: Sendable` with `append(workoutID:xpBySkill:kind:occurredAt:) async throws`, `totals() async throws -> [SkillTotals]`.
  - `public protocol ExerciseTemplateProviding: Sendable` with `templates(forIDs:) async throws -> [String: HevyExerciseTemplate]`.
  - `public actor InMemoryRollingBestStore`, `public actor InMemorySkillXPStore`.

- [ ] **Step 1: Write the failing test**

```swift
import FitnessXPCore
import Foundation
import Testing

@testable import FitnessXPServer

private let date = Date(timeIntervalSince1970: 1_700_000_000)

@Suite("In-memory stores")
struct StoresTests {

    @Test("Rolling bests round-trip by exercise ID")
    func rollingBestsRoundTrip() async throws {
        let store = InMemoryRollingBestStore()
        let best = LiftingXP.RollingBest(peak: 120, referenceValue: 118, lastObservation: date)

        try await store.save(["bench": best])
        let loaded = try await store.bests(forExerciseIDs: ["bench", "squat"])

        #expect(loaded["bench"] == best)
        #expect(loaded["squat"] == nil)
    }

    @Test("XP totals accumulate across appends")
    func totalsAccumulate() async throws {
        let store = InMemorySkillXPStore()
        try await store.append(workoutID: "w1", xpBySkill: [.chest: 1_000], kind: .earned, occurredAt: date)
        try await store.append(workoutID: "w2", xpBySkill: [.chest: 500], kind: .earned, occurredAt: date)

        let totals = try await store.totals()
        let chest = try #require(totals.first { $0.skill == .chest })
        #expect(chest.earned == 1_500)
        #expect(chest.total == 1_500)
    }

    @Test("Earned and granted are tracked separately but level on the sum")
    func earnedAndGranted() async throws {
        // The founding goal is spotting that your legs are behind your chest,
        // so lamp XP must not pollute the earned column. The level runs on the
        // sum regardless.
        let store = InMemorySkillXPStore()
        try await store.append(workoutID: "w1", xpBySkill: [.quads: 1_000], kind: .earned, occurredAt: date)
        try await store.append(workoutID: "w1", xpBySkill: [.quads: 200], kind: .granted, occurredAt: date)

        let quads = try #require(try await store.totals().first { $0.skill == .quads })
        #expect(quads.earned == 1_000)
        #expect(quads.granted == 200)
        #expect(quads.total == 1_200)
    }

    @Test("Level is derived from total XP")
    func levelDerived() async throws {
        let store = InMemorySkillXPStore()
        try await store.append(
            workoutID: "w1",
            xpBySkill: [.back: Double(LevelCurve.xp(forLevel: 40))],
            kind: .earned,
            occurredAt: date
        )
        let back = try #require(try await store.totals().first { $0.skill == .back })
        #expect(back.level == 40)
    }

    @Test("Every skill appears in totals, including untrained ones at level 1")
    func allSkillsPresent() async throws {
        // The grid is a fixed fifteen tiles that never re-sorts, so a skill
        // with no XP must still be reported rather than missing.
        let totals = try await InMemorySkillXPStore().totals()
        #expect(totals.count == Skill.allCases.count)
        #expect(totals.map(\.skill) == Skill.allCases)
        #expect(totals.allSatisfy { $0.level == 1 })
    }

    @Test("Appending the same workout and skill twice is rejected")
    func duplicateAppendRejected() async throws {
        // Append-only XP has no correction path, so double-writing a session
        // must be impossible at the store rather than merely unlikely.
        let store = InMemorySkillXPStore()
        try await store.append(workoutID: "w1", xpBySkill: [.chest: 100], kind: .earned, occurredAt: date)

        await #expect(throws: (any Error).self) {
            try await store.append(workoutID: "w1", xpBySkill: [.chest: 100], kind: .earned, occurredAt: date)
        }
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test 2>&1 | grep -E "error:" | head -3`
Expected: FAIL — `cannot find 'InMemoryRollingBestStore' in scope`.

- [ ] **Step 3: Write the implementation**

```swift
import FitnessXPCore
import Foundation
import HevyKit

/// Where a skill's XP came from. Kept apart because the neglect bonus and the
/// pet curve both read earned XP only, while the level runs on the sum.
public enum XPKind: String, Sendable, Codable, CaseIterable {
    case earned
    case granted
}

public struct SkillTotals: Sendable, Equatable {
    public let skill: Skill
    public let earned: Double
    public let granted: Double

    public var total: Double { earned + granted }
    public var level: Int { LevelCurve.level(forXP: Int(total.rounded(.down))) }

    public init(skill: Skill, earned: Double, granted: Double) {
        self.skill = skill
        self.earned = earned
        self.granted = granted
    }
}

/// Per-exercise rolling e1RM. Needed at ingest time, in the gym, before any
/// device has synced — which is why it lives server-side.
public protocol RollingBestStore: Sendable {
    func bests(forExerciseIDs ids: [String]) async throws -> [String: LiftingXP.RollingBest]
    func save(_ bests: [String: LiftingXP.RollingBest]) async throws
}

/// The XP ledger. Append-only by contract: there is no update and no delete.
public protocol SkillXPStore: Sendable {
    /// Throws if this workout and kind have already been recorded. That
    /// rejection is the last line of defence against double-scoring.
    func append(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date
    ) async throws

    /// Every skill, in `Skill.allCases` order, including untrained ones.
    func totals() async throws -> [SkillTotals]
}

public protocol ExerciseTemplateProviding: Sendable {
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate]
}

public struct DuplicateXPAppend: Error, Equatable, CustomStringConvertible {
    public let workoutID: String
    public let kind: XPKind

    public var description: String {
        "XP for workout \(workoutID) (\(kind.rawValue)) has already been recorded."
    }
}

public actor InMemoryRollingBestStore: RollingBestStore {
    private var storage: [String: LiftingXP.RollingBest] = [:]

    public init() {}

    public func bests(forExerciseIDs ids: [String]) -> [String: LiftingXP.RollingBest] {
        storage.filter { ids.contains($0.key) }
    }

    public func save(_ bests: [String: LiftingXP.RollingBest]) {
        for (id, best) in bests { storage[id] = best }
    }
}

public actor InMemorySkillXPStore: SkillXPStore {
    private struct Entry {
        let skill: Skill
        let xp: Double
        let kind: XPKind
    }

    private var entries: [Entry] = []
    private var recorded: Set<String> = []

    public init() {}

    public func append(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date
    ) throws {
        let key = "\(workoutID)|\(kind.rawValue)"
        guard recorded.insert(key).inserted else {
            throw DuplicateXPAppend(workoutID: workoutID, kind: kind)
        }
        for (skill, xp) in xpBySkill {
            entries.append(Entry(skill: skill, xp: xp, kind: kind))
        }
    }

    public func totals() -> [SkillTotals] {
        Skill.allCases.map { skill in
            let forSkill = entries.filter { $0.skill == skill }
            return SkillTotals(
                skill: skill,
                earned: forSkill.filter { $0.kind == .earned }.reduce(0) { $0 + $1.xp },
                granted: forSkill.filter { $0.kind == .granted }.reduce(0) { $0 + $1.xp }
            )
        }
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test 2>&1 | tail -3`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/FitnessXPServer/Stores.swift Tests/FitnessXPServerTests/StoresTests.swift
git commit -m "Declare the persistence seam with in-memory implementations"
```

---

### Task 4: SQLite database and migrations

Adds GRDB and the schema. Nothing scores yet; this task exists so the schema can be reviewed on its own, and because a migration mistake is far cheaper to catch here than after real XP is in the file.

**Files:**
- Modify: `Package.swift`
- Create: `Sources/FitnessXPPersistence/Database.swift`
- Test: `Tests/FitnessXPPersistenceTests/DatabaseTests.swift`

**Interfaces:**
- Consumes: nothing from earlier tasks.
- Produces: `public struct FitnessXPDatabase: Sendable` with `init(path: String) throws`, `static func inMemory() throws -> FitnessXPDatabase`, and `let writer: any DatabaseWriter`.

- [ ] **Step 1: Add the dependency and target**

In `Package.swift`, add to `dependencies`:

```swift
.package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0")
```

Add to `targets`, after `FitnessXPServer`:

```swift
// Server only. SQLite behind the store protocols, isolated in its own
// target so swapping to CloudKit later touches one place.
.target(
    name: "FitnessXPPersistence",
    dependencies: [
        "FitnessXPCore",
        "FitnessXPServer",
        "HevyKit",
        .product(name: "GRDB", package: "GRDB.swift")
    ]
),
```

And a test target alongside the others:

```swift
.testTarget(name: "FitnessXPPersistenceTests", dependencies: ["FitnessXPPersistence"]),
```

Add `"FitnessXPPersistence"` to the `fitness-xp-server` executable target's dependencies.

- [ ] **Step 2: Write the failing test**

```swift
import Foundation
import GRDB
import Testing

@testable import FitnessXPPersistence

@Suite("Database schema")
struct DatabaseTests {

    @Test("Migrations create every table")
    func migrationsRun() throws {
        let database = try FitnessXPDatabase.inMemory()
        let tables = try database.writer.read { db in
            try String.fetchAll(db, sql: """
                SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name
                """)
        }
        #expect(tables.contains("ingest"))
        #expect(tables.contains("rolling_best"))
        #expect(tables.contains("xp_event"))
        #expect(tables.contains("exercise_template"))
    }

    @Test("Migrating twice is safe")
    func migrationsAreIdempotent() throws {
        // Every deploy runs them again.
        let path = NSTemporaryDirectory() + "fitnessxp-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }

        _ = try FitnessXPDatabase(path: path)
        _ = try FitnessXPDatabase(path: path)
    }

    @Test("A workout and kind can only be recorded once")
    func xpEventUniqueness() throws {
        // The database is the last line of defence against double-scoring,
        // because append-only XP has no correction path.
        let database = try FitnessXPDatabase.inMemory()

        try database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO xp_event (workout_id, skill, xp, kind, occurred_at)
                    VALUES ('w1', 'chest', 100.0, 'earned', 0)
                    """
            )
        }

        #expect(throws: (any Error).self) {
            try database.writer.write { db in
                try db.execute(
                    sql: """
                        INSERT INTO xp_event (workout_id, skill, xp, kind, occurred_at)
                        VALUES ('w1', 'chest', 100.0, 'earned', 0)
                        """
                )
            }
        }
    }

    @Test("The same workout may record earned and granted separately")
    func earnedAndGrantedCoexist() throws {
        let database = try FitnessXPDatabase.inMemory()
        try database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO xp_event (workout_id, skill, xp, kind, occurred_at)
                VALUES ('w1', 'chest', 100.0, 'earned', 0), ('w1', 'chest', 50.0, 'granted', 0)
                """)
        }
        let count = try database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM xp_event") ?? 0
        }
        #expect(count == 2)
    }
}
```

- [ ] **Step 3: Run the test to verify it fails**

Run: `swift test 2>&1 | grep -E "error:" | head -3`
Expected: FAIL — no such module `FitnessXPPersistence`.

- [ ] **Step 4: Write the implementation**

```swift
import Foundation
import GRDB

/// The SQLite database behind every server-side store.
///
/// One file on a Fly volume. Chosen for the MVP because the server already
/// needs a durable ingest ledger and per-exercise rolling e1RM at ingest time,
/// in the gym, before any device has synced — which is what makes a
/// CloudKit-only design awkward. Everything sits behind the protocols in
/// `FitnessXPServer`, so this is replaceable.
public struct FitnessXPDatabase: Sendable {
    public let writer: any DatabaseWriter

    public init(path: String) throws {
        var configuration = Configuration()
        // Write-ahead logging: a reader (the levels endpoint) never blocks the
        // writer (ingest), which matters because ingest is on a five-second
        // budget.
        configuration.prepareDatabase { db in
            try db.execute(sql: "PRAGMA journal_mode = WAL")
            try db.execute(sql: "PRAGMA foreign_keys = ON")
        }
        let queue = try DatabasePool(path: path, configuration: configuration)
        try Self.migrator.migrate(queue)
        self.writer = queue
    }

    private init(writer: any DatabaseWriter) {
        self.writer = writer
    }

    public static func inMemory() throws -> FitnessXPDatabase {
        let queue = try DatabaseQueue()
        try migrator.migrate(queue)
        return FitnessXPDatabase(writer: queue)
    }

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1") { db in
            // Idempotency for webhook delivery. Hevy resends without a 200
            // inside five seconds, so duplicates are routine.
            try db.create(table: "ingest") { table in
                table.column("workout_id", .text).primaryKey()
                table.column("state", .text).notNull()
                table.column("since", .double).notNull()
                table.column("error", .text)
            }

            // Per-exercise rolling e1RM. `peak` anchors the 15% floor;
            // `reference_value` is the live best at last observation.
            try db.create(table: "rolling_best") { table in
                table.column("exercise_id", .text).primaryKey()
                table.column("peak", .double).notNull()
                table.column("reference_value", .double).notNull()
                table.column("last_observation", .double).notNull()
            }

            // The XP ledger. Append-only: no code may ever UPDATE or DELETE
            // a row here.
            try db.create(table: "xp_event") { table in
                table.autoIncrementedPrimaryKey("id")
                table.column("workout_id", .text).notNull()
                table.column("skill", .text).notNull()
                table.column("xp", .double).notNull()
                table.column("kind", .text).notNull()
                table.column("occurred_at", .double).notNull()
            }
            // The database-level guarantee against double-scoring.
            try db.create(
                index: "idx_xp_event_unique",
                on: "xp_event",
                columns: ["workout_id", "skill", "kind"],
                unique: true
            )
            try db.create(index: "idx_xp_event_skill", on: "xp_event", columns: ["skill"])

            // Cached exercise templates. A workout touching eight exercises
            // would otherwise cost eight round trips inside the five-second
            // acknowledgement budget.
            try db.create(table: "exercise_template") { table in
                table.column("id", .text).primaryKey()
                table.column("title", .text)
                table.column("type", .text)
                table.column("primary_muscle_group", .text)
                table.column("secondary_muscle_groups", .text)
                table.column("fetched_at", .double).notNull()
            }
        }

        return migrator
    }
}
```

- [ ] **Step 5: Run the test to verify it passes**

Run: `swift test 2>&1 | tail -3`
Expected: PASS.

- [ ] **Step 6: Commit**

```bash
git add Package.swift Package.resolved Sources/FitnessXPPersistence Tests/FitnessXPPersistenceTests
git commit -m "Add the SQLite schema behind the store protocols"
```

---

### Task 5: SQLite ingest ledger

Replaces `InMemoryIngestLedger` in production. Until this exists, a restart forgets which workouts were scored.

**Files:**
- Create: `Sources/FitnessXPPersistence/SQLiteIngestLedger.swift`
- Test: `Tests/FitnessXPPersistenceTests/SQLiteIngestLedgerTests.swift`

**Interfaces:**
- Consumes: `FitnessXPDatabase`, `FitnessXPServer.IngestLedger`, `FitnessXPServer.IngestStatus`.
- Produces: `public struct SQLiteIngestLedger: IngestLedger` with `init(database:now:)`.

- [ ] **Step 1: Write the failing test**

```swift
import FitnessXPServer
import Foundation
import Testing

@testable import FitnessXPPersistence

@Suite("SQLite ingest ledger")
struct SQLiteIngestLedgerTests {

    private func makeLedger(now: @escaping @Sendable () -> Date = { Date() }) throws -> SQLiteIngestLedger {
        SQLiteIngestLedger(database: try FitnessXPDatabase.inMemory(), now: now)
    }

    @Test("A first delivery claims")
    func firstClaim() async throws {
        let ledger = try makeLedger()
        #expect(try await ledger.claim(workoutID: "w1") == true)
    }

    @Test("A retry arriving mid-flight does not double-process")
    func inFlightBlocksRetry() async throws {
        let ledger = try makeLedger()
        #expect(try await ledger.claim(workoutID: "w1") == true)
        #expect(try await ledger.claim(workoutID: "w1") == false)
    }

    @Test("A completed workout is never re-claimable")
    func completedIsTerminal() async throws {
        let ledger = try makeLedger()
        _ = try await ledger.claim(workoutID: "w1")
        try await ledger.markCompleted(workoutID: "w1")

        #expect(try await ledger.claim(workoutID: "w1") == false)
        #expect(try await ledger.claim(workoutID: "w1", staleAfter: 0) == false)
    }

    @Test("A failed workout can be retried")
    func failedIsReclaimable() async throws {
        let ledger = try makeLedger()
        _ = try await ledger.claim(workoutID: "w1")
        try await ledger.markFailed(workoutID: "w1", error: "Hevy 503")

        #expect(try await ledger.claim(workoutID: "w1") == true)
    }

    @Test("A stale in-flight claim is recoverable")
    func staleClaimRecoverable() async throws {
        // Otherwise a crash mid-ingest strands that workout permanently.
        let clock = Clock(now: Date(timeIntervalSince1970: 1_000))
        let ledger = try makeLedger(now: { clock.value })

        #expect(try await ledger.claim(workoutID: "w1", staleAfter: 300) == true)
        clock.value = Date(timeIntervalSince1970: 1_200)
        #expect(try await ledger.claim(workoutID: "w1", staleAfter: 300) == false)
        clock.value = Date(timeIntervalSince1970: 1_400)
        #expect(try await ledger.claim(workoutID: "w1", staleAfter: 300) == true)
    }

    @Test("State survives reopening the database")
    func statePersists() async throws {
        // The entire reason this task exists: a redeploy must not forget which
        // workouts were already scored.
        let path = NSTemporaryDirectory() + "ledger-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }

        let first = SQLiteIngestLedger(database: try FitnessXPDatabase(path: path))
        _ = try await first.claim(workoutID: "w1")
        try await first.markCompleted(workoutID: "w1")

        let second = SQLiteIngestLedger(database: try FitnessXPDatabase(path: path))
        #expect(try await second.claim(workoutID: "w1") == false)
    }

    @Test("Concurrent claims yield exactly one winner")
    func concurrentClaims() async throws {
        let ledger = try makeLedger()
        let winners = await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<20 {
                group.addTask { (try? await ledger.claim(workoutID: "w1")) ?? false }
            }
            var count = 0
            for await claimed in group where claimed { count += 1 }
            return count
        }
        #expect(winners == 1)
    }
}

private final class Clock: @unchecked Sendable {
    var value: Date
    init(now: Date) { self.value = now }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test 2>&1 | grep -E "error:" | head -3`
Expected: FAIL — `cannot find 'SQLiteIngestLedger' in scope`.

- [ ] **Step 3: Write the implementation**

```swift
import FitnessXPServer
import Foundation
import GRDB

/// Durable idempotency for webhook ingest.
///
/// The claim is a single transaction. Two retries racing each other must not
/// both pass, because appended XP cannot be corrected afterwards.
public struct SQLiteIngestLedger: IngestLedger {
    private let database: FitnessXPDatabase
    private let now: @Sendable () -> Date

    public init(database: FitnessXPDatabase, now: @escaping @Sendable () -> Date = { Date() }) {
        self.database = database
        self.now = now
    }

    public func claim(workoutID: String, staleAfter: TimeInterval) async throws -> Bool {
        let timestamp = now().timeIntervalSince1970
        return try await database.writer.write { db in
            let row = try Row.fetchOne(
                db,
                sql: "SELECT state, since FROM ingest WHERE workout_id = ?",
                arguments: [workoutID]
            )

            if let row {
                let state: String = row["state"]
                let since: Double = row["since"]

                // Terminal. Appended XP is never recomputed.
                if state == "completed" { return false }
                // In flight and not yet stale: another delivery owns it.
                if state == "inFlight", timestamp - since <= staleAfter { return false }
            }

            try db.execute(
                sql: """
                    INSERT INTO ingest (workout_id, state, since, error)
                    VALUES (?, 'inFlight', ?, NULL)
                    ON CONFLICT(workout_id) DO UPDATE SET
                        state = 'inFlight', since = excluded.since, error = NULL
                    """,
                arguments: [workoutID, timestamp]
            )
            return true
        }
    }

    public func markCompleted(workoutID: String) async throws {
        let timestamp = now().timeIntervalSince1970
        try await database.writer.write { db in
            try db.execute(
                sql: "UPDATE ingest SET state = 'completed', since = ?, error = NULL WHERE workout_id = ?",
                arguments: [timestamp, workoutID]
            )
        }
    }

    public func markFailed(workoutID: String, error: String) async throws {
        let timestamp = now().timeIntervalSince1970
        try await database.writer.write { db in
            try db.execute(
                sql: "UPDATE ingest SET state = 'failed', since = ?, error = ? WHERE workout_id = ?",
                arguments: [timestamp, error, workoutID]
            )
        }
    }

    public func status(workoutID: String) async throws -> IngestStatus? {
        try await database.writer.read { db in
            guard let row = try Row.fetchOne(
                db,
                sql: "SELECT state, since, error FROM ingest WHERE workout_id = ?",
                arguments: [workoutID]
            ) else { return nil }

            let state: String = row["state"]
            let since = Date(timeIntervalSince1970: row["since"])
            switch state {
            case "completed": return .completed(at: since)
            case "failed": return .failed(at: since, error: row["error"] ?? "")
            default: return .inFlight(since: since)
            }
        }
    }

    /// Every workout that failed, newest first, for the loud-failure surface.
    public func failures() async throws -> [(workoutID: String, at: Date, error: String)] {
        try await database.writer.read { db in
            try Row.fetchAll(
                db,
                sql: "SELECT workout_id, since, error FROM ingest WHERE state = 'failed' ORDER BY since DESC"
            ).map {
                (
                    workoutID: $0["workout_id"],
                    at: Date(timeIntervalSince1970: $0["since"]),
                    error: $0["error"] ?? ""
                )
            }
        }
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test 2>&1 | tail -3`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/FitnessXPPersistence/SQLiteIngestLedger.swift Tests/FitnessXPPersistenceTests/SQLiteIngestLedgerTests.swift
git commit -m "Persist the ingest ledger so a restart does not forget"
```

---

### Task 6: SQLite rolling-best and XP stores

**Files:**
- Create: `Sources/FitnessXPPersistence/SQLiteStores.swift`
- Test: `Tests/FitnessXPPersistenceTests/SQLiteStoresTests.swift`

**Interfaces:**
- Consumes: `FitnessXPDatabase`, `RollingBestStore`, `SkillXPStore`, `XPKind`, `SkillTotals`, `DuplicateXPAppend`.
- Produces: `public struct SQLiteRollingBestStore: RollingBestStore`, `public struct SQLiteSkillXPStore: SkillXPStore`, both with `init(database:)`.

- [ ] **Step 1: Write the failing test**

```swift
import FitnessXPCore
import FitnessXPServer
import Foundation
import Testing

@testable import FitnessXPPersistence

private let date = Date(timeIntervalSince1970: 1_700_000_000)

@Suite("SQLite stores")
struct SQLiteStoresTests {

    @Test("Rolling bests round-trip")
    func rollingBestsRoundTrip() async throws {
        let store = SQLiteRollingBestStore(database: try FitnessXPDatabase.inMemory())
        let best = LiftingXP.RollingBest(peak: 120, referenceValue: 118, lastObservation: date)

        try await store.save(["bench": best])
        let loaded = try await store.bests(forExerciseIDs: ["bench"])

        #expect(loaded["bench"]?.peak == 120)
        #expect(loaded["bench"]?.referenceValue == 118)
        #expect(loaded["bench"]?.lastObservation.timeIntervalSince1970 == date.timeIntervalSince1970)
    }

    @Test("Saving an exercise again overwrites its rolling best")
    func rollingBestOverwrites() async throws {
        // The rolling best is state, not a ledger — unlike XP, it is meant to
        // move.
        let store = SQLiteRollingBestStore(database: try FitnessXPDatabase.inMemory())
        try await store.save(["bench": .init(peak: 120, referenceValue: 118, lastObservation: date)])
        try await store.save(["bench": .init(peak: 125, referenceValue: 125, lastObservation: date)])

        #expect(try await store.bests(forExerciseIDs: ["bench"])["bench"]?.peak == 125)
    }

    @Test("XP totals accumulate and level correctly")
    func xpAccumulates() async throws {
        let store = SQLiteSkillXPStore(database: try FitnessXPDatabase.inMemory())
        try await store.append(workoutID: "w1", xpBySkill: [.chest: 1_000, .triceps: 330], kind: .earned, occurredAt: date)
        try await store.append(workoutID: "w2", xpBySkill: [.chest: 500], kind: .earned, occurredAt: date)

        let totals = try await store.totals()
        #expect(totals.first { $0.skill == .chest }?.earned == 1_500)
        #expect(totals.first { $0.skill == .triceps }?.earned == 330)
    }

    @Test("Every skill is reported, untrained ones at level 1")
    func allSkillsReported() async throws {
        let store = SQLiteSkillXPStore(database: try FitnessXPDatabase.inMemory())
        let totals = try await store.totals()
        #expect(totals.map(\.skill) == Skill.allCases)
    }

    @Test("The same workout cannot be scored twice")
    func duplicateRejected() async throws {
        // The database's unique index is the last line of defence, because
        // append-only XP has no correction path.
        let store = SQLiteSkillXPStore(database: try FitnessXPDatabase.inMemory())
        try await store.append(workoutID: "w1", xpBySkill: [.chest: 100], kind: .earned, occurredAt: date)

        await #expect(throws: DuplicateXPAppend.self) {
            try await store.append(workoutID: "w1", xpBySkill: [.chest: 100], kind: .earned, occurredAt: date)
        }
    }

    @Test("A rejected duplicate writes nothing at all")
    func duplicateIsAtomic() async throws {
        // A partial write would leave a session half-scored, which is worse
        // than either outcome.
        let store = SQLiteSkillXPStore(database: try FitnessXPDatabase.inMemory())
        try await store.append(workoutID: "w1", xpBySkill: [.chest: 100], kind: .earned, occurredAt: date)

        _ = try? await store.append(
            workoutID: "w1",
            xpBySkill: [.chest: 100, .back: 999],
            kind: .earned,
            occurredAt: date
        )

        #expect(try await store.totals().first { $0.skill == .back }?.earned == 0)
    }

    @Test("XP survives reopening the database")
    func xpPersists() async throws {
        let path = NSTemporaryDirectory() + "xp-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }

        let first = SQLiteSkillXPStore(database: try FitnessXPDatabase(path: path))
        try await first.append(workoutID: "w1", xpBySkill: [.chest: 1_000], kind: .earned, occurredAt: date)

        let second = SQLiteSkillXPStore(database: try FitnessXPDatabase(path: path))
        #expect(try await second.totals().first { $0.skill == .chest }?.earned == 1_000)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test 2>&1 | grep -E "error:" | head -3`
Expected: FAIL — `cannot find 'SQLiteRollingBestStore' in scope`.

- [ ] **Step 3: Write the implementation**

```swift
import FitnessXPCore
import FitnessXPServer
import Foundation
import GRDB

public struct SQLiteRollingBestStore: RollingBestStore {
    private let database: FitnessXPDatabase

    public init(database: FitnessXPDatabase) {
        self.database = database
    }

    public func bests(forExerciseIDs ids: [String]) async throws -> [String: LiftingXP.RollingBest] {
        guard !ids.isEmpty else { return [:] }
        return try await database.writer.read { db in
            let placeholders = databaseQuestionMarks(count: ids.count)
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT exercise_id, peak, reference_value, last_observation
                    FROM rolling_best WHERE exercise_id IN (\(placeholders))
                    """,
                arguments: StatementArguments(ids)
            )
            return rows.reduce(into: [:]) { result, row in
                result[row["exercise_id"]] = LiftingXP.RollingBest(
                    peak: row["peak"],
                    referenceValue: row["reference_value"],
                    lastObservation: Date(timeIntervalSince1970: row["last_observation"])
                )
            }
        }
    }

    public func save(_ bests: [String: LiftingXP.RollingBest]) async throws {
        guard !bests.isEmpty else { return }
        try await database.writer.write { db in
            for (id, best) in bests {
                try db.execute(
                    sql: """
                        INSERT INTO rolling_best (exercise_id, peak, reference_value, last_observation)
                        VALUES (?, ?, ?, ?)
                        ON CONFLICT(exercise_id) DO UPDATE SET
                            peak = excluded.peak,
                            reference_value = excluded.reference_value,
                            last_observation = excluded.last_observation
                        """,
                    arguments: [id, best.peak, best.referenceValue, best.lastObservation.timeIntervalSince1970]
                )
            }
        }
    }
}

public struct SQLiteSkillXPStore: SkillXPStore {
    private let database: FitnessXPDatabase

    public init(database: FitnessXPDatabase) {
        self.database = database
    }

    /// One transaction for the whole session, so a rejected duplicate writes
    /// nothing rather than leaving a session half-scored.
    public func append(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date
    ) async throws {
        guard !xpBySkill.isEmpty else { return }
        do {
            try await database.writer.write { db in
                for (skill, xp) in xpBySkill.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                    try db.execute(
                        sql: """
                            INSERT INTO xp_event (workout_id, skill, xp, kind, occurred_at)
                            VALUES (?, ?, ?, ?, ?)
                            """,
                        arguments: [
                            workoutID, skill.rawValue, xp, kind.rawValue,
                            occurredAt.timeIntervalSince1970
                        ]
                    )
                }
            }
        } catch let error as DatabaseError where error.resultCode == .SQLITE_CONSTRAINT {
            throw DuplicateXPAppend(workoutID: workoutID, kind: kind)
        }
    }

    public func totals() async throws -> [SkillTotals] {
        let sums: [String: [String: Double]] = try await database.writer.read { db in
            try Row.fetchAll(
                db,
                sql: "SELECT skill, kind, SUM(xp) AS total FROM xp_event GROUP BY skill, kind"
            ).reduce(into: [:]) { result, row in
                let skill: String = row["skill"]
                let kind: String = row["kind"]
                result[skill, default: [:]][kind] = row["total"]
            }
        }

        // Every skill, in grid order, including untrained ones: the grid is a
        // fixed fifteen tiles that never re-sorts.
        return Skill.allCases.map { skill in
            let forSkill = sums[skill.rawValue] ?? [:]
            return SkillTotals(
                skill: skill,
                earned: forSkill[XPKind.earned.rawValue] ?? 0,
                granted: forSkill[XPKind.granted.rawValue] ?? 0
            )
        }
    }
}

private func databaseQuestionMarks(count: Int) -> String {
    Array(repeating: "?", count: count).joined(separator: ", ")
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test 2>&1 | tail -3`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/FitnessXPPersistence/SQLiteStores.swift Tests/FitnessXPPersistenceTests/SQLiteStoresTests.swift
git commit -m "Persist rolling bests and the append-only XP ledger"
```

---

### Task 7: Exercise template cache

A workout touching eight exercises must not cost eight round trips inside the five-second acknowledgement budget.

**Files:**
- Create: `Sources/FitnessXPPersistence/SQLiteExerciseTemplateCache.swift`
- Test: `Tests/FitnessXPPersistenceTests/ExerciseTemplateCacheTests.swift`

**Interfaces:**
- Consumes: `FitnessXPDatabase`, `ExerciseTemplateProviding`, `HevyKit.HevyExerciseTemplate`, `HevyKit.HevyMuscleGroup`.
- Produces: `public struct SQLiteExerciseTemplateCache: ExerciseTemplateProviding` with `init(database:refresh:)` where `refresh` is `@Sendable () async throws -> [HevyExerciseTemplate]`.

- [ ] **Step 1: Write the failing test**

```swift
import FitnessXPServer
import Foundation
import HevyKit
import Testing

@testable import FitnessXPPersistence

@Suite("Exercise template cache")
struct ExerciseTemplateCacheTests {

    private func template(_ id: String) -> HevyExerciseTemplate {
        HevyExerciseTemplate(
            id: id,
            title: "Bench Press",
            type: "weight_reps",
            primaryMuscleGroup: .chest,
            secondaryMuscleGroups: [.triceps, .shoulders]
        )
    }

    @Test("A miss refreshes from the API and caches the result")
    func missRefreshes() async throws {
        let calls = Counter()
        let cache = SQLiteExerciseTemplateCache(
            database: try FitnessXPDatabase.inMemory(),
            refresh: { await calls.increment(); return [self.template("t1")] }
        )

        let first = try await cache.templates(forIDs: ["t1"])
        #expect(first["t1"]?.title == "Bench Press")
        #expect(first["t1"]?.primaryMuscleGroup == .chest)
        #expect(first["t1"]?.secondaryMuscleGroups == [.triceps, .shoulders])
        #expect(await calls.value == 1)
    }

    @Test("A hit does not call the API at all")
    func hitDoesNotRefresh() async throws {
        // The five-second acknowledgement budget is the whole reason this
        // cache exists.
        let calls = Counter()
        let cache = SQLiteExerciseTemplateCache(
            database: try FitnessXPDatabase.inMemory(),
            refresh: { await calls.increment(); return [self.template("t1")] }
        )

        _ = try await cache.templates(forIDs: ["t1"])
        _ = try await cache.templates(forIDs: ["t1"])
        #expect(await calls.value == 1)
    }

    @Test("Only genuinely missing IDs trigger a refresh")
    func partialMiss() async throws {
        let calls = Counter()
        let cache = SQLiteExerciseTemplateCache(
            database: try FitnessXPDatabase.inMemory(),
            refresh: {
                await calls.increment()
                return [self.template("t1"), self.template("t2")]
            }
        )

        _ = try await cache.templates(forIDs: ["t1", "t2"])
        let result = try await cache.templates(forIDs: ["t2"])
        #expect(result.count == 1)
        #expect(await calls.value == 1)
    }

    @Test("An ID Hevy does not return is simply absent, not an error")
    func unknownIDAbsent() async throws {
        // The adapter already skips exercises with no template and reports
        // them, so failing here would lose the rest of the session too.
        let cache = SQLiteExerciseTemplateCache(
            database: try FitnessXPDatabase.inMemory(),
            refresh: { [self.template("t1")] }
        )
        let result = try await cache.templates(forIDs: ["t9"])
        #expect(result.isEmpty)
    }
}

private actor Counter {
    private(set) var value = 0
    func increment() { value += 1 }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test 2>&1 | grep -E "error:" | head -3`
Expected: FAIL — `cannot find 'SQLiteExerciseTemplateCache' in scope`.

- [ ] **Step 3: Write the implementation**

```swift
import FitnessXPServer
import Foundation
import GRDB
import HevyKit

/// Exercise templates, cached in SQLite.
///
/// Attribution comes entirely from Hevy's standard template library, so every
/// scored exercise needs its template. Fetching them per workout would cost a
/// round trip per exercise inside a five-second budget; the whole library is
/// small and changes rarely, so it is fetched wholesale on a miss.
public struct SQLiteExerciseTemplateCache: ExerciseTemplateProviding {
    private let database: FitnessXPDatabase
    private let refresh: @Sendable () async throws -> [HevyExerciseTemplate]

    public init(
        database: FitnessXPDatabase,
        refresh: @escaping @Sendable () async throws -> [HevyExerciseTemplate]
    ) {
        self.database = database
        self.refresh = refresh
    }

    public func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        guard !ids.isEmpty else { return [:] }

        var found = try await read(ids: ids)
        let missing = ids.filter { found[$0] == nil }
        guard !missing.isEmpty else { return found }

        try await store(try await refresh())
        found = try await read(ids: ids)
        return found
    }

    private func read(ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        try await database.writer.read { db in
            let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ", ")
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT id, title, type, primary_muscle_group, secondary_muscle_groups
                    FROM exercise_template WHERE id IN (\(placeholders))
                    """,
                arguments: StatementArguments(ids)
            )
            return rows.reduce(into: [:]) { result, row in
                let id: String = row["id"]
                let secondaryRaw: String = row["secondary_muscle_groups"] ?? "[]"
                let secondary = (try? JSONDecoder().decode([String].self, from: Data(secondaryRaw.utf8))) ?? []
                let primaryRaw: String? = row["primary_muscle_group"]

                result[id] = HevyExerciseTemplate(
                    id: id,
                    title: row["title"],
                    type: row["type"],
                    primaryMuscleGroup: primaryRaw.map { HevyMuscleGroup(rawValue: $0) },
                    secondaryMuscleGroups: secondary.map { HevyMuscleGroup(rawValue: $0) }
                )
            }
        }
    }

    private func store(_ templates: [HevyExerciseTemplate]) async throws {
        let now = Date().timeIntervalSince1970
        try await database.writer.write { db in
            for template in templates {
                guard let id = template.id else { continue }
                let secondary = (template.secondaryMuscleGroups ?? []).map(\.rawValue)
                let encoded = String(
                    decoding: (try? JSONEncoder().encode(secondary)) ?? Data("[]".utf8),
                    as: UTF8.self
                )
                try db.execute(
                    sql: """
                        INSERT INTO exercise_template
                            (id, title, type, primary_muscle_group, secondary_muscle_groups, fetched_at)
                        VALUES (?, ?, ?, ?, ?, ?)
                        ON CONFLICT(id) DO UPDATE SET
                            title = excluded.title,
                            type = excluded.type,
                            primary_muscle_group = excluded.primary_muscle_group,
                            secondary_muscle_groups = excluded.secondary_muscle_groups,
                            fetched_at = excluded.fetched_at
                        """,
                    arguments: [
                        id, template.title, template.type,
                        template.primaryMuscleGroup?.rawValue, encoded, now
                    ]
                )
            }
        }
    }
}
```

**Note on `HevyMuscleGroup.rawValue`:** confirm the enum exposes `rawValue` for its `unknown(String)` case. If it does not, add a `public var rawValue: String` computed property to `HevyMuscleGroup` in `Sources/HevyKit/HevyModels.swift` returning the wire string for every case, and add a round-trip test asserting `HevyMuscleGroup(rawValue: g.rawValue) == g` for all cases including `.unknown("x")`.

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test 2>&1 | tail -3`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/FitnessXPPersistence/SQLiteExerciseTemplateCache.swift Tests/FitnessXPPersistenceTests/ExerciseTemplateCacheTests.swift
git commit -m "Cache exercise templates so ingest stays inside its budget"
```

---

### Task 8: Scoring workout processor

Replaces the logging processor in `Entrypoint.swift`. This is the task where a workout finally becomes XP.

**Files:**
- Create: `Sources/FitnessXPServer/ScoringWorkoutProcessor.swift`
- Test: `Tests/FitnessXPServerTests/ScoringWorkoutProcessorTests.swift`

**Interfaces:**
- Consumes: `HevyKit.WorkoutAdapter`, `FitnessXPCore.LiftingXP`, `RollingBestStore`, `SkillXPStore`, `ExerciseTemplateProviding`, `BodyweightConfiguration`.
- Produces: `public struct ScoringWorkoutProcessor: WorkoutProcessor` with `init(fetchWorkout:templates:rollingBests:xpStore:configuration:logger:)`, where `fetchWorkout` is `@Sendable (String) async throws -> HevyWorkout`.

- [ ] **Step 1: Write the failing test**

```swift
import FitnessXPCore
import Foundation
import HevyKit
import Testing

@testable import FitnessXPServer

private let config = BodyweightConfiguration(bodyMassKilograms: 80)

private struct StubTemplates: ExerciseTemplateProviding {
    let templates: [String: HevyExerciseTemplate]
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] { templates }
}

private func benchTemplate() -> HevyExerciseTemplate {
    HevyExerciseTemplate(
        id: "t1", title: "Bench Press", type: "weight_reps",
        primaryMuscleGroup: .chest, secondaryMuscleGroups: [.triceps]
    )
}

private func benchWorkout() -> HevyWorkout {
    HevyWorkout(
        id: "w1",
        startTime: "2026-09-01T10:00:00Z",
        exercises: [
            HevyExercise(title: "Bench Press", exerciseTemplateID: "t1", sets: [
                HevySet(type: .normal, weightKg: 100, reps: 5)
            ])
        ]
    )
}

private func makeProcessor(
    workout: HevyWorkout = benchWorkout(),
    xpStore: any SkillXPStore,
    rollingBests: any RollingBestStore = InMemoryRollingBestStore()
) -> ScoringWorkoutProcessor {
    ScoringWorkoutProcessor(
        fetchWorkout: { _ in workout },
        templates: StubTemplates(templates: ["t1": benchTemplate()]),
        rollingBests: rollingBests,
        xpStore: xpStore,
        configuration: config
    )
}

@Suite("Scoring workout processor")
struct ScoringWorkoutProcessorTests {

    @Test("A workout becomes XP against the right skills")
    func scoresWorkout() async throws {
        let xpStore = InMemorySkillXPStore()
        try await makeProcessor(xpStore: xpStore).process(workoutID: "w1")

        let totals = try await xpStore.totals()
        let chest = try #require(totals.first { $0.skill == .chest })
        let triceps = try #require(totals.first { $0.skill == .triceps })

        #expect(chest.earned > 0)
        // Secondary muscle groups pay 33% each.
        #expect(abs(triceps.earned / chest.earned - 0.33) < 0.001)
    }

    @Test("XP is recorded as earned, never granted")
    func recordsAsEarned() async throws {
        // Training earns; lamps and bonuses grant. The neglect bonus and pet
        // curve both read the earned column only.
        let xpStore = InMemorySkillXPStore()
        try await makeProcessor(xpStore: xpStore).process(workoutID: "w1")

        let chest = try #require(try await xpStore.totals().first { $0.skill == .chest })
        #expect(chest.granted == 0)
    }

    @Test("Rolling bests are persisted for the next session")
    func persistsRollingBests() async throws {
        let bests = InMemoryRollingBestStore()
        try await makeProcessor(xpStore: InMemorySkillXPStore(), rollingBests: bests).process(workoutID: "w1")

        let stored = try await bests.bests(forExerciseIDs: ["t1"])
        // Epley on 100kg x 5 = 100 * (1 + 5/30) = 116.67
        #expect(abs((stored["t1"]?.peak ?? 0) - 116.666) < 0.01)
    }

    @Test("Previous rolling bests set the intensity denominator")
    func usesPreviousBests() async throws {
        // A lighter session against a heavy previous best must score less than
        // the same session with no history.
        let withHistory = InMemoryRollingBestStore()
        try await withHistory.save([
            "t1": .init(peak: 200, referenceValue: 200, lastObservation: Date())
        ])

        let historyStore = InMemorySkillXPStore()
        try await makeProcessor(xpStore: historyStore, rollingBests: withHistory).process(workoutID: "w1")

        let freshStore = InMemorySkillXPStore()
        try await makeProcessor(xpStore: freshStore).process(workoutID: "w1")

        let withHistoryXP = try #require(try await historyStore.totals().first { $0.skill == .chest }).earned
        let freshXP = try #require(try await freshStore.totals().first { $0.skill == .chest }).earned
        #expect(withHistoryXP < freshXP)
    }

    @Test("A workout that scores nothing writes nothing and does not throw")
    func emptyWorkoutIsNotAnError() async throws {
        // A cardio-only Hevy entry is legitimate, not a failure to retry.
        let xpStore = InMemorySkillXPStore()
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in HevyWorkout(id: "w1", exercises: []) },
            templates: StubTemplates(templates: [:]),
            rollingBests: InMemoryRollingBestStore(),
            xpStore: xpStore,
            configuration: config
        )

        try await processor.process(workoutID: "w1")
        #expect(try await xpStore.totals().allSatisfy { $0.total == 0 })
    }

    @Test("A fetch failure propagates so the ledger marks it failed")
    func fetchFailurePropagates() async throws {
        // Fail loudly: a Hevy outage must be retryable, not silently dropped.
        struct Boom: Error {}
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in throw Boom() },
            templates: StubTemplates(templates: [:]),
            rollingBests: InMemoryRollingBestStore(),
            xpStore: InMemorySkillXPStore(),
            configuration: config
        )

        await #expect(throws: Boom.self) {
            try await processor.process(workoutID: "w1")
        }
    }

    @Test("Processing the same workout twice throws rather than double-scoring")
    func doubleScoringRejected() async throws {
        let xpStore = InMemorySkillXPStore()
        let processor = makeProcessor(xpStore: xpStore)

        try await processor.process(workoutID: "w1")
        await #expect(throws: DuplicateXPAppend.self) {
            try await processor.process(workoutID: "w1")
        }
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test 2>&1 | grep -E "error:" | head -3`
Expected: FAIL — `cannot find 'ScoringWorkoutProcessor' in scope`.

- [ ] **Step 3: Write the implementation**

```swift
import FitnessXPCore
import Foundation
import HevyKit
import Logging

/// Fetch, adapt, score, append. The seam the receiver was built around.
public struct ScoringWorkoutProcessor: WorkoutProcessor {
    private let fetchWorkout: @Sendable (String) async throws -> HevyWorkout
    private let templates: any ExerciseTemplateProviding
    private let rollingBests: any RollingBestStore
    private let xpStore: any SkillXPStore
    private let configuration: BodyweightConfiguration
    private let liftingConstants: LiftingXP.Constants
    private let logger: Logger

    public init(
        fetchWorkout: @escaping @Sendable (String) async throws -> HevyWorkout,
        templates: any ExerciseTemplateProviding,
        rollingBests: any RollingBestStore,
        xpStore: any SkillXPStore,
        configuration: BodyweightConfiguration,
        liftingConstants: LiftingXP.Constants = .default,
        logger: Logger = Logger(label: "fitness-xp.scoring")
    ) {
        self.fetchWorkout = fetchWorkout
        self.templates = templates
        self.rollingBests = rollingBests
        self.xpStore = xpStore
        self.configuration = configuration
        self.liftingConstants = liftingConstants
        self.logger = logger
    }

    public func process(workoutID: String) async throws {
        let workout = try await fetchWorkout(workoutID)

        let templateIDs = (workout.exercises ?? []).compactMap(\.exerciseTemplateID)
        let templatesByID = try await templates.templates(forIDs: Array(Set(templateIDs)))

        let adapted = WorkoutAdapter.adapt(
            workout: workout,
            templates: templatesByID,
            configuration: configuration
        )

        for skipped in adapted.skipped {
            logger.warning("Exercise not scored", metadata: [
                "workoutID": .string(workoutID),
                "exercise": .string(skipped.exerciseTitle),
                "reason": .string(skipped.reason)
            ])
        }
        if !adapted.unmappedMuscleGroups.isEmpty {
            // Not noise: this is how a wrong mapping decision gets found.
            logger.info("Muscle groups with no skill", metadata: [
                "workoutID": .string(workoutID),
                "groups": .string(adapted.unmappedMuscleGroups.map(\.rawValue).joined(separator: ", "))
            ])
        }

        guard !adapted.exercises.isEmpty else {
            logger.info("Workout scored nothing", metadata: ["workoutID": .string(workoutID)])
            return
        }

        // Attach stored rolling bests so intensity is measured against real
        // history rather than only this session.
        let ids = adapted.exercises.map(\.id)
        let stored = try await rollingBests.bests(forExerciseIDs: ids)
        let exercises = adapted.exercises.map { exercise in
            LiftingXP.Exercise(
                id: exercise.id,
                sets: exercise.sets,
                attribution: exercise.attribution,
                rollingBest: stored[exercise.id]
            )
        }

        let occurredAt = workout.endDate ?? workout.startDate ?? Date()
        let result = try LiftingXP.calculate(
            exercises: exercises,
            at: occurredAt,
            constants: liftingConstants
        )

        for unrecognised in result.unrecognisedSets {
            logger.warning("Unrecognised set type", metadata: [
                "workoutID": .string(workoutID),
                "exercise": .string(unrecognised.exerciseID),
                "setIndex": .stringConvertible(unrecognised.setIndex),
                "type": .string(unrecognised.rawType)
            ])
        }

        // XP first, then rolling bests. If the append is rejected as a
        // duplicate, the bests must not have moved either.
        try await xpStore.append(
            workoutID: workoutID,
            xpBySkill: result.xpBySkill,
            kind: .earned,
            occurredAt: occurredAt
        )
        try await rollingBests.save(result.rollingBestsByExerciseID)

        logger.info("Workout scored", metadata: [
            "workoutID": .string(workoutID),
            "skills": .stringConvertible(result.xpBySkill.count),
            "totalXP": .stringConvertible(Int(result.xpBySkill.values.reduce(0, +)))
        ])
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test 2>&1 | tail -3`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/FitnessXPServer/ScoringWorkoutProcessor.swift Tests/FitnessXPServerTests/ScoringWorkoutProcessorTests.swift
git commit -m "Score ingested workouts into the XP ledger"
```

---

### Task 9: Levels endpoint

The app's read path. Without this the XP is invisible.

**Files:**
- Modify: `Sources/FitnessXPServer/WebhookRouter.swift`
- Create: `Sources/FitnessXPServer/SkillsResponse.swift`
- Test: `Tests/FitnessXPServerTests/SkillsRouteTests.swift`

**Interfaces:**
- Consumes: `SkillXPStore`, `SkillTotals`, `FitnessXPCore.LevelCurve`.
- Produces:
  - `public struct SkillResponse: Codable, Sendable` with `skill`, `displayName`, `level`, `earnedXP`, `grantedXP`, `totalXP`, `xpToNextLevel`, `progress`.
  - `public struct SkillsResponse: Codable, Sendable` with `skills: [SkillResponse]`, `totalLevel: Int`.
  - `WebhookRouter.build(ingest:webhookPath:xpStore:readAPIKey:logger:)` — new parameters.

- [ ] **Step 1: Write the failing test**

```swift
import FitnessXPCore
import Foundation
import Hummingbird
import HummingbirdTesting
import Testing

@testable import FitnessXPServer

@Suite("Skills route")
struct SkillsRouteTests {

    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private func makeApplication(xpStore: any SkillXPStore) -> some ApplicationProtocol {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: Self.webhookSecret),
            ledger: InMemoryIngestLedger(),
            processor: NoProcessor(),
            archive: InMemoryRawBodyArchive(),
            runner: ImmediateBackgroundRunner()
        )
        return Application(router: WebhookRouter.build(
            ingest: ingest,
            webhookPath: "/webhooks/hevy",
            xpStore: xpStore,
            readAPIKey: Self.readKey
        ))
    }

    @Test("Skills are returned in fixed grid order with levels")
    func returnsSkills() async throws {
        let store = InMemorySkillXPStore()
        try await store.append(
            workoutID: "w1",
            xpBySkill: [.chest: Double(LevelCurve.xp(forLevel: 40))],
            kind: .earned,
            occurredAt: Date()
        )

        try await makeApplication(xpStore: store).test(.router) { client in
            try await client.execute(
                uri: "/skills", method: .get, headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .ok)
                let decoded = try JSONDecoder().decode(
                    SkillsResponse.self, from: Data(buffer: response.body)
                )
                // Fixed order, never re-sorted: the grid relies on it.
                #expect(decoded.skills.map(\.skill) == Skill.allCases.map(\.rawValue))
                let chest = try #require(decoded.skills.first { $0.skill == "chest" })
                #expect(chest.level == 40)
                #expect(chest.displayName == "Chest")
            }
        }
    }

    @Test("Total level sums every skill")
    func totalLevel() async throws {
        let store = InMemorySkillXPStore()
        try await makeApplication(xpStore: store).test(.router) { client in
            try await client.execute(
                uri: "/skills", method: .get, headers: [.authorization: Self.readKey]
            ) { response in
                let decoded = try JSONDecoder().decode(
                    SkillsResponse.self, from: Data(buffer: response.body)
                )
                // Fifteen skills at level 1.
                #expect(decoded.totalLevel == Skill.allCases.count)
            }
        }
    }

    @Test("The endpoint requires its own key")
    func requiresAuthentication() async throws {
        // It exposes personal training history on a public host.
        try await makeApplication(xpStore: InMemorySkillXPStore()).test(.router) { client in
            try await client.execute(uri: "/skills", method: .get) { response in
                #expect(response.status == .unauthorized)
            }
            try await client.execute(
                uri: "/skills", method: .get, headers: [.authorization: "wrong-key-entirely-here"]
            ) { response in
                #expect(response.status == .unauthorized)
            }
        }
    }

    @Test("The webhook secret does not open the read endpoint")
    func webhookSecretIsNotAReadKey() async throws {
        // Separate credentials: Hevy holds one of them, and it should not be
        // able to read training history.
        try await makeApplication(xpStore: InMemorySkillXPStore()).test(.router) { client in
            try await client.execute(
                uri: "/skills", method: .get, headers: [.authorization: Self.webhookSecret]
            ) { response in
                #expect(response.status == .unauthorized)
            }
        }
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test 2>&1 | grep -E "error:" | head -3`
Expected: FAIL — extra arguments `xpStore`, `readAPIKey`.

- [ ] **Step 3: Write `SkillsResponse.swift`**

```swift
import FitnessXPCore
import Foundation

public struct SkillResponse: Codable, Sendable, Equatable {
    public let skill: String
    public let displayName: String
    public let level: Int
    public let earnedXP: Double
    public let grantedXP: Double
    public let totalXP: Double
    /// Nil at 99.
    public let xpToNextLevel: Int?
    /// Progress through the current level, 0 to 1. The tile's progress ring.
    public let progress: Double

    public init(totals: SkillTotals) {
        let total = Int(totals.total.rounded(.down))
        self.skill = totals.skill.rawValue
        self.displayName = totals.skill.displayName
        self.level = totals.level
        self.earnedXP = totals.earned
        self.grantedXP = totals.granted
        self.totalXP = totals.total
        self.xpToNextLevel = LevelCurve.xpToNextLevel(fromXP: total)
        self.progress = LevelCurve.progressThroughLevel(fromXP: total)
    }
}

public struct SkillsResponse: Codable, Sendable, Equatable {
    public let skills: [SkillResponse]
    /// Sum of all fifteen levels. Maximum 1,485 — not the spec's 1,386, which
    /// predates the forearms skill.
    public let totalLevel: Int

    public init(totals: [SkillTotals]) {
        self.skills = totals.map(SkillResponse.init(totals:))
        self.totalLevel = totals.reduce(0) { $0 + $1.level }
    }
}
```

- [ ] **Step 4: Add the route**

In `WebhookRouter.build`, change the signature and add the route before `return router`:

```swift
public static func build(
    ingest: WebhookIngestService,
    webhookPath: String,
    xpStore: any SkillXPStore,
    readAPIKey: String,
    logger: Logger = Logger(label: "fitness-xp.http")
) -> Router<BasicRequestContext> {
```

```swift
// Separate credential from the webhook secret: Hevy holds that one, and it
// has no business reading training history.
let readAuthenticator = WebhookAuthenticator(expectedHeader: readAPIKey)

router.get("/skills") { request, _ -> Response in
    guard readAuthenticator.verify(header: request.headers[.authorization]) == .authenticated else {
        return Response(status: .unauthorized)
    }
    let payload = SkillsResponse(totals: try await xpStore.totals())
    var buffer = ByteBuffer()
    try buffer.writeJSONEncodable(payload)
    return Response(
        status: .ok,
        headers: [.contentType: "application/json"],
        body: .init(byteBuffer: buffer)
    )
}
```

- [ ] **Step 5: Run the test to verify it passes**

Run: `swift test 2>&1 | tail -3`
Expected: PASS. Existing `WebhookRouteTests` will need the two new arguments adding to their `WebhookRouter.build` calls — pass `xpStore: InMemorySkillXPStore()` and `readAPIKey: "test-read-key-at-least-32-characters"`.

- [ ] **Step 6: Commit**

```bash
git add Sources/FitnessXPServer Tests/FitnessXPServerTests
git commit -m "Expose current levels over HTTP for the app to read"
```

---

### Task 10: Wire the executable and deploy

**Files:**
- Modify: `Sources/fitness-xp-server/Entrypoint.swift`
- Modify: `Sources/FitnessXPServer/ServerConfiguration.swift`
- Create: `Dockerfile`
- Create: `fly.toml`
- Modify: `README.md`
- Test: `Tests/FitnessXPServerTests/ServerConfigurationTests.swift` (extend)

**Interfaces:**
- Consumes: everything above.
- Produces: a deployable server.

- [ ] **Step 1: Extend configuration with the failing test**

Add to `ServerConfigurationTests.swift`:

```swift
@Test("Body mass is required and must be a positive weight")
func bodyMassRequired() {
    // Bodyweight exercises are scored against it, so a wrong or missing value
    // silently mis-scores every pull-up — permanently.
    #expect(throws: ServerConfiguration.ConfigurationError.self) {
        try ServerConfiguration.fromEnvironment(environment())
    }
    #expect(throws: ServerConfiguration.ConfigurationError.self) {
        try ServerConfiguration.fromEnvironment(environment(extra: ["BODY_MASS_KG": "0"]))
    }
    #expect(throws: ServerConfiguration.ConfigurationError.self) {
        try ServerConfiguration.fromEnvironment(environment(extra: ["BODY_MASS_KG": "heavy"]))
    }
}

@Test("A valid body mass and read key are read")
func bodyMassAndReadKey() throws {
    let configuration = try ServerConfiguration.fromEnvironment(environment(extra: [
        "BODY_MASS_KG": "82.5",
        "READ_API_KEY": "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2",
        "DATABASE_PATH": "/data/fitnessxp.sqlite"
    ]))
    #expect(configuration.bodyMassKilograms == 82.5)
    #expect(configuration.databasePath == "/data/fitnessxp.sqlite")
}
```

Update the existing `environment(...)` helper in that file to include `BODY_MASS_KG` and `READ_API_KEY` by default so the other tests keep passing:

```swift
private func environment(
    key: String? = "hevy-key",
    secret: String? = strongSecret,
    extra: [String: String] = [:]
) -> [String: String] {
    var environment: [String: String] = [
        "BODY_MASS_KG": "80",
        "READ_API_KEY": "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    ]
    environment.merge(extra) { _, new in new }
    if let key { environment["HEVY_API_KEY"] = key }
    if let secret { environment["HEVY_WEBHOOK_SECRET"] = secret }
    return environment
}
```

The `bodyMassRequired` test calls `environment()` which now supplies a valid value, so change its first assertion to remove it explicitly:

```swift
var withoutBodyMass = environment()
withoutBodyMass["BODY_MASS_KG"] = nil
#expect(throws: ServerConfiguration.ConfigurationError.self) {
    try ServerConfiguration.fromEnvironment(withoutBodyMass)
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `swift test 2>&1 | grep -E "error:" | head -3`
Expected: FAIL — no member `bodyMassKilograms`.

- [ ] **Step 3: Extend `ServerConfiguration`**

Add stored properties `public let bodyMassKilograms: Double`, `public let readAPIKey: String`, `public let databasePath: String` to the struct and its `init`, then inside `fromEnvironment` before the `return`:

```swift
let bodyMassRaw = try required(
    "BODY_MASS_KG",
    "Bodyweight exercises are scored against it. Set your body mass in kilograms."
)
guard let bodyMass = Double(bodyMassRaw), bodyMass.isFinite, bodyMass > 0 else {
    throw ConfigurationError.invalid(
        variable: "BODY_MASS_KG",
        reason: "'\(bodyMassRaw)' is not a positive weight in kilograms"
    )
}

let readKey = try required(
    "READ_API_KEY",
    "The app sends it to read your levels. Use a long random value, different from the webhook secret."
)
```

and pass `bodyMassKilograms: bodyMass`, `readAPIKey: readKey`, `databasePath: environment["DATABASE_PATH"] ?? "./fitnessxp.sqlite"` to the initialiser.

- [ ] **Step 4: Rewrite the executable's wiring**

Replace the `HevyWorkoutProcessor` block in `Entrypoint.swift` with:

```swift
let database: FitnessXPDatabase
do {
    database = try FitnessXPDatabase(path: configuration.databasePath)
} catch {
    logger.critical("Cannot open the database at \(configuration.databasePath): \(error)")
    exit(74) // EX_IOERR
}

let ledger = SQLiteIngestLedger(database: database)
let templateCache = SQLiteExerciseTemplateCache(database: database) {
    try await hevy.allExerciseTemplates()
}
let processor = ScoringWorkoutProcessor(
    fetchWorkout: { try await hevy.workout(id: $0) },
    templates: templateCache,
    rollingBests: SQLiteRollingBestStore(database: database),
    xpStore: SQLiteSkillXPStore(database: database),
    configuration: BodyweightConfiguration(bodyMassKilograms: configuration.bodyMassKilograms),
    logger: logger
)
```

Delete the `InMemoryIngestLedger` line, add `import FitnessXPPersistence`, and pass `xpStore: SQLiteSkillXPStore(database: database)` and `readAPIKey: configuration.readAPIKey` to `WebhookRouter.build`.

- [ ] **Step 5: Verify the whole suite and a real boot**

```bash
swift test 2>&1 | tail -3
HEVY_API_KEY=dummy \
HEVY_WEBHOOK_SECRET='Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8' \
BODY_MASS_KG=80 \
READ_API_KEY='read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2' \
DATABASE_PATH=/tmp/fitnessxp-smoke.sqlite \
PORT=8129 swift run fitness-xp-server &
sleep 3
curl -s -o /dev/null -w 'health %{http_code}\n' http://127.0.0.1:8129/health
curl -s -o /dev/null -w 'skills-noauth %{http_code}\n' http://127.0.0.1:8129/skills
curl -s -H 'Authorization: read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2' http://127.0.0.1:8129/skills | head -c 300
kill %1
```

Expected: `health 200`, `skills-noauth 401`, and JSON listing fifteen skills at level 1.

- [ ] **Step 6: Write the Dockerfile**

```dockerfile
# Build
FROM swift:6.2.4-jammy AS build
WORKDIR /build
# libsqlite3-dev is GRDB's only system requirement.
RUN apt-get update && apt-get install -y libsqlite3-dev && rm -rf /var/lib/apt/lists/*
COPY Package.swift Package.resolved ./
RUN swift package resolve
COPY Sources ./Sources
RUN swift build -c release --product fitness-xp-server

# Run
FROM swift:6.2.4-jammy-slim
RUN apt-get update && apt-get install -y libsqlite3-0 ca-certificates \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY --from=build /build/.build/release/fitness-xp-server .
# The volume is mounted here; the database must live on it or every deploy
# would lose all training history.
ENV DATABASE_PATH=/data/fitnessxp.sqlite
ENV WEBHOOK_ARCHIVE_DIR=/data/webhook-archive
EXPOSE 8080
CMD ["./fitness-xp-server"]
```

- [ ] **Step 7: Write `fly.toml`**

```toml
app = "fitness-xp"
primary_region = "lhr"
kill_signal = "SIGTERM"
kill_timeout = 300

[build]
  dockerfile = "Dockerfile"

[env]
  PORT = "8080"

[http_service]
  internal_port = 8080
  force_https = true
  # Never scale to zero: a webhook arriving at a stopped machine would wait on
  # a cold start inside Hevy's five-second budget.
  auto_stop_machines = "off"
  min_machines_running = 1

[[http_service.checks]]
  interval = "30s"
  timeout = "5s"
  grace_period = "10s"
  method = "GET"
  path = "/health"

# One writer, one volume. SQLite does not tolerate two machines on one file.
[[mounts]]
  source = "fitness_xp_data"
  destination = "/data"
```

- [ ] **Step 8: Deploy**

```bash
fly launch --no-deploy --name fitness-xp
fly volumes create fitness_xp_data --size 1 --region lhr
fly secrets set \
  HEVY_API_KEY='…' \
  HEVY_WEBHOOK_SECRET='Bearer …' \
  READ_API_KEY='…' \
  BODY_MASS_KG='109'
fly deploy
fly logs
```

Then register the webhook at `hevy.com/settings?developer` with URL
`https://fitness-xp.fly.dev/webhooks/hevy` and the authorization header set to
the exact `HEVY_WEBHOOK_SECRET` value.

- [ ] **Step 9: Verify against a real workout**

Log a short real workout in Hevy. Expected in `fly logs`: `Workout scored` with
a non-zero `totalXP`. Then:

```bash
curl -s -H 'Authorization: <READ_API_KEY>' https://fitness-xp.fly.dev/skills | jq '.totalLevel'
```

Expected: greater than 15.

- [ ] **Step 10: Update the README and commit**

Add `BODY_MASS_KG`, `READ_API_KEY` and `DATABASE_PATH` to the environment table in `README.md`, document `GET /skills`, and note that the Fly app must not scale to zero.

```bash
git add Sources Dockerfile fly.toml README.md Tests
git commit -m "Wire the scoring pipeline and deploy to Fly"
```

---

## Self-Review

**Spec coverage.** This plan implements the spec's build-order steps 1 and 2 for
lifting, plus the persistence half of step 4. Deliberately out of scope, and
carried in `HANDOVER.md` instead: decay, muscle memory, the comeback/neglect/
bonus-weekend multipliers, drops and lamps, the collection log, HealthKit-fed
cardio, flexibility and prayer, and notifications. The cardio maths already
exists and is tested but has no HealthKit source until the app plan.

**Known deviation from the spec.** Body mass reaches the server through
configuration rather than HealthKit. The spec keeps Health data on the phone;
a single number typed once is the smallest thing that unblocks bodyweight
scoring without moving Health data server-side. Revisit if body mass needs to
track a real trend.

**Type consistency.** `resolveLoad` returns `LoadResolution` (Task 1) and is
consumed in Task 2. `AdaptedWorkout` (Task 2) is consumed in Task 8.
`RollingBestStore`, `SkillXPStore` and `ExerciseTemplateProviding` (Task 3) are
implemented in Tasks 5–7 and consumed in Task 8. `SkillTotals` (Task 3) is
consumed in Task 9. `WebhookRouter.build` gains two parameters in Task 9 and
existing callers are updated in the same task.

**Resolved evidence risk.** Task 0 contradicted the original guessed bodyweight
strings, so Task 1 now uses the live account's exact values. The mapping remains
lenient by design: any future unknown type is visibly unscored rather than
guessed.
