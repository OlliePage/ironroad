extension SkillLedgerEntryPayload {
    /// What a row of `skill`'s XP history is called: the exercise, or else what
    /// kind of thing paid it.
    public func headline(for skill: Skill) -> String {
        if let exerciseTitle { return exerciseTitle }
        if energyCheck != nil { return "Energy check" }
        switch kind.lowercased() {
        case SkillLedgerEntryKind.muscleMemory, SkillLedgerEntryKind.projectionAdjustment,
             SkillLedgerEntryKind.awardAdjustment, SkillLedgerEntryKind.decayAdjustment,
             SkillLedgerEntryKind.balanceAdjustment: return workoutTitle
        case SkillLedgerEntryKind.decay: return "Atrophy"
        case "granted": return "Granted XP"
        default: break
        }
        // A run logged in Hevy has its own name; one that only Apple Health
        // recorded has nothing else to be named by (owner decision 6).
        if ActivityAwards.isActivityAwardID(workoutID) {
            return parentWorkoutID != nil ? workoutTitle : "Recorded activity"
        }
        switch healthAwardKind(for: skill) {
        case .mindfulSession: return "Mindful session"
        case .mobilitySession: return "Mobility session"
        case .recordedWorkout: return "Health workout"
        case nil: return "Workout XP"
        }
    }

    /// Only an earned award without an exercise can be a Health award; the
    /// row's own skill is the one the award paid.
    public func healthAwardKind(for skill: Skill) -> HealthAwardKind? {
        guard exerciseIndex == nil, kind.lowercased() == "earned" else { return nil }
        return DerivedAwards.healthAwardKind(awardID: workoutID, skills: [skill])
    }
}
