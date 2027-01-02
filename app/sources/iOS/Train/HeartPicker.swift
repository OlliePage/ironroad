import IronroadCore
import SwiftUI

/// "Ride with", or "Row with", on a gym machine that says nothing of how far: those whose heart can be raced. It is `TrainGhostPicker` with beats for paces.
struct HeartPicker: View {
    @Bindable var hearts: HeartsToRace
    let plannedSeconds: Double?
    let openHistory: () -> Void
    @Environment(\.workoutInstant) private var still

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(RaceWords.with(hearts.activity)).font(IronroadStyle.gameFont(size: 26)).foregroundStyle(IronroadStyle.figure)
            HeartLine(hearts.offers.isEmpty ? HeartWords.nobodyYet(hearts.activity) : HeartWords.how(plannedSeconds: plannedSeconds), IronroadStyle.cream)
                .accessibilityIdentifier("train.run.hearts.how")
            ForEach(hearts.offers) { row($0) }
            HeartLine(HeartWords.wear, IronroadStyle.muted).padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerIdentifier("train.run.hearts")
    }

    private func row(_ offer: HeartsToRace.Offer) -> some View {
        let isChosen = offer.row == hearts.chosen && (offer.item != nil || offer.row == .nobody), shape = RoundedRectangle(cornerRadius: 10)
        return Button {
            if offer.row == .picked { openHistory() } else { hearts.choose(offer.row) }
        } label: {
            HStack(spacing: 0) {
                figure(offer, isChosen: isChosen).frame(width: 76, height: 54)
                VStack(alignment: .leading, spacing: 0) {
                    IronroadStyle.wordsText(offer.name, size: 25).font(IronroadStyle.gameFont(size: 25)).foregroundStyle(isChosen ? IronroadStyle.figure : IronroadStyle.cream)
                    HeartLine(offer.item.map { $0.said(at: still ?? .now) } ?? (offer.row == .nobody ? HeartWords.alone(hearts.activity) : RaceWords.count(hearts.items.count, activity: hearts.activity)), IronroadStyle.muted)
                }
                .multilineTextAlignment(.leading)
                .padding(.leading, 6)
                Spacer(minLength: 8)
                if let item = offer.item { HeartBeats(item: item, isChosen: isChosen) }
                if offer.row == .picked {
                    TrainChevron().stroke(IronroadStyle.muted, lineWidth: 3).frame(width: 16, height: 8).rotationEffect(.degrees(-90)).padding(.leading, 8)
                }
            }
            .padding(.leading, 8).padding(.trailing, 14)
            .frame(minHeight: 58)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.run.hearts.\(offer.row)")
        .background { shape.fill(Color(hex: isChosen ? 0x2B2417 : 0x1C170F)) }
        .overlay { shape.strokeBorder(isChosen ? IronroadStyle.figure : TrainPalette.edge, lineWidth: isChosen ? 2 : 1) }
    }

    @ViewBuilder
    private func figure(_ offer: HeartsToRace.Offer, isChosen: Bool) -> some View {
        if offer.row == .picked, offer.item == nil {
            Image("NavLog").resizable().interpolation(.none).scaledToFit().frame(width: 44, height: 44)
        } else if offer.row != .nobody {
            let figure = JourneyKit.kit(for: hearts.activity).figure
            GhostFigure(figure: figure, scale: figure.isOnFoot ? 1 : 2.0 / 3).opacity(isChosen ? 1 : 0.5)
        }
    }
}

/// Every one whose heart can be raced, the newest first, to pick one.
struct HeartHistory: View {
    let hearts: HeartsToRace
    let close: () -> Void
    @Environment(\.workoutInstant) private var still
    private static let row: CGFloat = 62, most = 7

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(RaceWords.history).font(IronroadStyle.gameFont(size: 30)).foregroundStyle(IronroadStyle.figure)
                Spacer()
                HeartLine(RaceWords.count(hearts.items.count, activity: hearts.activity), IronroadStyle.muted)
            }
            .padding(.horizontal, 4).padding(.vertical, 12)
            ScrollView {
                LazyVStack(spacing: 0) { ForEach(hearts.items) { row($0) } }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: Self.row * CGFloat(min(hearts.items.count, Self.most)))
        }
        .containerIdentifier("train.run.hearts.history")
    }

    private func row(_ item: HeartsToRace.Item) -> some View {
        let isChosen = hearts.chosen == .picked && item == hearts.picked, shape = RoundedRectangle(cornerRadius: 8)
        return Button {
            hearts.pick(item)
            close()
        } label: {
            HStack(spacing: 8) {
                HeartLine(item.said(at: still ?? .now), isChosen ? IronroadStyle.figure : IronroadStyle.cream)
                Spacer(minLength: 0)
                HeartBeats(item: item, isChosen: isChosen)
            }
            .padding(.horizontal, 12).frame(minHeight: Self.row)
            .background { if isChosen { shape.fill(Color(hex: 0x2B2417)).strokeBorder(IronroadStyle.figure, lineWidth: 2) } }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.run.hearts.history.row")
    }
}

private extension HeartsToRace.Item {
    func said(at now: Date) -> String { HeartWords.ride(startedAt, seconds: seconds, now: now, calendar: .current) }
}

private struct HeartLine: View {
    let words: String, colour: Color

    init(_ words: String, _ colour: Color) { (self.words, self.colour) = (words, colour) }

    var body: some View {
        IronroadStyle.wordsText(words, size: 20).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(colour).fixedSize(horizontal: false, vertical: true)
    }
}

private struct HeartBeats: View {
    let item: HeartsToRace.Item
    let isChosen: Bool

    var body: some View {
        HStack(spacing: 5) {
            SkillIcon(skill: .conditioning).scaleEffect(1 / Skill.conditioning.iconScale).frame(width: 24, height: 24)
            Text(verbatim: String(Int(item.beats.rounded()))).font(IronroadStyle.gameFont(size: 32))
                .foregroundStyle(isChosen ? IronroadStyle.figure : IronroadStyle.cream)
        }
        .fixedSize()
    }
}
