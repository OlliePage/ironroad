import IronroadCore
import SwiftUI

/// Spoils, the knock-out, or the flight, over the stage. The server has
/// already credited every non-coin drop and resolved the pile by the time
/// this shows; the overlay reveals, it does not decide.
struct FightEndingView: View {
    let session: FightSession
    let result: FightResultPayload?
    let isSubmitting: Bool
    let failure: String?
    let retry: () -> Void
    let dismiss: () -> Void
    @Environment(\.celebrationFeedback) private var feedback

    /// A win the server has recorded: not while submitting, not after a
    /// failure (the retry that succeeds flips this to true once), and not a
    /// demo fight that recorded nothing.
    private var winConfirmed: Bool {
        guard case .won? = session.outcome else { return false }
        return result != nil && !isSubmitting && failure == nil
    }

    var body: some View {
        VStack(spacing: 10) {
            Text(banner)
                .font(IronroadStyle.gameFont(size: 22))
                .foregroundStyle(bannerTint)
                .multilineTextAlignment(.center)
            if isSubmitting {
                ProgressView().tint(IronroadStyle.cream)
                Text("Recording the fight.")
                    .font(.system(size: 12))
                    .foregroundStyle(IronroadStyle.muted)
            } else if let failure {
                Text(failure)
                    .font(.system(size: 12))
                    .foregroundStyle(IronroadStyle.decayText)
                    .multilineTextAlignment(.center)
                Button(action: retry) {
                    Text("TRY AGAIN")
                        .font(IronroadStyle.gameFont(size: 15))
                        .foregroundStyle(IronroadStyle.levelUp)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .skillTileSurface(colour: IronroadStyle.phoneSelectedTile, seed: 7_900, cornerCut: 7)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.fight.ending.retry")
            } else {
                rows
            }
            if result == nil && !isSubmitting && failure == nil {
                Text("Demo. Nothing was recorded.")
                    .font(.system(size: 11))
                    .foregroundStyle(IronroadStyle.subdued)
            }
            Button(action: dismiss) {
                Text("CONTINUE")
                    .font(IronroadStyle.gameFont(size: 15))
                    .foregroundStyle(IronroadStyle.cream)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .skillTileSurface(colour: IronroadStyle.frame, seed: 7_901, cornerCut: 7)
            }
            .buttonStyle(.plain)
            .disabled(isSubmitting)
            .accessibilityIdentifier("phone.fight.ending.continue")
        }
        .padding(14)
        .frame(maxWidth: 320)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 6, seed: 7_902, shadow: true)
        .containerIdentifier("phone.fight.ending")
        .onChange(of: winConfirmed, initial: true) { _, confirmed in
            if confirmed { feedback.celebrate(.medium) }
        }
    }

    private var banner: String {
        switch session.outcome {
        case .won?: session.formerSelf == nil ? "SPOILS" : "OUTGROWN"
        case .knockedOut?: "YOU WERE KNOCKED OUT"
        case .fled?: "YOU GET AWAY"
        case nil: ""
        }
    }

    private var bannerTint: Color {
        if case .knockedOut? = session.outcome { return IronroadStyle.decayText }
        return IronroadStyle.levelUp
    }

    @ViewBuilder
    private var rows: some View {
        switch session.outcome {
        case .won(let drops)?:
            if let former = session.formerSelf {
                Text(FightCopy.formerSelfMargin(totalLevel: former.totalLevel, totalLevelNow: former.totalLevelNow))
                    .font(IronroadStyle.gameFont(size: 15))
                    .foregroundStyle(IronroadStyle.cream)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("phone.fight.ending.margin")
            } else {
                // Coins are retired: `drops` here is the phone's own raw log and
                // still names a coins stack (`DropRoll` is unchanged, on
                // purpose — see `FightSpoilsProjection`); filter it before it
                // ever reaches the player.
                stacks(FightSpoilsProjection.visible(drops), empty: "Nothing fell.")
            }
        case .knockedOut?:
            if let result {
                Text("KEPT").font(IronroadStyle.gameFont(size: 11)).foregroundStyle(IronroadStyle.header)
                stacks(result.kept, empty: "Nothing.")
                Text("LEFT WHERE YOU FELL").font(IronroadStyle.gameFont(size: 11)).foregroundStyle(IronroadStyle.header)
                stacks(result.dropped, empty: "Nothing.")
                if let lost = result.lostForGood {
                    Text("GONE FOR GOOD").font(IronroadStyle.gameFont(size: 11)).foregroundStyle(IronroadStyle.decayText)
                        .lineLimit(1)
                    stacks(lost, empty: "Nothing.")
                }
                Text("You wake at the last campfire.")
                    .font(.system(size: 12))
                    .foregroundStyle(IronroadStyle.muted)
            }
        case .fled?:
            Text("\(session.species.name) is where it was.")
                .font(.system(size: 12))
                .foregroundStyle(IronroadStyle.muted)
        case nil:
            EmptyView()
        }
    }

    private func stacks(_ stacks: [ItemStack], empty: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if stacks.isEmpty {
                Text(empty).font(.system(size: 12)).foregroundStyle(IronroadStyle.muted)
            }
            ForEach(stacks, id: \.self) { stack in
                HStack {
                    Text(ItemCatalog.name(of: stack.itemID))
                        .font(IronroadStyle.gameFont(size: 13))
                        .foregroundStyle(IronroadStyle.cream)
                    Spacer()
                    Text("×\(stack.quantity)")
                        .font(IronroadStyle.gameFont(size: 13))
                        .foregroundStyle(IronroadStyle.levelUp)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}
