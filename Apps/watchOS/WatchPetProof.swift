#if DEBUG
import IronroadCore
import SwiftUI

/// `--ironroad-train-state WatchPet`: the board of a result that won a pet, on
/// the real screen, with nothing raised and no box, so that the line is in view.
struct WatchPetProof: View {
    static let isRequested: Bool = {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: "--ironroad-train-state").map { arguments.dropFirst($0 + 1).first == "WatchPet" } ?? false
    }()

    @ObservedObject var coordinator: WatchNotificationCoordinator
    @State private var id = UUID()

    var body: some View {
        NavigationStack {
            WatchWorkoutOutcomeScreen(presentation: .canonical(.init(item: .outcome(Self.outcome), generation: 0, id: id)),
                                      coordinator: coordinator, onAction: { _ in })
        }
    }

    private static let outcome: WorkoutOutcomePayload = {
        let date = Date(timeIntervalSince1970: 1_798_569_120)
        let award = WorkoutOutcomeSkillAward(skill: .chest, xpAwarded: 12_450, totalXPBefore: 185_000, totalXPAfter: 197_450, levelBefore: 56, levelAfter: 56)
        return WorkoutOutcomePayload(
            schemaVersion: 2, id: "evt_0123456789abcdef0123456789abcdef", source: .hevy, sourceWorkoutID: "push-a", workoutID: "push-a",
            workoutTitle: "Push A", occurredAt: date, finalizedAt: date,
            energyXP: .init(status: .neutralUnavailable, tier: nil, multiplierNumerator: 1, multiplierDenominator: 1),
            totalXP: 12_450, totalLevelBefore: 612, totalLevelAfter: 612, skillAwards: [award], reward: nil,
            presentation: .init(contentVersion: 1, category: .workoutSummary, categoryIdentifier: .workoutSummary, title: "Workout complete!",
                                body: "12,450 XP earned from Push A.", iconToken: .skill(.chest), actionIdentifier: .viewWorkout,
                                actionTitle: "View workout", route: .workoutOutcome),
            seenAt: date, petWins: [.chest])
    }()
}
#endif
