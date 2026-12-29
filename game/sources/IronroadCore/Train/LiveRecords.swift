import Foundation

/// The records of a workout in progress: which logged sets beat one, and what
/// the next has to beat. Worked out again from the start each time, so a set
/// taken back or made a warm-up leaves no trace. Without the server's marks a
/// lift has none, and neither has one never done before, nor one with no weight.
public struct LiveRecords: Equatable, Sendable {
    private var marksByGroup: [String: LiftRecordMarks] = [:]
    private var groups: [UUID: String] = [:]
    private var hitsByRow: [UUID: [LiftRecordHit]] = [:]
    /// The set that first took a lift past the player's own weight.
    private var pastBodyWeight: Set<UUID> = []

    public init(_ workout: LiveWorkout) {
        var loads: [UUID: LiftLoadKind] = [:]
        for block in workout.blocks {
            guard let own = workout.figures.exercises.first(where: { $0.templateID == block.templateID }), let load = own.entryKind.recordLoad,
                  let standing = own.marks?.standing else { continue }
            loads[block.id] = load
            groups[block.id] = standing.group
            marksByGroup[standing.group] = standing
        }
        // In the order they were done, which is not always the workout's. Sets
        // of one instant keep their places.
        let logged = workout.blocks.flatMap { block in block.rows.compactMap { row in row.loggedAt.map { (block.id, row, $0) } } }
            .enumerated().sorted { ($0.element.2, $0.offset) < ($1.element.2, $1.offset) }.map(\.element)
        for (block, row, _) in logged {
            guard let group = groups[block], let marks = marksByGroup[group], let load = loads[block] else { continue }
            let set = LiftRecordSet(type: row.set.kind, weightKilograms: row.set.weightKilograms, repetitions: row.set.repetitions.map(Double.init),
                                    load: load)
            let hits = LiftRecordRules.hits(set, against: marks)
            guard !hits.isEmpty else {
                marksByGroup[group]?.take(set)
                continue
            }
            hitsByRow[row.id] = hits
            if load == .load, let own = workout.figures.player.bodyMassKilograms, let heaviest = hits.first(where: { $0.kind == .heaviestWeight }),
               heaviest.figure > own, heaviest.previous <= own { pastBodyWeight.insert(row.id) }
            marksByGroup[group]?.take(set)
        }
    }

    /// As they stand now.
    public func marks(for block: UUID) -> LiftRecordMarks? { groups[block].flatMap { marksByGroup[$0] } }

    /// In order of importance. A row with any has a rosette.
    public func hits(for row: UUID) -> [LiftRecordHit] { hitsByRow[row] ?? [] }

    /// The one line said of a set. More than the player's own weight happens
    /// about once in a lift's life, so it goes before the records.
    public func line(for row: UUID) -> RecordLine? {
        guard let first = hits(for: row).first else { return nil }
        if pastBodyWeight.contains(row) { return .moreThanYouWeigh(kilograms: first.weightKilograms) }
        return .record(first.kind, figure: first.figure, load: first.load)
    }

    /// The repetitions the rosette hangs over on the strip of the set in hand.
    public static func rosette(_ workout: LiveWorkout, through: Int) -> Int? {
        guard let current = workout.current, let set = workout.row(current)?.set, !set.isWarmUp, let weight = set.weightKilograms,
              let marks = LiveRecords(workout).marks(for: current.block), let block = workout.block(current.block),
              let load = workout.figures.exercises.first(where: { $0.templateID == block.templateID })?.entryKind.recordLoad else { return nil }
        return LiftRecordRules.rosetteRepetitions(weightKilograms: weight, load: load, marks: marks, through: through)
    }
}

/// What the pill at the top says of a set.
public enum RecordLine: Equatable, Sendable {
    /// Kilograms, below nothing for help, or repetitions for `mostReps`.
    case record(LiftRecordKind, figure: Double, load: LiftLoadKind = .load)
    case moreThanYouWeigh(kilograms: Double)

    fileprivate var name: String {
        switch self {
        case .record(let kind, _, _): kind.rawValue
        case .moreThanYouWeigh: "moreThanYouWeigh"
        }
    }

    fileprivate var figure: Double {
        switch self {
        case .record(_, let figure, _): figure
        case .moreThanYouWeigh(let kilograms): kilograms
        }
    }
}

extension LiveWorkout {
    /// How many records this workout has said so far.
    public var recordsSaid: Int { announced?.count ?? 0 }

    /// What to say of a set just logged, and remembers that it has been said:
    /// taken back and logged again, only a better figure is said twice.
    mutating public func announceRecord(_ row: RowReference) -> RecordLine? {
        guard let line = LiveRecords(self).line(for: row.row) else { return nil }
        let key = "\(row.row.uuidString)|\(line.name)"
        if let said = announced?[key], said >= line.figure { return nil }
        announced = (announced ?? [:]).merging([key: line.figure]) { $1 }
        return line
    }
}
