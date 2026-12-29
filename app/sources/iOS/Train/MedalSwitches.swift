import IronroadCore
import SwiftUI

/// "Also on the road": the medals, each of which can run along with whoever you
/// run with. It stands under "Run with".
struct TrainAlsoOnTheRoad: View {
    let runs: RunsToRace
    var spacing: CGFloat = 6

    var body: some View {
        let offer = runs.medals, kind = runs.medalKind ?? .running
        VStack(alignment: .leading, spacing: spacing) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(RaceWords.alsoOnTheWay(runs.activity)).font(IronroadStyle.gameFont(size: 26)).foregroundStyle(IronroadStyle.figure)
                Spacer(minLength: 0)
                if let offer, !offer.holders.isEmpty {
                    IronroadStyle.wordsText(RaceWords.medalsAt(offer, kind: kind), size: 20).font(IronroadStyle.gameFont(size: 20))
                        .foregroundStyle(offer.isElsewhere ? IronroadStyle.lagging : IronroadStyle.muted)
                        .accessibilityIdentifier("train.run.medals.distance")
                }
            }
            if let offer, !offer.holders.isEmpty {
                MedalSwitches(offer: offer, on: runs.medalsOn, withYou: MedalGhosts.withYou(offer.holders, ghost: runs.ghost)) { medal in
                    runs.set(medals: runs.medalsOn.symmetricDifference([medal]))
                }
            } else {
                prompt(RaceWords.firstMedal(offer?.prompt ?? .anyTwice, activity: runs.activity, kind: kind))
            }
        }
        .containerIdentifier("train.run.medals")
    }

    /// Nobody has a medal yet, so it says how to win the first.
    private func prompt(_ words: (first: String, second: String)) -> some View {
        HStack(spacing: 14) {
            HStack(spacing: -9) {
                ForEach(Medal.allCases, id: \.self) { MedalMark(medal: $0, isCoin: true, size: 34).modifier(NotWonYet()) }
            }
            VStack(alignment: .leading, spacing: 0) {
                IronroadStyle.wordsText(words.first, size: 21).font(IronroadStyle.gameFont(size: 21)).foregroundStyle(IronroadStyle.cream)
                IronroadStyle.wordsText(words.second, size: 20).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .frame(minHeight: 58)
        .modifier(EmptyPlace())
        .accessibilityIdentifier("train.run.medals.prompt")
    }
}

/// Three places side by side, gold first. One that nobody holds yet is there to be won.
struct MedalSwitches: View {
    let offer: MedalOffer
    let on: Set<Medal>
    /// Held by whoever you run with. It is on the road already and cannot be switched off.
    let withYou: Medal?
    /// While a run is held there is only room for the pace.
    var hasDates = true
    let turn: (Medal) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Medal.allCases, id: \.self) { medal in
                if let holder = offer.holders.first(where: { $0.medal == medal }) { place(holder) } else { toWin(medal) }
            }
        }
    }

    private var height: CGFloat { hasDates ? 58 : 46 }
    private var coin: CGFloat { hasDates ? 34 : 85.0 / 3 }

    private func place(_ holder: MedalHolder) -> some View {
        let isWithYou = holder.medal == withYou, isOn = isWithYou || on.contains(holder.medal), shape = RoundedRectangle(cornerRadius: 10)
        return Button { if !isWithYou { turn(holder.medal) } } label: {
            HStack(spacing: 8) {
                MedalMark(medal: holder.medal, isCoin: true, size: coin).opacity(isOn ? 1 : 0.35)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: MedalWords.pace(holder.effort, kind: holder.kind)).font(IronroadStyle.gameFont(size: 26))
                        .foregroundStyle(isOn ? IronroadStyle.figure : IronroadStyle.muted).frame(height: 24)
                    if hasDates {
                        Text(verbatim: isWithYou ? RaceWords.withYou : RaceWords.shortDay(holder.effort.startedAt, calendar: .current))
                            .font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.muted).frame(height: 16)
                    }
                }
                .fixedSize()
            }
            .frame(maxWidth: .infinity).frame(height: height)
            .background { shape.fill(Color(hex: isOn ? 0x2B2417 : 0x1C170F)) }
            .overlay { shape.strokeBorder(isOn ? IronroadStyle.figure : TrainPalette.edge, lineWidth: isOn ? 2 : 1) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.run.medal.\(holder.medal.rawValue).\(isWithYou ? "with-you" : isOn ? "on" : "off")")
    }

    private func toWin(_ medal: Medal) -> some View {
        HStack(spacing: 8) {
            MedalMark(medal: medal, isCoin: true, size: coin).modifier(NotWonYet())
            Text(RaceWords.toWin).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(Color(hex: 0x8F8468)).fixedSize()
        }
        .frame(maxWidth: .infinity).frame(height: height)
        .modifier(EmptyPlace())
        .accessibilityIdentifier("train.run.medal.\(medal.rawValue).to-win")
    }
}

/// A coin in the dark.
private struct NotWonYet: ViewModifier {
    func body(content: Content) -> some View { content.grayscale(1).colorMultiply(Color(white: 0.42)) }
}

private struct EmptyPlace: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        content.background { shape.fill(Color(hex: 0x17130C)).strokeBorder(TrainPalette.quietEdge, style: StrokeStyle(lineWidth: 1, dash: [4, 3])) }
    }
}
