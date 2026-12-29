import IronroadCore

/// What `GET /operator/summary` says about `owner`: the checks made of the
/// live server at every release, in one answer. The commands in
/// `docs/operations/production-runbook.md` read these names.
struct OperatorSummary: Encodable {
    struct Workout: Encodable {
        let id: String
        let totalXP: Double
    }

    struct Item: Encodable {
        let id: String
        let isEquipped: Bool
    }

    /// How many entries the two Energy feeds hold for the phone to read.
    struct EnergyFeeds: Encodable {
        let workoutDebits: Int
        /// Never more than the feed itself gives at once.
        let xpChallenges: Int
    }

    let skillCount: Int
    let totalLevel: Int
    /// Nil before the first workout.
    let latestWorkout: Workout?
    let equipment: [Item]
    let energyFeeds: EnergyFeeds
    /// Everything `GET /sync` says.
    let sync: WorkoutSyncPayload
    /// Whether every store a write route needs was wired when the server started.
    let writeStoresReady: Bool
}
