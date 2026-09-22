import Foundation
import Testing

@testable import IronroadCore

@Suite("Diary outings")
struct DiaryOutingsTests {

    private static let morning = Date(timeIntervalSince1970: 1_790_000_000)

    private func set(
        workout: String = "w1",
        started: Date? = DiaryOutingsTests.morning,
        ended: Date = DiaryOutingsTests.morning.addingTimeInterval(3_600),
        exercise: Int = 0,
        index: Int = 0,
        title: String,
        type: String,
        setType: String = "normal",
        metres: Double? = nil,
        seconds: Double? = nil
    ) -> DiarySetEvidence {
        DiarySetEvidence(
            workoutID: workout, startedAt: started, occurredAt: ended,
            exerciseIndex: exercise, setIndex: index,
            templateID: "t-\(title)", title: title, templateType: type,
            primaryMuscleGroup: "cardio", isCustom: false, setType: setType,
            weightKilograms: nil, repetitions: nil,
            durationSeconds: seconds, distanceMetres: metres
        )
    }

    private func outing(
        _ id: String,
        _ kind: DiaryOutingKind,
        from start: TimeInterval,
        to end: TimeInterval,
        metres: Double? = nil,
        ascent: Double? = nil,
        source: DiaryOutingSource = .health
    ) -> DiaryOutingEvidence {
        DiaryOutingEvidence(
            id: id, source: source, kind: kind,
            startedAt: Self.morning.addingTimeInterval(start),
            endedAt: Self.morning.addingTimeInterval(end),
            durationSeconds: end - start, distanceMetres: metres, ascentMetres: ascent
        )
    }

    // MARK: - Hevy cardio exercises become outings

    @Test("A Hevy Running exercise sums its working sets into one running outing ending at the workout's end")
    func runningExercise() {
        let outings = DiaryOutings.fromHevy(sets: [
            set(index: 0, title: "Running", type: "distance_duration", metres: 2_500, seconds: 750),
            set(index: 1, title: "Running", type: "distance_duration", metres: 2_500, seconds: 750)
        ])
        #expect(outings.count == 1)
        let run = outings[0]
        #expect(run.kind == .running)
        #expect(run.source == .hevy)
        #expect(run.distanceMetres == 5_000)
        #expect(run.durationSeconds == 1_500)
        #expect(run.endedAt == Self.morning.addingTimeInterval(3_600))
        #expect(run.startedAt == Self.morning)
        #expect(run.id == "hevy:w1:running")
    }

    @Test("Treadmill is a run at running pace, a walk at walking pace, and a walk when no distance was logged")
    func treadmillClassification() {
        let quick = DiaryOutings.fromHevy(sets: [
            set(title: "Treadmill", type: "distance_duration", metres: 5_000, seconds: 5 * 330)
        ])
        #expect(quick.map(\.kind) == [.running])

        let slow = DiaryOutings.fromHevy(sets: [
            set(title: "Treadmill", type: "distance_duration", metres: 5_000, seconds: 5 * 540)
        ])
        #expect(slow.map(\.kind) == [.walking])

        let noDistance = DiaryOutings.fromHevy(sets: [
            set(title: "Treadmill", type: "distance_duration", metres: nil, seconds: 1_200)
        ])
        #expect(noDistance.map(\.kind) == [.walking])
    }

    @Test("Warm-up cardio sets count for nothing")
    func warmUpsIgnored() {
        let outings = DiaryOutings.fromHevy(sets: [
            set(title: "Rowing Machine", type: "distance_duration", setType: "warmup", metres: 500, seconds: 150)
        ])
        #expect(outings.isEmpty)
    }

    @Test("Yoga, Pilates and Stretching duration exercises become mobility outings")
    func mobilityExercises() {
        let outings = DiaryOutings.fromHevy(sets: [
            set(exercise: 0, title: "Yoga", type: "duration", seconds: 1_800),
            set(exercise: 1, title: "Stretching", type: "duration", seconds: 600),
            set(exercise: 2, title: "Pilates", type: "duration", seconds: 900)
        ])
        #expect(Set(outings.map(\.kind)) == [.yoga, .stretching, .pilates])
        #expect(outings.first { $0.kind == .yoga }?.durationSeconds == 1_800)
    }

    @Test("Two Walking exercises in one workout make one walking outing")
    func sameKindInOneWorkoutMerges() {
        let outings = DiaryOutings.fromHevy(sets: [
            set(exercise: 0, title: "Walking", type: "distance_duration", metres: 1_000, seconds: 600),
            set(exercise: 2, title: "Walking", type: "distance_duration", metres: 1_500, seconds: 900)
        ])
        #expect(outings.count == 1)
        #expect(outings[0].distanceMetres == 2_500)
        #expect(outings[0].durationSeconds == 1_500)
    }

    @Test("Lifts, custom templates and unknown cardio titles make no outing")
    func nonCardioIgnored() {
        var custom = set(title: "Running", type: "distance_duration", metres: 5_000, seconds: 1_500)
        custom = DiarySetEvidence(
            workoutID: custom.workoutID, startedAt: custom.startedAt, occurredAt: custom.occurredAt,
            exerciseIndex: 0, setIndex: 0, templateID: "custom", title: "Running",
            templateType: "distance_duration", primaryMuscleGroup: "cardio", isCustom: true,
            setType: "normal", weightKilograms: nil, repetitions: nil,
            durationSeconds: 1_500, distanceMetres: 5_000
        )
        let outings = DiaryOutings.fromHevy(sets: [
            custom,
            set(exercise: 1, title: "Bench Press (Barbell)", type: "weight_reps"),
            set(exercise: 2, title: "Spinning", type: "duration", seconds: 1_800)
        ])
        #expect(outings.isEmpty)
    }

    @Test("A workout without a start time spans its cardio duration back from its end")
    func missingStartUsesDuration() {
        let outings = DiaryOutings.fromHevy(sets: [
            set(started: nil, title: "Swimming", type: "distance_duration", metres: 1_000, seconds: 1_200)
        ])
        #expect(outings.first?.startedAt == Self.morning.addingTimeInterval(3_600 - 1_200))
    }

    // MARK: - One activity counts once

    @Test("A Health run inside a Hevy running outing merges, keeping the larger distance and the larger ascent")
    func crossSourceMerge() {
        let health = outing("h1", .running, from: 0, to: 1_800, metres: 5_100, ascent: 40)
        let hevy = outing("hevy:w1:running", .running, from: -300, to: 2_400, metres: 5_000, source: .hevy)
        let merged = DiaryOutings.merged([hevy, health])
        #expect(merged.count == 1)
        #expect(merged[0].distanceMetres == 5_100)
        #expect(merged[0].ascentMetres == 40)
        #expect(merged[0].id == "h1")
    }

    @Test("Outings of different families never merge, however they overlap")
    func differentFamiliesStayApart() {
        let merged = DiaryOutings.merged([
            outing("yoga", .yoga, from: 0, to: 1_800),
            outing("walk", .walking, from: 0, to: 1_800, metres: 2_000)
        ])
        #expect(merged.count == 2)
    }

    @Test("A stretch inside a yoga practice is the same mobility outing")
    func mobilityFamilyMerges() {
        let merged = DiaryOutings.merged([
            outing("yoga", .yoga, from: 0, to: 2_400),
            outing("stretch", .stretching, from: 1_800, to: 2_100)
        ])
        #expect(merged.count == 1)
        #expect(merged[0].kind == .yoga)
        #expect(merged[0].durationSeconds == 2_400)
    }

    @Test("Runs that only touch at the edges stay separate")
    func smallOverlapStaysSeparate() {
        let merged = DiaryOutings.merged([
            outing("a", .running, from: 0, to: 1_800, metres: 5_000),
            outing("b", .running, from: 1_700, to: 3_500, metres: 5_000)
        ])
        #expect(merged.count == 2)
    }

    @Test("Kinds group into on foot, water and mobility, each with its duplicate family")
    func kindGroups() {
        #expect(DiaryOutingKind.onFoot == [.running, .walking, .hiking])
        #expect(DiaryOutingKind.water == [.swimming, .rowing, .paddling])
        #expect(DiaryOutingKind.mobility == [.yoga, .pilates, .stretching, .mindAndBody])
        #expect(DiaryOutingKind.walking.family == DiaryOutingKind.running.family)
        #expect(DiaryOutingKind.yoga.family == DiaryOutingKind.mindAndBody.family)
        #expect(DiaryOutingKind.rowing.family != DiaryOutingKind.swimming.family)
    }
}
