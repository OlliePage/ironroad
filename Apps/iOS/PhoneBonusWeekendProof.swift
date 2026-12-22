#if DEBUG
import Foundation
import IronroadCore
import SwiftUI

/// Render the real Home and receipt components without a server, account or
/// notification side effects. --bonus-weekend-off and --bonus-weekend-receipt
/// select the other two acceptance captures.
struct PhoneBonusWeekendProof: View {
    static let launchArgument = "--ironroad-bonus-weekend-proof"
    static var isRequested: Bool { CommandLine.arguments.contains(launchArgument) }
    @StateObject private var fixture = BonusWeekendProofFixture()
    var body: some View {
        VStack(spacing: 0) {
            Text(CommandLine.arguments.contains("--bonus-weekend-receipt") ? "WORKOUT" : "HOME")
                .font(IronroadStyle.gameFont(size: 26)).foregroundStyle(IronroadStyle.header).padding(12)
            if CommandLine.arguments.contains("--bonus-weekend-receipt") {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Saturday training").font(IronroadStyle.gameFont(size: 24))
                    Text("165 XP").font(IronroadStyle.gameFont(size: 32))
                    PhoneWorkoutXPContext(debit: .init(workoutID: "bonus-proof", startedAt: fixture.now.addingTimeInterval(-3600),
                        occurredAt: fixture.now, title: "Saturday training", cost: 12, formulaVersion: 1),
                        outcome: .init(status: .applied, preWorkoutBalance: 100, tier: .freshLegs,
                            multiplier: .init(numerator: 11, denominator: 10), formulaVersion: 1,
                            baseXP: 150, awardedXP: 165, finalizationPolicy: .energyEvidence),
                        bonuses: SessionBonus.earned(weekend: fixture.weekend, comeback: nil))
                    Text("Your original bonus weekend result is kept with this workout.")
                        .font(IronroadStyle.font(.body, size: 14))
                    Spacer()
                }.padding(16).foregroundStyle(IronroadStyle.figure)
            } else {
                PhoneHomeScreen(viewModel: fixture.skills, settings: fixture.settings, energyStore: fixture.energy,
                    history: fixture.history, syncStatus: fixture.sync, unseenOutcomeCount: 0, openOutcomeInbox: {},
                    refreshWorkoutProgress: {})
            }
        }.background(IronroadStyle.background).preferredColorScheme(.dark)
    }
}
@MainActor private final class BonusWeekendProofFixture: ObservableObject {
    let now = Date()
    let weekend: BonusWeekend
    let settings: ConnectionSettings
    let skills: SkillGridViewModel
    let energy: RecoveryEnergyStore
    let history: PhoneAdventureLogViewModel
    let sync: PhoneWorkoutSyncStatusViewModel
    init() {
        let weekend = BonusWeekend(startsAt: Date().addingTimeInterval(-3600))
        self.weekend = weekend
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://bonus-proof.invalid"
        settings.readKey = "isolated-bonus-proof"
        self.settings = settings
        self.skills = .bonusWeekendReview(CommandLine.arguments.contains("--bonus-weekend-off") ? nil : weekend)
        self.energy = .preview(snapshot: .initial())
        let cacheRoot = FileManager.default.temporaryDirectory.appendingPathComponent("BonusWeekendProof-" + UUID().uuidString)
        self.history = PhoneAdventureLogViewModel(settings: settings, cache: .history(rootURL: cacheRoot), permitsRefresh: { false })
        self.sync = PhoneWorkoutSyncStatusViewModel(settings: settings, cache: .syncStatus(rootURL: cacheRoot))
    }
}
#endif
