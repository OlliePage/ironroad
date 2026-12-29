import IronroadCore
import SwiftUI

/// "Run with": who runs beside you, chosen before START.
struct TrainGhostPicker: View {
    @Bindable var runs: RunsToRace
    /// How long it will take, at the end of the heading's line. Nil where that stands under the target.
    var about: String?
    /// On an iPhone, where all of it is on the screen at once.
    var isClose = false
    /// The medals stand where they do with the pace open, so that opening it does not move them.
    var keepsPlace = true
    /// The room a row has for whoever runs with you.
    private static let place = CGSize(width: 76, height: 54)
    let openHistory: () -> Void
    @Environment(\.displayScale) private var displayScale

    private var unit: PaceUnit { JourneyKit.kit(for: runs.activity).pace }
    private var stepperHeight: CGFloat { isClose ? 52 : 58 }
    private var overMedals: CGFloat {
        guard isClose else { return 8 }
        return keepsPlace && runs.chosen != .setPace ? 2 + stepperHeight : 2
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isClose ? 4 : 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(RaceWords.with(runs.activity))
                    .font(IronroadStyle.gameFont(size: 26)).foregroundStyle(IronroadStyle.figure)
                Spacer(minLength: 0)
                if let about { TargetAbout(words: about) }
            }
            if runs.activity == .cycling, runs.alike.isEmpty {
                IronroadStyle.wordsText(RaceWords.noRides, size: 20).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("train.run.with.no-rides")
            }
            ForEach(runs.offers) { row($0) }
            TrainAlsoOnTheRoad(runs: runs, spacing: isClose ? 4 : 6).padding(.top, overMedals)
        }
        .containerIdentifier("train.run.with")
    }

    private func row(_ offer: GhostOffer) -> some View {
        let isChosen = offer.row == runs.chosen, isOpen = isChosen && offer.row == .setPace, shape = RoundedRectangle(cornerRadius: 10)
        return VStack(spacing: 0) {
            Button {
                if offer.row == .history { openHistory() } else { runs.choose(offer.row) }
            } label: {
                HStack(spacing: 0) {
                    figure(offer, isChosen: isChosen).frame(width: Self.place.width, height: Self.place.height)
                    VStack(alignment: .leading, spacing: 0) {
                        IronroadStyle.wordsText(offer.name, size: 25).font(IronroadStyle.gameFont(size: 25))
                            .foregroundStyle(isChosen ? IronroadStyle.figure : IronroadStyle.cream)
                        IronroadStyle.wordsText(offer.detail, size: 20).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.muted)
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 6)
                    Spacer(minLength: 8)
                    if let medal = offer.item?.medal { MedalMark(medal: medal, size: 92.0 / 3).padding(.trailing, 12) }
                    if let pace = offer.secondsPerKilometre {
                        Text(verbatim: unit.figure(pace)).font(IronroadStyle.gameFont(size: 32))
                            .foregroundStyle(isChosen ? IronroadStyle.figure : IronroadStyle.cream).fixedSize()
                    }
                    if offer.row == .history {
                        TrainChevron().stroke(IronroadStyle.muted, lineWidth: 3).frame(width: 16, height: 8).rotationEffect(.degrees(-90))
                            .padding(.leading, 8)
                    }
                }
                .padding(.leading, 8).padding(.trailing, 14)
                .frame(minHeight: 58)
                .contentShape(shape)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("train.run.with.\(offer.row)")
            if isOpen { stepper }
        }
        .background { shape.fill(Color(hex: isChosen ? 0x2B2417 : 0x1C170F)) }
        .overlay { shape.strokeBorder(isChosen ? IronroadStyle.figure : TrainPalette.edge, lineWidth: isChosen ? 2 : 1) }
    }

    @ViewBuilder
    private func figure(_ offer: GhostOffer, isChosen: Bool) -> some View {
        switch offer.row {
        case .nobody: Color.clear
        // Until one is picked it is a list, and not somebody to race.
        case .history where offer.item == nil: Image("NavLog").resizable().interpolation(.none).scaledToFit().frame(width: 44, height: 44)
        default:
            // A boat is longer than its place and a cyclist taller, so each has fewer of the screen's pixels to one of its own.
            let figure = JourneyKit.kit(for: runs.activity).figure
            let room = min(1, Self.place.width / CGFloat(figure.size.width), Self.place.height / CGFloat(figure.size.height))
            GhostFigure(figure: figure, scale: max(1, (room * displayScale).rounded(.down)) / displayScale).opacity(isChosen ? 1 : 0.5)
        }
    }

    /// A pace falls as it quickens, and a speed rises: "−" is always the smaller figure.
    private var stepper: some View {
        let isSpeed = unit == .kilometresPerHour
        return HStack(spacing: 10) {
            Button("−") { runs.pace = unit.stepped(runs.pace, isFaster: !isSpeed) }
                .buttonStyle(TrainQuietButtonStyle(width: 74, height: 46, text: 28))
                .accessibilityIdentifier(isSpeed ? "train.run.pace.slower" : "train.run.pace.faster")
            Text(RaceWords.steps(of: unit)).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
            Button("+") { runs.pace = unit.stepped(runs.pace, isFaster: isSpeed) }
                .buttonStyle(TrainQuietButtonStyle(width: 74, height: 46, text: 28))
                .accessibilityIdentifier(isSpeed ? "train.run.pace.faster" : "train.run.pace.slower")
        }
        .padding(.horizontal, 12)
        .frame(height: stepperHeight, alignment: .top)
    }
}

/// Every past run, to pick one to race.
struct TrainRunHistoryPanel: View {
    let runs: RunsToRace
    let close: () -> Void

    @State private var order: RunHistoryList.Order
    @State private var isUp = false
    @Environment(\.workoutMoment) private var moment
    @Environment(\.workoutInstant) private var still
    private var unit: PaceUnit { JourneyKit.kit(for: runs.activity).pace }

    init(runs: RunsToRace, order: RunHistoryList.Order = .newest, close: @escaping () -> Void) {
        self.runs = runs
        self.close = close
        _order = State(initialValue: order)
    }

    var body: some View {
        let shows = isUp || moment != nil
        ZStack(alignment: .bottom) {
            Color.black.opacity(shows ? 0.72 : 0).ignoresSafeArea().onTapGesture { shut() }.accessibilityIdentifier("train.run.history.outside")
            if shows { panel.padding(.top, 22).transition(.move(edge: .bottom)) }
        }
        .onAppear { withAnimation(.easeOut(duration: 0.28)) { isUp = true } }
    }

    private func shut(then act: @escaping () -> Void = {}) {
        withAnimation(.easeIn(duration: 0.2)) { isUp = false } completion: {
            act()
            close()
        }
    }

    private var panel: some View {
        let top = UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22)
        return VStack(spacing: 0) {
            Capsule().fill(TrainPalette.quietEdge).frame(width: 44, height: 5).padding(.top, 10)
            HStack {
                Text(RaceWords.history).font(IronroadStyle.gameFont(size: 30)).foregroundStyle(IronroadStyle.figure)
                Spacer()
                IronroadStyle.numberText(RaceWords.count(runs.alike.count, activity: runs.activity), size: 20)
                    .font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.muted)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 12).onEnded { if $0.translation.height > 60 { shut() } })
            HStack(spacing: 0) {
                ForEach(RunHistoryList.Order.allCases.filter { $0 != .nearest || runs.target.metres != nil }, id: \.self) { each in
                    Button { order = each } label: { IronroadStyle.wordsText(word(each), size: 20) }.buttonStyle(TrainPartStyle(isChosen: order == each, text: 20))
                        .accessibilityIdentifier("train.run.history.\(each.rawValue)")
                }
            }
            .modifier(TrainPartsFrame(height: 44))
            .padding(.horizontal, 16).padding(.bottom, 8)
            list
        }
        .frame(maxWidth: 620)
        .background { top.fill(Color(hex: 0x1C170F)).ignoresSafeArea(edges: .bottom) }
        .overlay(alignment: .top) {
            top.stroke(IronroadStyle.phoneBronze, lineWidth: 2).mask(alignment: .top) { Rectangle().frame(height: 24) }.allowsHitTesting(false)
        }
        .containerIdentifier("train.run.history")
    }

    private func word(_ order: RunHistoryList.Order) -> String {
        switch order {
        case .newest: RaceWords.newest
        case .fastest: RaceWords.fastest
        case .nearest: RaceWords.nearest(runs.target.metres ?? 0, runs.activity)
        }
    }

    private var list: some View {
        let list = RunHistoryList(runs.alike, order: order, plannedMetres: runs.target.metres, activity: runs.activity, isIndoor: runs.isIndoor,
                                  now: still ?? .now, calendar: .current)
        let lost = runs.lostMedals
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                ForEach(list.sections) { section in
                    Section {
                        ForEach(section.rows) { row($0, lost: lost[$0.id]) }
                    } header: {
                        if let heading = section.heading {
                            IronroadStyle.wordsText(heading, size: 20).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.figure)
                                .padding(.horizontal, 4).padding(.top, 10).padding(.bottom, 6)
                                .frame(maxWidth: .infinity, alignment: .leading).background(Color(hex: 0x1C170F))
                        }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 40)
        }
        .id(order)
    }

    private func row(_ row: RunHistoryList.Row, lost: MedalLost?) -> some View {
        let isChosen = runs.chosen == .history && row.id == runs.pickedID, shape = RoundedRectangle(cornerRadius: 8), colour = isChosen ? IronroadStyle.figure : IronroadStyle.cream
        return Button { shut { runs.pick(row.item) } } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: row.day).font(IronroadStyle.gameFont(size: 24)).foregroundStyle(colour)
                    IronroadStyle.wordsText(RaceWords.run(row.item, runs.activity), size: 20).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.muted)
                    if let lost {
                        IronroadStyle.wordsText(MedalWords.until(lost, now: still ?? .now, calendar: .current), size: 16)
                            .font(IronroadStyle.gameFont(size: 16)).foregroundStyle(TrainPalette.rest)
                            .multilineTextAlignment(.leading)
                            .accessibilityIdentifier("train.run.history.lost")
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let medal = row.item.medal { MedalMark(medal: medal, size: 92.0 / 3).padding(.trailing, 4) }
                Text(verbatim: unit.figure(row.item.secondsPerKilometre)).font(IronroadStyle.gameFont(size: 30)).foregroundStyle(colour)
                    .fixedSize()
            }
            .padding(.horizontal, 12).padding(.vertical, lost == nil ? 0 : 4).frame(minHeight: 62)
            .background { if isChosen { shape.fill(Color(hex: 0x2B2417)).strokeBorder(IronroadStyle.figure, lineWidth: 2) } }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.run.history.row")
    }
}
