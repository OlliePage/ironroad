import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("The page an exercise is set up on")
struct ExercisePageTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()
    private let now = Date(timeIntervalSince1970: 1_798_459_200)
    private let swim = WorkoutRecordingKind(activity: .swimming, isIndoor: true)
    private let run = WorkoutRecordingKind(activity: .running, isIndoor: false)

    private func past(_ id: String, daysAgo: Double, metres: Double, minutes: Double, isIndoor: Bool?) -> RunHistoryItem {
        .init(id: id, recordID: nil, title: "", startedAt: now.addingTimeInterval(-daysAgo * 86_400), activeSeconds: minutes * 60, raceSeconds: minutes * 60 + 120,
              distanceMetres: metres, hasTrack: false, source: "ironroad", isIndoor: isIndoor)
    }

    @Test("It says who finds out how far it was")
    func whoMeasures() {
        #expect(ExercisePageCopy.measuring(run, on: "iPhone", measures: true) == "Your iPhone measures the distance.")
        let treadmill = WorkoutRecordingKind(activity: .running, isIndoor: true)
        #expect(ExercisePageCopy.measuring(treadmill, on: "iPhone", measures: true) == "Keep your iPhone on you. It measures the distance by your steps.")
        #expect(ExercisePageCopy.measuring(treadmill, on: "iPhone", measures: true, byHeart: true)
            == "Keep your iPhone on you to count your steps. With none, your heart rate moves you.")
        #expect(ExercisePageCopy.measuring(treadmill, on: "iPhone", measures: false) == "Your iPhone times the run. Enter the distance when you finish.")
        #expect(ExercisePageCopy.measuring(swim, on: "iPhone", measures: true) == "Your iPhone times the swim. Enter the distance when you finish.")
        #expect(ExercisePageCopy.measuring(.init(activity: .cycling, isIndoor: false), on: "iPad", measures: false)
            == "Your iPad times the ride. Enter the distance when you finish.")
    }

    @Test("Last time is the last of the same kind, in its own unit")
    func lastTime() {
        let history = [past("treadmill", daysAgo: 1, metres: 3_000, minutes: 20, isIndoor: true), past("road", daysAgo: 7, metres: 5_200, minutes: 29, isIndoor: false)]
        let last = ExercisePageCopy.last(run, in: history)
        #expect(last?.id == "road")
        #expect(last.map { ExercisePageCopy.lastTime($0, kind: run, now: now, calendar: calendar) } == "Last time, 21 December: 5.2 km in 29 min")
        #expect(ExercisePageCopy.lastTime(past("pool", daysAgo: 7, metres: 1_200, minutes: 28, isIndoor: true), kind: swim, now: now, calendar: calendar)
            == "Last time, 21 December: 1,200 m in 28 min")
    }

    @Test("An older server's runs are still the runs outdoors")
    func anOlderServer() {
        let history = [past("old", daysAgo: 2, metres: 5_000, minutes: 28, isIndoor: nil)]
        #expect(ExercisePageCopy.last(run, in: history)?.id == "old")
        #expect(ExercisePageCopy.last(.init(activity: .running, isIndoor: true), in: history) == nil)
    }
}
