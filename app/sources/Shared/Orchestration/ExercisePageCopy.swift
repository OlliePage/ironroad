import Foundation
import IronroadCore

/// The words of the page an exercise is set up on, before START.
public enum ExercisePageCopy {
    /// "Your iPhone measures the distance.", or who does where it cannot. `byHeart` where a heart can be heard, which moves
    /// the player if no steps are counted.
    public static func measuring(_ kind: WorkoutRecordingKind, on device: String, measures: Bool, byHeart: Bool = false) -> String {
        if measures, kind.isMeasured { return "Your \(device) measures the distance." }
        if measures, kind.countsSteps, byHeart { return "Keep your \(device) on you to count your steps. With none, your heart rate moves you." }
        if measures, kind.countsSteps { return "Keep your \(device) on you. It measures the distance by your steps." }
        // A gym's bike is paid by its watts, so they are worth a look before getting off.
        let asked = kind.isIndoor && kind.activity == .cycling ? "distance and watts" : "distance"
        return "Your \(device) times the \(RunCopy.outing(kind.activity)). Enter the \(asked) when you finish."
    }

    /// "Last time, 21 December: 1,200 m in 28 min".
    public static func lastTime(_ item: RunHistoryItem, kind: WorkoutRecordingKind, now: Date, calendar: Calendar) -> String {
        let far = kind.activity.isToldInMetres ? RunCopy.metres(item.distanceMetres) : RaceWords.kilometres(item.distanceMetres)
        return "Last time, \(RaceWords.day(item.startedAt, now: now, calendar: calendar)): \(far) in \(max(1, Int((item.activeSeconds / 60).rounded()))) min"
    }

    /// The newest of this kind. A treadmill run is not the last run outdoors.
    public static func last(_ kind: WorkoutRecordingKind, in history: [RunHistoryItem]) -> RunHistoryItem? { own(kind, in: history).first }

    /// An older server does not say which were indoors, and then they are all taken as outdoors, as they were.
    public static func own(_ kind: WorkoutRecordingKind, in history: [RunHistoryItem]) -> [RunHistoryItem] {
        history.filter { ($0.isIndoor ?? false) == kind.isIndoor }
    }

    static var all: [String] {
        WorkoutRecordingKind.exercises.joined().flatMap { kind in
            [kind.name, kind.choice, kind.family, measuring(kind, on: "iPhone", measures: true), measuring(kind, on: "iPhone", measures: true, byHeart: true),
             measuring(kind, on: "iPad", measures: false)]
        } + [lastTime(.init(id: "", recordID: nil, title: "", startedAt: Date(timeIntervalSince1970: 1_798_394_400), activeSeconds: 1_680, raceSeconds: 1_700,
                            distanceMetres: 1_200, hasTrack: false, source: ""), kind: .init(activity: .swimming, isIndoor: true),
                      now: Date(timeIntervalSince1970: 0), calendar: .current)]
    }
}
