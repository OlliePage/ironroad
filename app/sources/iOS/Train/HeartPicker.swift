import IronroadCore
import SwiftUI

/// "Ride with", on a gym bike that says nothing of how far: the rides whose heart can be raced. It is `TrainGhostPicker` with beats for paces.
struct HeartPicker: View {
    @Bindable var hearts: HeartsToRace
    let plannedSeconds: Double?
    @State private var isPicking = false
    @Environment(\.workoutInstant) private var still

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(RaceWords.with(.cycling)).font(IronroadStyle.gameFont(size: 26)).foregroundStyle(IronroadStyle.figure)
            words(hearts.offers.isEmpty ? HeartWords.noRides : HeartWords.how(plannedSeconds: plannedSeconds), IronroadStyle.cream)
                .accessibilityIdentifier("train.run.hearts.how")
            ForEach(hearts.offers) { row($0) }
            words(HeartWords.wear, IronroadStyle.muted).padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerIdentifier("train.run.hearts")
        .sheet(isPresented: $isPicking) { list }
    }

    private func words(_ words: String, _ colour: Color) -> some View {
        IronroadStyle.wordsText(words, size: 20).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(colour).fixedSize(horizontal: false, vertical: true)
    }

    private func detail(_ item: HeartsToRace.Item) -> String {
        HeartWords.ride(item.startedAt, seconds: item.seconds, now: still ?? .now, calendar: .current)
    }

    private func row(_ offer: HeartsToRace.Offer) -> some View {
        let isChosen = offer.row == hearts.chosen && (offer.item != nil || offer.row == .nobody), shape = RoundedRectangle(cornerRadius: 10)
        return Button {
            if offer.row == .picked { isPicking = true } else { hearts.choose(offer.row) }
        } label: {
            HStack(spacing: 0) {
                figure(offer, isChosen: isChosen).frame(width: 76, height: 54)
                VStack(alignment: .leading, spacing: 0) {
                    IronroadStyle.wordsText(offer.name, size: 25).font(IronroadStyle.gameFont(size: 25)).foregroundStyle(isChosen ? IronroadStyle.figure : IronroadStyle.cream)
                    words(offer.item.map(detail) ?? (offer.row == .nobody ? HeartWords.alone : RaceWords.count(hearts.items.count, activity: .cycling)), IronroadStyle.muted)
                }
                .multilineTextAlignment(.leading)
                .padding(.leading, 6)
                Spacer(minLength: 8)
                if let item = offer.item { beats(item, isChosen) }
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

    private func beats(_ item: HeartsToRace.Item, _ isChosen: Bool) -> some View {
        HStack(spacing: 5) {
            SkillIcon(skill: .conditioning).scaleEffect(1 / Skill.conditioning.iconScale).frame(width: 24, height: 24)
            Text(verbatim: String(Int(item.beats.rounded()))).font(IronroadStyle.gameFont(size: 32))
                .foregroundStyle(isChosen ? IronroadStyle.figure : IronroadStyle.cream)
        }
        .fixedSize()
    }

    @ViewBuilder
    private func figure(_ offer: HeartsToRace.Offer, isChosen: Bool) -> some View {
        if offer.row == .picked, offer.item == nil {
            Image("NavLog").resizable().interpolation(.none).scaledToFit().frame(width: 44, height: 44)
        } else if offer.row != .nobody {
            GhostFigure(figure: JourneyKit.cycling.figure, scale: 2.0 / 3).opacity(isChosen ? 1 : 0.5)
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(hearts.items) { item in
                    Button {
                        hearts.pick(item)
                        isPicking = false
                    } label: {
                        HStack {
                            words(detail(item), IronroadStyle.cream)
                            Spacer(minLength: 8)
                            beats(item, item == hearts.picked)
                        }
                        .padding(.horizontal, 20).frame(minHeight: 62).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 20)
        }
        .background(Color(hex: 0x1C170F).ignoresSafeArea())
        .containerIdentifier("train.run.hearts.history")
    }
}
