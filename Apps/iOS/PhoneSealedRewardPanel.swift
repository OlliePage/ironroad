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
              answered: @escaping @MainActor () -> Void = {},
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
            answered: answered,
            opened: opened,
            refreshItemLog: { await itemLog?.refresh() },
            configurationVersion: { settings?.configurationVersion ?? 0 }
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
                            itemLog: PhoneItemLogStore?,
                            unseen: Binding<[PhoneSealedRewardDetail]>? = nil) -> some View {
        modifier(PhoneSealedRewardPanel(detail: detail, identifier: identifier, isActive: isActive,
                                        settings: settings, itemLog: itemLog, keptUnseen: unseen))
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
    @Environment(\.shellLayout) private var layout
    @State private var isVisible = false
    @State private var id = UUID()
    /// Chests opened while another was on show, to be shown in turn. Kept by
    /// the caller where its page can be laid out afresh while one is opening.
    let keptUnseen: Binding<[PhoneSealedRewardDetail]>?
    @State private var ownUnseen: [PhoneSealedRewardDetail] = []
    private var unseen: [PhoneSealedRewardDetail] {
        get { keptUnseen?.wrappedValue ?? ownUnseen }
        nonmutating set {
            if let keptUnseen { keptUnseen.wrappedValue = newValue } else { ownUnseen = newValue }
        }
    }

    func body(content: Content) -> some View {
        content
            .inFrameDetail(item: $detail, identifier: identifier, title: \.title,
                           hasOwnBack: layout.style == .pad) { shown in
                PhoneSealedRewardPage(title: shown.title, chest: shown.chest, isActive: isActive,
                                      open: { open(shown) }, close: { detail = nil })
            }
            .onAppear { isVisible = true; look() }
            .onDisappear {
                isVisible = false
                detail?.chest.hidden(in: id)
            }
            .onChange(of: isActive) { _, active in if active { look() } else { detail?.chest.leave() } }
            .onChange(of: scenePhase) { _, phase in if phase == .active { look() } else { detail?.chest.leave() } }
            .onChange(of: detail.map { ObjectIdentifier($0.chest) }) { look() }
            // It may open after the player glanced away and came back.
            .onChange(of: detail?.chest.isUnseen) { _, isUnseen in if isUnseen == true { look() } }
            .onChange(of: detail == nil) { _, isClosed in
                if isClosed, !unseen.isEmpty { detail = unseen.removeFirst() }
            }
            .onChange(of: settings.configurationVersion) { _, _ in
                unseen = []
                detail = nil
            }
    }

    private func look() {
        guard isVisible, let chest = detail?.chest else { return }
        chest.shown(in: id)
        if isActive, scenePhase == .active { chest.seen() }
    }

    private func open(_ shown: PhoneSealedRewardDetail) {
        shown.chest.open(settings: settings, itemLog: itemLog, feedback: feedback,
                         isOnScreen: { shown.chest.isOnShow && detail?.chest === shown.chest },
                         request: shown.request,
                         answered: { returnIfOpened(shown) },
                         opened: shown.opened)
    }

    /// Back does not stop an opening that has been sent, and whatever offered the
    /// drop is about to let go of it: this is the only look at what was inside.
    /// A refusal leaves the drop where it was, to be tried again.
    private func returnIfOpened(_ shown: PhoneSealedRewardDetail) {
        guard !shown.chest.reveal.isShut, detail?.chest !== shown.chest else { return }
        if detail == nil { detail = shown } else { unseen.append(shown) }
    }
}

/// Its own view, so that a change to the chest redraws the chest alone.
private struct PhoneSealedRewardPage: View {
    let title: String
    let chest: SealedRewardOpening
    let isActive: Bool
    let open: () -> Void
    let close: () -> Void
    @Environment(\.shellLayout) private var layout

    /// Everyday items are listed without a chest.
    private var showsChest: Bool {
        guard case .opened(let opened) = chest.reveal.state else { return true }
        return OpenedDropCelebration.size(for: opened, casket: chest.reveal.casket) != .small
    }

    var body: some View {
        if layout.style == .pad {
            PadDrop(reveal: chest.reveal, canOpen: true, open: open, newItemIDs: chest.newItemIDs,
                    opening: chest, takeAll: close, title: title, back: close, takesKeys: isActive)
                .id(ObjectIdentifier(chest))
                .modifier(PadRewardToast())
        } else {
            phone
        }
    }

    /// The chest shrinks until the button beneath it is on show. Where even the
    /// smallest is too tall, on the smallest phones or above a great many items,
    /// the page scrolls and starts at the button.
    private var phone: some View {
        GeometryReader { proxy in
            ScrollView {
                OfferedHeight(height: showsChest ? proxy.size.height : nil) {
                    PhoneSealedRewardView(reveal: chest.reveal, canOpen: true, open: open,
                                          newItemIDs: chest.newItemIDs, takeAll: close,
                                          opening: chest, fitsHeight: true)
                        .id(ObjectIdentifier(chest))
                        .frame(maxWidth: 620)
                        .frame(maxWidth: .infinity)
                }
            }
            .contentMargins(.bottom, 0, for: .scrollContent)
            .defaultScrollAnchor(showsChest ? .bottom : .top, for: .initialOffset)
            .defaultScrollAnchor(showsChest ? .bottom : .top, for: .sizeChanges)
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
        }
        // Clear of the bar of levels, which floats over the foot of every panel.
        .padding(.bottom, PhoneShellOverlayLayout.resourceOverlap + 8)
        .modifier(PhoneRewardToastRail())
    }
}

/// Offers its one view a height, which a ScrollView never does, and takes
/// whatever height the view then needs.
struct OfferedHeight: Layout {
    let height: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(.init(width: proposal.width, height: height)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: .init(width: bounds.width, height: height))
    }
}
