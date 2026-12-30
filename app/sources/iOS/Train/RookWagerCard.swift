import IronroadCore
import SwiftUI

/// One funded offer. The host owns expiry and the decision, including recovery
/// after a lost response. Never derive either stake from the displayed odds.
struct RookWagerCard: View {
    let chance: Int
    let risk: Int
    let reward: Int
    let sets: Int
    let line: RookLine?
    let isPending: Bool
    let accept: () -> Void
    let decline: () -> Void

    private var favourite: String {
        if chance == 50 { return "Even odds" }
        return chance > 50 ? "You’re favoured to win" : "\(RowRivalInstant.name)’s favoured to win"
    }

    private var rule: String {
        sets == 1 ? "Most XP on the planned set wins." : "Most XP over the \(sets) planned sets wins."
    }

    var body: some View {
        VStack(spacing: 14) {
            if let line {
                RookConversation(line: line, pictureHeight: 160)
                terms
            } else {
                invitation
                draw
            }
            decision
        }
        .font(IronroadStyle.gameFont(size: 20))
        .foregroundStyle(IronroadStyle.cream)
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var draw: some View {
        Text("A draw returns both stakes.")
            .foregroundStyle(IronroadStyle.muted)
    }

    private var odds: some View {
        VStack(spacing: 4) {
            Text(favourite).font(IronroadStyle.gameFont(size: 21))
            IronroadStyle.wordsText("Your win chance is about \(chance)%, excluding draws.", size: 18)
                .foregroundStyle(IronroadStyle.muted)
        }
        .multilineTextAlignment(.center)
    }

    /// On talkative days the picture and nameplate introduce the challenge.
    private var terms: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                Image("KineticCoin").resizable().scaledToFit().frame(width: 36, height: 36)
                Text("\(RowRivalInstant.name) stakes \(RunCopy.kinetics(Int64(reward)))")
                    .font(IronroadStyle.gameFont(size: 25))
                    .foregroundStyle(IronroadStyle.figure)
            }
            Text(rule).font(IronroadStyle.gameFont(size: 21))
            draw
            TrainPalette.quietEdge.frame(height: 1).padding(.vertical, 6)
            HStack(spacing: 8) {
                Text("Win +\(reward)").foregroundStyle(TrainPalette.good)
                Spacer(minLength: 0)
                Text("Lose −\(risk)").foregroundStyle(TrainPalette.rest)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Win chance \(chance)%").font(IronroadStyle.gameFont(size: 19))
                    Text("Excluding draws").font(IronroadStyle.gameFont(size: 16))
                        .foregroundStyle(IronroadStyle.muted)
                }
            }
            .font(IronroadStyle.gameFont(size: 22))
            .lineLimit(1).minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 6)
    }

    private var invitation: some View {
        let shape = RoundedRectangle(cornerRadius: 11)
        return VStack(spacing: 18) {
            HStack(spacing: 12) {
                RookPortrait(size: 59)
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(RowRivalInstant.name) wants a wager")
                        .font(IronroadStyle.gameFont(size: 25))
                        .foregroundStyle(Color(hex: 0xF1CBFA))
                    Text(rule).font(IronroadStyle.gameFont(size: 19))
                }
                Spacer(minLength: 0)
            }
            Color(hex: 0x694659).frame(height: 1)
            odds
            HStack(spacing: 8) {
                outcome("If you win", "+\(RunCopy.kinetics(Int64(reward)))", TrainPalette.good)
                TrainPalette.quietEdge.frame(width: 1, height: 56)
                outcome("If you lose", "−\(RunCopy.kinetics(Int64(risk)))", TrainPalette.rest)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 18)
        .background(Color(hex: 0x271B21), in: shape)
        .overlay(shape.strokeBorder(Color(hex: 0xA77866), lineWidth: 1.5))
    }

    private func outcome(_ title: String, _ amount: String, _ colour: Color) -> some View {
        VStack(spacing: 8) {
            Text(title)
            Text(amount).font(IronroadStyle.gameFont(size: 25)).foregroundStyle(colour)
        }
        .lineLimit(1).minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity)
    }

    private var decision: some View {
        HStack(spacing: 10) {
            Button("No wager", action: decline)
                .buttonStyle(TrainQuietButtonStyle(height: 58, text: 24))
                .frame(maxWidth: 132)
                .accessibilityIdentifier("train.rook.wager.decline")
            Button("Stake \(RunCopy.kinetics(Int64(risk)))", action: accept)
                .buttonStyle(TrainStartButtonStyle(height: 58, text: 24))
                .accessibilityIdentifier("train.rook.wager.accept")
        }
        .lineLimit(1).minimumScaleFactor(0.75)
        .disabled(isPending)
    }
}

/// A resumed draft can know its wager ID before it has recovered the quote.
struct RookStakes: View {
    let id: String
    let quote: RookWager?

    var body: some View {
        HStack(spacing: 8) {
            Image("KineticCoin").resizable().scaledToFit().frame(width: 24, height: 24)
            if let quote, quote.id == id, quote.state == .accepted {
                Text("Win +\(quote.rookStake)").foregroundStyle(TrainPalette.good)
                Text("Lose −\(quote.yourStake)").foregroundStyle(TrainPalette.rest)
            } else {
                Text("Wager accepted").foregroundStyle(IronroadStyle.cream)
            }
        }
        .font(IronroadStyle.gameFont(size: 20))
        .lineLimit(1).minimumScaleFactor(0.75)
        .accessibilityIdentifier("train.rook.wager.stakes")
    }
}

/// A lost response does not mean a declined wager. Leave the decision with
/// the store until the service has confirmed whether it holds the stake.
struct RookDecisionStatus: View {
    let store: LiveWorkoutStore

    var body: some View {
        ZStack {
            Color.black.opacity(0.68).ignoresSafeArea()
            VStack(spacing: 14) {
                HStack(spacing: 10) {
                    RookPortrait(size: 42)
                    Text("\(RowRivalInstant.name)’s wager")
                        .font(IronroadStyle.gameFont(size: 26))
                        .foregroundStyle(Color(hex: 0xF1CBFA))
                }
                if store.rookDeciding {
                    HStack(spacing: 10) {
                        ProgressView().tint(IronroadStyle.figure)
                        Text("Checking the wager…")
                    }
                    .accessibilityIdentifier("train.rook.wager.pending")
                } else {
                    Text("No reply yet. Your stake may already be held.")
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Check again") {
                        Task { await store.retryRookDecision() }
                    }
                    .buttonStyle(TrainStartButtonStyle(height: 50, text: 24))
                    .accessibilityIdentifier("train.rook.wager.retry")
                }
            }
            .font(IronroadStyle.gameFont(size: 21))
            .foregroundStyle(IronroadStyle.cream)
            .padding(18)
            .frame(maxWidth: 360)
            .background(Color(hex: 0x271B21), in: .rect(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color(hex: 0xA77866), lineWidth: 1.5))
            .padding(.horizontal, 16)
        }
    }
}
