import IronroadCore
import SwiftUI

#if DEBUG
/// Static, no-network review harness for the sealed casket's gold-light
/// reveal (nt-diary-celebration, scope item 1): launched with
/// `--ironroad-sealed-reward-review`, it shows `PhoneSealedRewardView` in
/// its `.opening` state with no simulator interaction needed.
struct PhoneSealedRewardReviewScreen: View {
    var body: some View {
        ZStack {
            IronroadStyle.background.ignoresSafeArea()
            VStack {
                Spacer()
                PhoneSealedRewardView(reveal: Self.opening, canOpen: false, open: {})
                    .padding(20)
                Spacer()
            }
        }
    }

    /// `.opened`, not merely `.opening`: `PhoneDropCasketIcon`'s lit state
    /// keys off having actual contents (`opened != nil`), matching a real
    /// visit where the server has already answered by the time the lid
    /// finishes lifting.
    private static var opening: SealedRewardReveal {
        var reveal = SealedRewardReveal(reward: .sealed(dropID: "review-demo", clueCasket: false))!
        _ = reveal.beginOpening()
        reveal.finish(OpenDropsResponse(
            workoutID: "review-demo",
            items: [SessionDropItemPayload(itemID: "fragment_iron_frame", quantity: 1),
                   SessionDropItemPayload(itemID: "lamp_lesser", quantity: 1)],
            opened: true, duplicate: false))
        return reveal
    }
}
#endif

/// The result's fourth beat: the workout's drop, still sealed, drawn in the
/// log's casket language. Tapping it opens the bundle on the server (the
/// same idempotent open as the log row) and the items appear in place. It
/// never names what is inside until the server has answered.
struct PhoneSealedRewardView: View {
    let reveal: SealedRewardReveal
    let canOpen: Bool
    let open: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Item ids from `opened.items` never seen obtained before this drop
    /// (`it-collection-log`'s new-entry banner, `PhoneItemLogStore
    /// .newEntries`). Empty when no item log is wired in (previews, tests) —
    /// the row then shows exactly as it always has.
    var newItemIDs: Set<String> = []

    private var isOpening: Bool { reveal.state == .opening }

    private var isTappable: Bool {
        guard canOpen else { return false }
        switch reveal.state {
        case .sealed, .failed: return true
        case .opening, .opened: return false
        }
    }

    private var opened: OpenedWorkoutDrop? {
        if case .opened(let opened) = reveal.state { return opened }
        return nil
    }

    private var statusLine: String {
        switch reveal.state {
        case .sealed: canOpen ? SealedRewardRevealCopy.sealed : SealedRewardRevealCopy.sealedElsewhere
        case .opening: SealedRewardRevealCopy.opening
        case .opened: SealedRewardRevealCopy.opened
        case .failed: SealedRewardRevealCopy.stillSealed
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: open) {
                HStack(spacing: 12) {
                    PhoneDropCasketIcon(isOpen: opened != nil, reduceMotion: reduceMotion)
                        .frame(width: 54, height: 54)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(SealedRewardRevealCopy.heading(reveal.casket))
                            .font(.system(size: 9, weight: .heavy))
                            .tracking(0.65)
                            .foregroundStyle(IronroadStyle.header)
                        Text(statusLine)
                            .font(IronroadStyle.gameFont(size: 19))
                            .foregroundStyle(IronroadStyle.levelUp)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 6)
                    if isOpening {
                        ProgressView()
                            .tint(IronroadStyle.figure)
                    } else if isTappable {
                        Text(SealedRewardRevealCopy.openAction)
                            .font(IronroadStyle.gameFont(size: 16))
                            .foregroundStyle(IronroadStyle.figure)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 5)
                            .stoneSurface(IronroadStyle.phoneSelectedTile, border: IronroadStyle.phoneBronze,
                                          cornerRadius: 3, seed: 9_611)
                    }
                }
                .padding(12)
                .frame(minHeight: 44)
                .frame(maxWidth: .infinity, alignment: .leading)
                .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBronze,
                              cornerRadius: 6, seed: 9_610, shadow: true)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!isTappable)
            .accessibilityLabel(SealedRewardRevealCopy.accessibilityLabel(reveal))
            .accessibilityHint(isTappable ? SealedRewardRevealCopy.accessibilityHint : "")
            .accessibilityIdentifier("phone.outcome.sealed-reward")

            if case .failed(let message) = reveal.state {
                Text(message)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(IronroadStyle.muted)
                    .accessibilityIdentifier("phone.outcome.sealed-reward.error")
            }

            if let opened {
                ForEach(opened.items, id: \.itemID) { stack in
                    PhoneDropItemRow(stack: stack)
                        .overlay(alignment: .topTrailing) {
                            if newItemIDs.contains(stack.itemID.rawValue) {
                                Text("NEW")
                                    .font(.system(size: 9, weight: .heavy))
                                    .tracking(0.5)
                                    .foregroundStyle(IronroadStyle.darkLabel)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(IronroadStyle.levelUp, in: Capsule())
                                    .offset(x: -4, y: 4)
                                    .accessibilityLabel("New item in your collection log")
                            }
                        }
                }
                Text(SealedRewardRevealCopy.result(for: opened))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(IronroadStyle.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 3)
                    .accessibilityIdentifier("phone.outcome.sealed-reward.result")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
