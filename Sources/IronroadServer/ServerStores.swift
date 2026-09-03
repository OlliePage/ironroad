/// Every store `ServerComposition` needs to wire a server together.
///
/// `IronroadPersistence` depends on `IronroadServer`, never the reverse, so
/// this type can name only store *protocols* — never a concrete `SQLite*`
/// type. Production assembles this from SQLite-backed stores; a QA server
/// assembles it from stores that run on an injected clock. Both hand the
/// identical shape to `ServerComposition`, so neither wiring can drift from
/// the other.
public struct ServerStores: Sendable {
    public let ingestLedger: any IngestLedger
    public let skillXP: any SkillXPStore
    public let workoutScores: any WorkoutScoreStore
    public let exerciseTemplates: any ExerciseTemplateProviding
    public let workoutHistory: any WorkoutHistoryStore
    public let skillLedger: any SkillLedgerStore
    public let equipment: any EquipmentStore
    public let workoutEnergyDebits: any WorkoutEnergyDebitStore
    public let workoutEnergyXP: any WorkoutEnergyXPStore
    public let workoutEnergyXPTimeouts: any WorkoutEnergyXPTimeoutStore

    public init(
        ingestLedger: any IngestLedger,
        skillXP: any SkillXPStore,
        workoutScores: any WorkoutScoreStore,
        exerciseTemplates: any ExerciseTemplateProviding,
        workoutHistory: any WorkoutHistoryStore,
        skillLedger: any SkillLedgerStore,
        equipment: any EquipmentStore,
        workoutEnergyDebits: any WorkoutEnergyDebitStore,
        workoutEnergyXP: any WorkoutEnergyXPStore,
        workoutEnergyXPTimeouts: any WorkoutEnergyXPTimeoutStore
    ) {
        self.ingestLedger = ingestLedger
        self.skillXP = skillXP
        self.workoutScores = workoutScores
        self.exerciseTemplates = exerciseTemplates
        self.workoutHistory = workoutHistory
        self.skillLedger = skillLedger
        self.equipment = equipment
        self.workoutEnergyDebits = workoutEnergyDebits
        self.workoutEnergyXP = workoutEnergyXP
        self.workoutEnergyXPTimeouts = workoutEnergyXPTimeouts
    }
}
