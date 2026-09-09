import IronroadCore

public extension ProjectionRunReceipt {
    func payload() throws -> ProjectionRunPayload {
        try ProjectionRunPayload(runID: runID, workoutsReplayed: workoutsReplayed,
            levelsChanged: Dictionary(uniqueKeysWithValues: levelsChanged.map { skill, levels in
                (skill.rawValue, .init(before: levels.before, after: levels.after))
            }))
    }
}
