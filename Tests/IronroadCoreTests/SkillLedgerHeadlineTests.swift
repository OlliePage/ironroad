import Foundation
import Testing

@testable import IronroadCore

/// What a row of a skill's XP history is called, on iPhone and Watch.
@Suite("Skill history headlines")
struct SkillLedgerHeadlineTests {
    @Test("Each kind of row is called by what earned it", arguments: [
        (row("w", exercise: "Bench Press (Barbell)"), "Bench Press (Barbell)"),
        // An activity kept inside a Hevy workout has its own name; one only Apple Health recorded has none to give.
        (row("activity-hevy-w-3", title: "Running", parent: "w"), "Running"),
        (row("activity-health-1", title: "Running"), "Recorded activity"),
        (row("derived-1", title: "Health session"), "Health workout"),
        (row("w", title: "Granted XP", kind: "granted"), "Granted XP"),
        (row("night", title: "Nightly atrophy", kind: SkillLedgerEntryKind.decay), "Atrophy"),
        (row("w", title: "Muscle memory · Push", kind: SkillLedgerEntryKind.muscleMemory), "Muscle memory · Push"),
        (row("key", title: "Award adjustment", kind: SkillLedgerEntryKind.awardAdjustment), "Award adjustment"),
        (row("key", title: "Progression adjustment", kind: SkillLedgerEntryKind.projectionAdjustment), "Progression adjustment"),
        (row("key", title: "Decay adjustment", kind: SkillLedgerEntryKind.decayAdjustment), "Decay adjustment"),
        (row("key", title: "Balance adjustment", kind: SkillLedgerEntryKind.balanceAdjustment), "Balance adjustment"),
        (row("w", title: "Push"), "Workout XP"),
    ])
    func names(_ entry: SkillLedgerEntryPayload, _ headline: String) {
        #expect(entry.headline(for: .chest) == headline)
    }

    /// An Apple Health award is named by the one skill it paid.
    @Test("Mindful minutes and mobility are never called a workout")
    func healthSessions() {
        #expect(row("derived-1").headline(for: .prayer) == "Mindful session")
        #expect(row("derived-1").headline(for: .flexibility) == "Mobility session")
        #expect(row("derived-1", kind: "granted").headline(for: .prayer) == "Granted XP")
    }

    @Test("An Energy check keeps its own name whatever kind the server gives it")
    func energyCheck() {
        let check = RecoveryEnergyCheckPayload(id: "c", checkedAt: .init(timeIntervalSince1970: 0), source: "phone",
            fromTier: nil, toTier: .normal, toBalance: 60, xpChange: 120, levelKept: false)
        #expect(row("w", kind: "earned", check: check).headline(for: .chest) == "Energy check")
    }
}

private func row(_ workout: String, title: String = "Push", kind: String = "earned", exercise: String? = nil,
                 parent: String? = nil, check: RecoveryEnergyCheckPayload? = nil) -> SkillLedgerEntryPayload {
    .init(id: "row", workoutID: workout, workoutTitle: title, occurredAt: .init(timeIntervalSince1970: 0),
          exerciseIndex: exercise == nil ? nil : 0, exerciseTitle: exercise, setCount: 0, xp: 1, kind: kind,
          detailsAvailable: exercise != nil, parentWorkoutID: parent, energyCheck: check)
}
