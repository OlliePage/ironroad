#if DEBUG
import Foundation
import IronroadCore

extension TrainFixture.Board {
    /// The lift whose page an iPhone's board is of. The iPad's is a row of its own list.
    var lift: LiftRecordPayload? {
        switch self {
        case .liftPage: LiftPageBoards.pushdown
        case .liftPageOnce: LiftPageBoards.once
        default: nil
        }
    }
}

/// A lift with a history, whose name takes two lines, and one done a single time.
enum LiftPageBoards {
    private typealias Day = (ended: Date, sets: [(kilograms: Double, repetitions: Double)])

    /// Evening in London, on a day of late 2026.
    private static func day(_ month: Int, _ day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London") ?? .gmt
        return calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 18, minute: 32)) ?? .distantPast
    }

    /// The newest first. The page's four records are the best of these.
    private static let days: [Day] = [
        (day(12, 10), [(41.25, 6), (42.5, 3), (40, 7)]), (day(12, 3), [(40, 9), (40, 8), (40, 7)]),
        (day(11, 26), [(40, 8), (41.25, 5), (37.5, 7)]),
    ]
    private static let first: [Day] = [(day(12, 10), [(40, 10), (40, 9), (40, 8)])]

    static let pushdown = lift("Reverse Grip Triceps Pushdown", "8B5BED30", .triceps, days, records: [
        record(.oneRepMax, 52, (40, 9), day(12, 3), over: 50.7), record(.heaviestWeight, 42.5, (42.5, 3), day(12, 10), over: 41.25),
        record(.mostReps, 6, (41.25, 6), day(12, 10), over: 5), record(.biggestSet, 360, (40, 9), day(12, 3), over: 320),
    ])
    static let once = lift("Incline Bench Press", "50DFDFAB", .chest, first, records: [])

    static func history(of record: LiftRecordPayload) -> LiftSessionsPayload {
        LiftSessionsPayload(skill: record.skill, key: record.key, name: record.name, sessions: (record.key == once.key ? first : days).map { day in
            LiftSessionPayload(workoutID: "sample-\(day.ended.timeIntervalSince1970)", endedAt: day.ended, sets: day.sets.map {
                LiftSessionSetPayload(mark: nil, loadKind: .load, weightKilograms: $0.kilograms, repetitions: $0.repetitions)
            })
        })
    }

    static func record(_ kind: LiftRecordKind, _ figure: Double, _ set: (kilograms: Double, repetitions: Double), _ date: Date,
                       over previous: Double?) -> LiftStandingRecordPayload {
        .init(kind: kind.rawValue, figure: figure, weightKilograms: set.kilograms, repetitions: set.repetitions, reachedAt: date,
              workoutID: "sample-\(date.timeIntervalSince1970)", previousFigure: previous)
    }

    private static func lift(_ name: String, _ id: String, _ skill: Skill, _ days: [Day],
                             records: [LiftStandingRecordPayload]) -> LiftRecordPayload {
        let sets = days.flatMap(\.sets), next = LiftMilestones.next(.sessions, after: days.count)
        return LiftRecordPayload(
            key: "movement:\(name.lowercased())", name: name, skill: skill,
            variants: [.init(templateID: id, title: name, mark: nil, sessions: days.count)], sessions: days.count, workingSets: sets.count,
            repetitions: Int(sets.reduce(0) { $0 + $1.repetitions }),
            bestEstimatedOneRepMaxKilograms: sets.compactMap { LiftRecordRules.oneRepMax(weightKilograms: $0.kilograms, repetitions: $0.repetitions) }.max(),
            lifetimeVolumeKilograms: sets.reduce(0) { $0 + $1.kilograms * $1.repetitions }, firstLoggedAt: days.last?.ended, milestones: [],
            nextMilestone: .init(unit: .sessions, threshold: next, remaining: next - days.count, progress: Double(days.count) / Double(next)),
            standingRecords: records)
    }
}
#endif
