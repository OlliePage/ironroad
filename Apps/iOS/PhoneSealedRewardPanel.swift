import IronroadCore
import SwiftUI

extension SealedRewardOpening {
    /// STUB for the failing tests: it never opens anything.
    @discardableResult
    func open(settings: ConnectionSettings?, itemLog: PhoneItemLogStore?,
              feedback: any CelebrationFeedbackPlaying,
              isOnScreen: @escaping @MainActor () -> Bool,
              request: @escaping PhoneWorkoutOutcomeScreen.SealedRewardOpener,
              opened: @escaping @MainActor () async -> Void = {}) -> Task<Void, Never>? { nil }
}

/// A sealed drop shown inside a panel: its title, its chest, how to ask for
/// what is inside, and what to update once it is open.
struct PhoneSealedRewardDetail {
    let title: String
    let chest: SealedRewardOpening
    let request: PhoneWorkoutOutcomeScreen.SealedRewardOpener
    let opened: @MainActor () async -> Void
}

extension View {
    /// STUB for the failing tests: it shows nothing.
    func sealedRewardDetail(_ detail: Binding<PhoneSealedRewardDetail?>, identifier: String,
                            isActive: Bool = true, settings: ConnectionSettings,
                            itemLog: PhoneItemLogStore?) -> some View { self }
}
