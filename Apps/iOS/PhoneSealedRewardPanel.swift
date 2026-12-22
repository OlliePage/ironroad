import IronroadCore
import SwiftUI

extension SealedRewardOpening {
    /// Answers a tap on the chest with this app's connection, item log and
    /// feedback. The result screen and both panels open through here.
    @discardableResult
    func open(settings: ConnectionSettings?, itemLog: PhoneItemLogStore?,
              feedback: any CelebrationFeedbackPlaying,
              isOnScreen: @escaping @MainActor () -> Bool,
              request: @escaping PhoneWorkoutOutcomeScreen.SealedRewardOpener,
              opened: @escaping @MainActor () async -> Void = {}) -> Task<Void, Never>? {
        let dropID = reveal.dropID
        return open(
            connection: { settings.map { ReadRequestIdentity.current($0) } },
            request: request,
            failureMessage: WorkoutLogDropCopy.failure,
            newItems: { response, identity in
                guard let identity else { return [] }
                return itemLog?.newEntries(in: response, requestedWorkoutID: dropID, identity: identity) ?? []
            },
            isOnScreen: isOnScreen,
            celebrate: feedback.celebrate,
            opened: opened,
            refreshItemLog: { await itemLog?.refresh() }
        )
    }
}

/// A drop shown inside a panel, sealed or already open: the bag's clue casket
/// and the Adventure Log's session drop.
struct PhoneSealedRewardDetail {
    let title: String
    let chest: SealedRewardOpening
    let request: PhoneWorkoutOutcomeScreen.SealedRewardOpener
    /// Runs once the drop is open, so whatever offered it can let go of it.
    let opened: @MainActor () async -> Void
}

extension View {
    /// Shows `detail`'s chest over this panel. Nothing is asked for until the
    /// player taps the chest, and only this panel, still showing it, may
    /// celebrate the answer. `isActive` is false while the panel is retained
    /// out of sight, which SwiftUI does not report as a disappearance.
    func sealedRewardDetail(_ detail: Binding<PhoneSealedRewardDetail?>, identifier: String,
                            isActive: Bool = true, settings: ConnectionSettings,
                            itemLog: PhoneItemLogStore?) -> some View {
        modifier(PhoneSealedRewardPanel(detail: detail, identifier: identifier, isActive: isActive,
                                        settings: settings, itemLog: itemLog))
    }
}

private struct PhoneSealedRewardPanel: ViewModifier {
    @Binding var detail: PhoneSealedRewardDetail?
    let identifier: String
    let isActive: Bool
    @ObservedObject var settings: ConnectionSettings
    let itemLog: PhoneItemLogStore?
    @Environment(\.celebrationFeedback) private var feedback
    @Environment(\.scenePhase) private var scenePhase
    @State private var isVisible = false

    func body(content: Content) -> some View {
        content
            .inFrameDetail(item: $detail, identifier: identifier, title: \.title) { shown in
                PhoneSealedRewardPage(chest: shown.chest, configurationVersion: settings.configurationVersion,
                                      open: { open(shown) }, takeAll: { detail = nil })
            }
            .onAppear { isVisible = true }
            .onDisappear {
                isVisible = false
                detail?.chest.leave()
            }
            .onChange(of: isActive) { _, active in if !active { detail?.chest.leave() } }
            .onChange(of: scenePhase) { _, phase in if phase != .active { detail?.chest.leave() } }
            .onChange(of: settings.configurationVersion) { _, _ in detail = nil }
    }

    private func open(_ shown: PhoneSealedRewardDetail) {
        shown.chest.open(settings: settings, itemLog: itemLog, feedback: feedback,
                         isOnScreen: { isVisible && detail?.chest === shown.chest },
                         request: shown.request, opened: shown.opened)
    }
}

/// Its own view, so that a change to the chest redraws the chest alone.
private struct PhoneSealedRewardPage: View {
    let chest: SealedRewardOpening
    let configurationVersion: Int
    let open: () -> Void
    let takeAll: () -> Void

    var body: some View {
        ScrollView {
            PhoneSealedRewardView(reveal: chest.reveal, canOpen: true, open: open, newItemIDs: chest.newItemIDs,
                                  takeAll: takeAll, freshOpenID: chest.freshOpenID,
                                  configurationVersion: configurationVersion)
                .id(ObjectIdentifier(chest))
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .modifier(PhoneRewardToastRail())
    }
}
