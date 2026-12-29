import Foundation
import Testing
@testable import IronroadCore

@Suite("The exercises there are to record")
struct WorkoutKindTests {
    @Test("Five exercises, each outdoors and in the gym, and what each is called")
    func tenOfThem() {
        let all = WorkoutRecordingKind.exercises
        #expect(all.map { $0[0].family } == ["Run", "Walk", "Cycle", "Swim", "Row"])
        #expect(all.map { $0.map(\.choice) } == [
            ["Outdoors", "Treadmill"], ["Outdoors", "Treadmill"], ["Outdoors", "Gym bike"], ["Open water", "Pool"], ["Outdoors", "Machine"],
        ])
        #expect(all.map { $0.map(\.name) } == [
            ["Outdoor run", "Treadmill run"], ["Outdoor walk", "Treadmill walk"], ["Outdoor cycle", "Gym bike"],
            ["Open water swim", "Pool swim"], ["Outdoor row", "Rowing machine"],
        ])
        #expect(all.map { $0.map(\.isMeasured) } == [[true, false], [true, false], [true, false], [false, false], [true, false]])
        #expect(all.map { $0.map(\.countsSteps) } == [[false, true], [false, true], [false, false], [false, false], [false, false]])
        #expect(all.map { $0.map(\.hasRoad) } == [[true, true], [true, true], [true, true], [false, false], [true, true]])
    }

    @Test("Hevy's own runs, rides, swims and rows are these, and a bench press is none of them")
    func hevysOwnAreThese() {
        let names = ["AC1BB830", "243710DE", "33EDD7DB", "D8F7F851", "213AB238", "7FD2EC3E", "B60A678F", "0222DB42", "79D0BB3A"]
            .map { WorkoutRecordingKind(templateID: $0)?.name }
        #expect(names == ["Outdoor run", "Treadmill run", "Outdoor walk", "Outdoor cycle", "Gym bike", "Gym bike", "Pool swim", "Rowing machine", nil])
    }

    @Test("Every one of them has its picture in the app")
    func everyKindHasAPicture() {
        let pictures = WorkoutRecordingKind.exercises.flatMap { $0 }.map(\.pictureTemplateID)
        #expect(pictures.allSatisfy { !ExerciseArtworkCoverage.needsArtwork(templateID: $0) } && Set(pictures).count == 8)
    }

    @Test("Each is told by the speed its own sport uses")
    func eachHasItsSpeed() {
        func words(_ metres: Double, _ minutes: Double, _ activity: ActivityType) -> String {
            JourneyKit.kit(for: activity).pace.words(minutes * 60 / metres * 1_000)
        }
        #expect(words(5_000, 27.5, .running) == "5:30 /km" && words(3_000, 30, .walking) == "10:00 /km")
        #expect(words(20_000, 50, .cycling) == "24.0 km/h" && words(20_000, 42.25, .cycling) == "28.4 km/h")
        #expect(words(2_000, 8, .rowing) == "2:00 /500 m")
        #expect(words(1_200, 28, .swimming) == "2:20 /100 m")
    }
}
