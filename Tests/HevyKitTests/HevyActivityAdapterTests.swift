import Foundation
import IronroadCore
import Testing
@testable import HevyKit

private let end = Date(timeIntervalSince1970: 1_758_283_200)

private func template(_ id: String, _ title: String, type: String = "distance_duration",
                      custom: Bool = false) -> HevyExerciseTemplate {
    HevyExerciseTemplate(id: id, title: title, type: type, primaryMuscleGroup: .cardio,
                         secondaryMuscleGroups: [], isCustom: custom)
}

private func workout(_ exercises: [HevyExercise]) -> HevyWorkout {
    HevyWorkout(id: "w", startTime: "2026-09-19T09:30:00Z", endTime: "2026-09-19T11:00:00Z", exercises: exercises)
}

@Suite("Hevy activity adapter")
struct HevyActivityAdapterTests {

    private let rowing = template("0222DB42", "Rowing Machine")

    private func records(_ exercises: [HevyExercise], templates: [HevyExerciseTemplate]) -> [ActivityRecord] {
        HevyActivityAdapter.rows(
            workout: workout(exercises), workoutID: "w", occurredAt: end,
            templates: Dictionary(uniqueKeysWithValues: templates.map { ($0.id!, $0) })
        ).map(\.record)
    }

    @Test func theNineteenSeptemberRowBecomesOneRecord() throws {
        let result = records([
            HevyExercise(title: "Bench", exerciseTemplateID: "t1", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
            HevyExercise(title: "Rowing Machine", exerciseTemplateID: "0222DB42",
                         sets: [HevySet(type: .normal, distanceMeters: 1000, durationSeconds: 300)]),
        ], templates: [rowing])
        let row = try #require(result.first)
        #expect(result.count == 1)
        #expect(row.recordID == "hevy-w-1")
        #expect(row.activity == .rowing)
        #expect(row.distanceMetres == 1000 && row.activeSeconds == 300)
        #expect(row.elapsedSeconds == nil)
        #expect(row.windowIsExact == false)
        #expect(row.windowEnd == end && row.occurredAt == end)
    }

    @Test func mappingIsByTemplateIDNotTitle() {
        let impostor = template("CUSTOM1", "Rowing Machine")
        #expect(records([HevyExercise(title: "Rowing Machine", exerciseTemplateID: "CUSTOM1",
                                      sets: [HevySet(type: .normal, distanceMeters: 1000, durationSeconds: 300)])],
                        templates: [impostor]).isEmpty)
    }

    @Test func customTemplateNeverMaps() {
        let custom = template("0222DB42", "Rowing Machine", custom: true)
        #expect(records([HevyExercise(title: "Row", exerciseTemplateID: "0222DB42",
                                      sets: [HevySet(type: .normal, distanceMeters: 1000, durationSeconds: 300)])],
                        templates: [custom]).isEmpty)
    }

    @Test func setsAggregatePerEntryExcludingWarmups() throws {
        let row = try #require(records([HevyExercise(title: "Row", exerciseTemplateID: "0222DB42", sets: [
            HevySet(type: .warmup, distanceMeters: 250, durationSeconds: 90),
            HevySet(type: .normal, distanceMeters: 500, durationSeconds: 110),
            HevySet(type: .normal, distanceMeters: 500, durationSeconds: 115),
        ])], templates: [rowing]).first)
        #expect(row.distanceMetres == 1000)
        #expect(row.activeSeconds == 225)
    }

    @Test func aMissingFigureOnAnyCountedSetLeavesItUnknown() throws {
        let row = try #require(records([HevyExercise(title: "Row", exerciseTemplateID: "0222DB42", sets: [
            HevySet(type: .normal, distanceMeters: 500, durationSeconds: 110),
            HevySet(type: .normal, durationSeconds: 115),
        ])], templates: [rowing]).first)
        #expect(row.distanceMetres == nil)
        #expect(row.activeSeconds == 225)
    }

    @Test func anInvalidSetMakesTheRowInvalidNotSmaller() throws {
        let row = try #require(records([HevyExercise(title: "Row", exerciseTemplateID: "0222DB42", sets: [
            HevySet(type: .normal, distanceMeters: 500, durationSeconds: 110),
            HevySet(type: .normal, distanceMeters: -100, durationSeconds: 115),
        ])], templates: [rowing]).first)
        #expect(row.distanceMetres?.isNaN == true)
        let score = try ActivityScoring.score(row.evidence(), version: .v6)
        #expect(score.method == .invalid && score.explanation == .invalidMeasurement)
    }

    @Test func twoRowsInOneSessionStayDistinct() {
        let result = records([
            HevyExercise(title: "Row", exerciseTemplateID: "0222DB42", sets: [HevySet(type: .normal, distanceMeters: 1000, durationSeconds: 300)]),
            HevyExercise(title: "Row", exerciseTemplateID: "0222DB42", sets: [HevySet(type: .normal, distanceMeters: 1000, durationSeconds: 300)]),
        ], templates: [rowing])
        #expect(result.map(\.recordID) == ["hevy-w-0", "hevy-w-1"])
    }

    @Test func durationTemplatesCarryDurationOnly() throws {
        let hiit = template("023947AB", "HIIT", type: "duration")
        let row = try #require(records([HevyExercise(title: "HIIT", exerciseTemplateID: "023947AB",
                                                    sets: [HevySet(type: .normal, durationSeconds: 1200)])],
                                       templates: [hiit]).first)
        #expect(row.activity == .intervals && row.activeSeconds == 1200 && row.distanceMetres == nil)
    }

    @Test func stairFloorsAreNotDistance() throws {
        let floors = template("4377A52B", "Stair Machine (Floors)", type: "floors_duration")
        let row = try #require(records([HevyExercise(title: "Stairs", exerciseTemplateID: "4377A52B",
                                                    sets: [HevySet(type: .normal, distanceMeters: 30, durationSeconds: 600)])],
                                       templates: [floors]).first)
        #expect(row.distanceMetres == nil && row.activeSeconds == 600)
    }

    @Test func anEntryWithOnlyWarmupsProducesNoRecord() {
        #expect(records([HevyExercise(title: "Row", exerciseTemplateID: "0222DB42",
                                      sets: [HevySet(type: .warmup, distanceMeters: 500, durationSeconds: 120)])],
                        templates: [rowing]).isEmpty)
    }

    @Test func everyMappedTemplateIsStandardInTheCapturedLibrary() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("qa/fixtures/exercise-templates.json")
        let text = try String(contentsOf: url, encoding: .utf8)
        for id in HevyActivityAdapter.activityByTemplateID.keys {
            #expect(text.contains("\"\(id)\""), "\(id) is not in the captured template library")
        }
    }

    /// Q3 (owner, 27 Sep 2026): previously-unmapped templates score as
    /// general cardio at a moderate flat rate by time, not left unscored.
    @Test func previouslyUnmappedTemplatesScoreAsGeneralCardio() throws {
        let airBike = template("43573BB8", "Air Bike", type: "duration")
        let row = try #require(records([HevyExercise(title: "Air Bike", exerciseTemplateID: "43573BB8",
                                                    sets: [HevySet(type: .normal, durationSeconds: 600)])],
                                       templates: [airBike]).first)
        #expect(row.activity == .mixedCardio && row.activeSeconds == 600)
        let score = try ActivityScoring.score(row.evidence(), version: .v6)
        #expect(score.method == .durationEstimate)
    }

    /// A distance_duration-typed general-cardio template (Ski Erg, Sled
    /// Push, Bear Crawl, Burpee Broad Jumps) still scores by time only:
    /// `.mixedCardio` has no reference speed, so the scorer never takes the
    /// distance path even though the row carries a distance figure.
    @Test func generalCardioIgnoresDistanceEvenWhenRecorded() throws {
        let skiErg = template("5D99A2FA", "Ski Erg", type: "distance_duration")
        let row = try #require(records([HevyExercise(title: "Ski Erg", exerciseTemplateID: "5D99A2FA",
                                                    sets: [HevySet(type: .normal, distanceMeters: 1000, durationSeconds: 300)])],
                                       templates: [skiErg]).first)
        #expect(row.activity == .mixedCardio && row.distanceMetres == 1000)
        let score = try ActivityScoring.score(row.evidence(), version: .v6)
        #expect(score.method == .durationEstimate)
    }

    /// A recumbent bike is always indoors, so D1 prices it by effort or time,
    /// as it does the same ride recorded in Health. Hevy's plain "Cycling"
    /// may be a road ride, so its distance still counts.
    @Test func aRecumbentBikesOwnDistanceIsNotScored() throws {
        func record(_ id: String, _ title: String) throws -> ActivityRecord {
            try #require(records([HevyExercise(title: title, exerciseTemplateID: id,
                                               sets: [HevySet(type: .normal, distanceMeters: 7_500, durationSeconds: 900)])],
                                 templates: [template(id, title)]).first)
        }
        let recumbent = try record("7FD2EC3E", "Recumbent Bike")
        #expect(recumbent.distanceMetres == nil && recumbent.activeSeconds == 900)
        #expect(try ActivityScoring.score(recumbent.evidence(), version: .v7).method == .durationEstimate)
        let road = try record("D8F7F851", "Cycling")
        #expect(road.distanceMetres == 7_500)
        #expect(try ActivityScoring.score(road.evidence(), version: .v7).method == .performanceDistance)
    }
}
