import IronroadCore
import SwiftUI

/// One funded offer. The host owns expiry and the decision, including recovery
/// after a lost response. Never derive either stake from the displayed odds.
struct RookWagerCard: View {
    let price: RookWager.Terms
    let name: String
    let rival: OwnBody?
    private var chance: Int { price.chance }
    private var risk: Int { price.risk }
    private var reward: Int { price.baseWin }
    let sets: Int
    let line: RookLine?
    let isPending: Bool
    let accept: () -> Void
    let decline: () -> Void
    var page: LiveWorkoutPresentation? = nil

    private var rule: String {
        sets == 1 ? "Most XP on the planned set wins." : "Most XP over all \(sets) sets wins."
    }

    var body: some View {
        if let page {
            phone(page)
        } else {
            inline
        }
    }

    /// Leave the decision in reach while a long plan or a speech scrolls.
    private func fittedTitle(_ words: String, size: CGFloat) -> some View {
        ViewThatFits(in: .horizontal) {
            IronroadStyle.wordsText(words, size: size).fixedSize()
            IronroadStyle.wordsText(words, size: size * 0.85).fixedSize()
            IronroadStyle.wordsText(words, size: size * 0.7)
        }
        .lineLimit(1)
    }

    private func phone(_ page: LiveWorkoutPresentation) -> some View {
        VStack(spacing: 0) {
            if let line {
                HStack {
                    fittedTitle(page.workout.title, size: 27)
                    Spacer(minLength: 8)
                    Text(WorkoutLogCopy.sets(sets)).foregroundStyle(IronroadStyle.muted).fixedSize()
                }
                .frame(minHeight: 48)
                .padding(.horizontal, 20)
                ScrollView {
                    VStack(spacing: 20) {
                        RookConversation(line: line, rival: rival, name: name)
                        terms.padding(.horizontal, 14)
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            } else {
                header(page.workout.title)
                quietOffer(page)
            }
            decision
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 14)
        }
        .font(IronroadStyle.gameFont(size: 20))
        .foregroundStyle(IronroadStyle.cream)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(IronroadStyle.background.ignoresSafeArea())
    }

    /// On a long routine scroll the exercises alone so both stakes stay
    /// visible. In a very short window let the whole offer scroll instead.
    private func quietOffer(_ page: LiveWorkoutPresentation) -> some View {
        let visible = CGFloat(min(3, max(1, page.workout.blocks.count)))
        let summary = VStack(spacing: 22) {
            invitation
            draw
        }
        .fixedSize(horizontal: false, vertical: true)
        return ViewThatFits(in: .vertical) {
            VStack(spacing: 36) {
                ScrollView { plan(page) }
                    .frame(minHeight: 72, idealHeight: 72, maxHeight: visible * 72 + (visible - 1) * 7)
                summary
            }
            .frame(maxHeight: .infinity, alignment: .top)
            ScrollView {
                VStack(spacing: 24) {
                    plan(page)
                    summary
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private func header(_ title: String) -> some View {
        HStack(spacing: 4) {
            Button(action: decline) {
                TrainChevron().stroke(style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .frame(width: 14, height: 7)
                    .rotationEffect(.degrees(90))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isPending)
            .accessibilityIdentifier("train.rook.wager.back")
            fittedTitle(title, size: 30)
                .foregroundStyle(line == nil ? IronroadStyle.figure : IronroadStyle.cream)
            Spacer(minLength: 6)
            Text(WorkoutLogCopy.sets(sets))
                .foregroundStyle(IronroadStyle.muted)
                .fixedSize()
        }
        .padding(.trailing, 20)
        .padding(.bottom, 4)
    }

    /// Mirror the ordered targets checked by canBindRookWager. Added sets
    /// have no target, and warm-ups belong only on the actual workout log.
    private func plan(_ page: LiveWorkoutPresentation) -> some View {
        VStack(spacing: 7) {
            ForEach(page.workout.blocks) { block in
                let targets = block.rows.compactMap(\.target).filter { $0.kind == "normal" }
                if let first = targets.first {
                    let same = targets.allSatisfy { $0.weightKilograms == first.weightKilograms }
                    let load = same ? WorkoutLogCopy.load(first, kind: page.kind(block)) : nil
                    let detail = WorkoutLogCopy.sets(targets.count) + (load.map { ", \($0)" } ?? "")
                    HStack(spacing: 14) {
                        TrainExerciseArt(templateID: block.templateID, staysInside: true)
                            .frame(width: 55, height: 55)
                        VStack(alignment: .leading, spacing: 4) {
                            IronroadStyle.wordsText(page.name(block), size: 22)
                            IronroadStyle.wordsText(detail, size: 18).foregroundStyle(IronroadStyle.muted)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
                    .background(TrainPalette.card, in: RoundedRectangle(cornerRadius: 9))
                    .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(TrainPalette.edge) }
                }
            }
        }
    }

    private var inline: some View {
        VStack(spacing: 14) {
            if let line {
                RookConversation(line: line, rival: rival, pictureHeight: 160, name: name)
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
        VStack(alignment: .leading, spacing: 6) {
            Text("Last time · \(price.baseline) match XP")
            Text("Win with 5% more (\(price.fivePercent) XP) for +\(reward + price.bonus).")
            Text("Win with 10% more (\(price.tenPercent) XP) for +\(price.reserve).")
            Text("Only the higher bonus counts. A draw returns both stakes. Stakes grow with your purse and \(name)’s.")
            Text("We hold \(risk) from you and \(price.reserve) from \(name). Send within 24 hours or both stakes return. \(name)’s score stays hidden until the result.")
                .foregroundStyle(IronroadStyle.muted)
        }
        .font(IronroadStyle.gameFont(size: 18))
        .fixedSize(horizontal: false, vertical: true)
    }

    private var odds: some View {
        VStack(spacing: 4) {
            Text("Estimated \(chance)% to win, excluding draws.")
            Text("We use the lowest score for each lift from your last three sessions against \(name)’s Normal dice. Your lifts today can change the odds.")
                .foregroundStyle(IronroadStyle.muted)
        }
        .multilineTextAlignment(.center)
    }

    /// On talkative days the picture and nameplate introduce the challenge.
    private var terms: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                Image("KineticCoin").resizable().scaledToFit().frame(width: 36, height: 36)
                IronroadStyle.wordsText("Up to \(RunCopy.kinetics(Int64(price.reserve)))", size: 25)
                    .foregroundStyle(IronroadStyle.figure)
            }
            Text(rule).font(IronroadStyle.gameFont(size: 21))
            odds
            draw
            TrainPalette.quietEdge.frame(height: 1).padding(.vertical, 6)
            HStack(spacing: 8) {
                Text("Win +\(reward)").foregroundStyle(TrainPalette.good)
                Spacer(minLength: 0)
                Text("Lose −\(risk)").foregroundStyle(TrainPalette.rest)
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
                    Text("\(name) wants a wager")
                        .font(IronroadStyle.gameFont(size: 25))
                        .foregroundStyle(Color(hex: 0xF1CBFA))
                    Text(rule).font(IronroadStyle.gameFont(size: 20))
                }
                Spacer(minLength: 0)
            }
            Color(hex: 0x694659).frame(height: 1)
            odds
            HStack(spacing: 8) {
                outcome("Base win", "+\(RunCopy.kinetics(Int64(reward)))", TrainPalette.good)
                TrainPalette.quietEdge.frame(width: 1, height: 56)
                outcome("If you lose", "−\(RunCopy.kinetics(Int64(risk)))", TrainPalette.rest)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 24)
        .background(Color(hex: 0x271B21), in: shape)
        .overlay(shape.strokeBorder(Color(hex: 0xA77866), lineWidth: 1.5))
    }

    private func outcome(_ title: String, _ amount: String, _ colour: Color) -> some View {
        VStack(spacing: 8) {
            Text(title)
            fittedTitle(amount, size: 25).foregroundStyle(colour)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity)
    }

    private var decision: some View {
        let height: CGFloat = page == nil ? 58 : 60
        let size: CGFloat = page == nil ? 24 : 26
        return HStack(spacing: 10) {
            Button("No wager", action: decline)
                .buttonStyle(TrainQuietButtonStyle(height: height, text: size))
                .frame(maxWidth: page == nil ? 132 : 136)
                .accessibilityIdentifier("train.rook.wager.decline")
            Button("Stake \(RunCopy.kinetics(Int64(risk)))", action: accept)
                .buttonStyle(TrainStartButtonStyle(height: height, text: size))
                .accessibilityIdentifier("train.rook.wager.accept")
        }
        .lineLimit(1).minimumScaleFactor(0.75)
        .disabled(isPending)
    }
}

/// Keep the agreement visible above Swap and Finish when the log has a side column.
/// An accepted draft may outlive the terms in memory. Never guess the stakes.
struct PadRookWager: View {
    let id: String
    let quote: RookWager?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            TrainPalette.gold.opacity(0.45).frame(height: 1)
                .padding(.bottom, 6)
            HStack(spacing: 9) {
                Image("KineticCoin").resizable().scaledToFit().frame(width: 26, height: 26)
                Text("Workout wager").foregroundStyle(IronroadStyle.figure)
            }
            if let quote, quote.id == id, quote.state == .accepted {
                HStack {
                    Text("Your stake")
                    Spacer()
                    Text("\(quote.yourStake)")
                }
                .foregroundStyle(IronroadStyle.cream)
                HStack {
                    Text("\(quote.rivalName ?? RowRivalInstant.name)’s stake")
                    Spacer()
                    Text("\(quote.rookStake)")
                }
                .foregroundStyle(Color(hex: 0xF1CBFA))
            } else {
                Text("Wager accepted").foregroundStyle(IronroadStyle.cream)
            }
            Text("Most planned match XP wins")
                .font(IronroadStyle.gameFont(size: 17))
                .foregroundStyle(IronroadStyle.muted)
        }
        .font(IronroadStyle.gameFont(size: 21))
        .lineLimit(1).minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .accessibilityIdentifier("train.rook.wager.column")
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
                if let terms = quote.validTerms {
                    Text("Win +\(terms.baseWin) to +\(terms.reserve)").foregroundStyle(TrainPalette.good)
                } else {
                    Text("Win +\(quote.rookStake)").foregroundStyle(TrainPalette.good)
                }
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

/// Retrying can finish an interrupted acceptance. Training solo starts a
/// different workout without making any claim about the original stake.
struct RookDecisionStatus: View {
    let store: LiveWorkoutStore
    @State private var choosingSolo = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.68).ignoresSafeArea()
            VStack(spacing: 14) {
                HStack(spacing: 10) {
                    RookPortrait(size: 42)
                    Text("\(store.workout?.rookName ?? RowRivalInstant.name)’s wager")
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
                    if choosingSolo {
                        Text("Keep your sets in a new solo workout? You won’t be able to return to this match. Any stake stays reserved for up to 24 hours from acceptance.")
                            .fixedSize(horizontal: false, vertical: true)
                        if store.problem != nil {
                            Text("Couldn’t switch workouts. Your original session is still here.")
                                .foregroundStyle(TrainPalette.rest)
                        }
                        Button("Continue solo") { store.continueWithoutWager() }
                            .buttonStyle(TrainStartButtonStyle(height: 50, text: 24))
                            .accessibilityIdentifier("train.rook.wager.solo.confirm")
                        Button("Back") { choosingSolo = false }
                            .buttonStyle(TrainQuietButtonStyle(height: 46, text: 22))
                    } else {
                        Text("No reply yet. Retrying can confirm your stake if it hasn’t gone through.")
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Retry wager") { Task { await store.retryRookDecision() } }
                            .buttonStyle(TrainStartButtonStyle(height: 50, text: 24))
                            .accessibilityIdentifier("train.rook.wager.retry")
                        Button("Train solo") { choosingSolo = true }
                            .buttonStyle(TrainQuietButtonStyle(height: 46, text: 22))
                            .accessibilityIdentifier("train.rook.wager.solo")
                    }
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
