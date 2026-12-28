import IronroadCore
import SwiftUI

/// "Run with": who runs beside you, chosen before START.
struct TrainGhostPicker: View {
    let activity: ActivityType
    let offers: [GhostOffer]
    @Binding var chosen: GhostOffer.Row
    @Binding var pace: Double
    let openHistory: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(activity == .walking ? RaceWords.walkWith : RaceWords.runWith)
                .font(IronroadStyle.gameFont(size: 30)).foregroundStyle(IronroadStyle.figure)
            ForEach(offers) { row($0) }
        }
        .containerIdentifier("train.run.with")
    }

    private func row(_ offer: GhostOffer) -> some View {
        let isChosen = offer.row == chosen, isOpen = isChosen && offer.row == .setPace, shape = RoundedRectangle(cornerRadius: 10)
        return VStack(spacing: 0) {
            Button {
                if offer.row == .history { openHistory() } else { chosen = offer.row }
            } label: {
                HStack(spacing: 0) {
                    figure(offer, isChosen: isChosen).frame(width: 76, height: 54)
                    VStack(alignment: .leading, spacing: 0) {
                        IronroadStyle.wordsText(offer.name, size: 25).font(IronroadStyle.gameFont(size: 25))
                            .foregroundStyle(isChosen ? IronroadStyle.figure : IronroadStyle.cream)
                        IronroadStyle.wordsText(offer.detail, size: 20).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.muted)
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 6)
                    Spacer(minLength: 8)
                    if let pace = offer.secondsPerKilometre, !isOpen {
                        Text(verbatim: PaceUnit.perKilometre.figure(pace)).font(IronroadStyle.gameFont(size: 32))
                            .foregroundStyle(isChosen ? IronroadStyle.figure : IronroadStyle.cream).fixedSize()
                    }
                    if offer.row == .history {
                        Image(systemName: "chevron.right").font(.system(size: 17, weight: .heavy)).foregroundStyle(IronroadStyle.muted)
                            .padding(.leading, 12)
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
        default: GhostFigure().opacity(isChosen ? 1 : 0.5)
        }
    }

    private var stepper: some View {
        HStack(spacing: 10) {
            Button("−") { pace = PaceUnit.perKilometre.stepped(pace, isFaster: true) }
                .buttonStyle(TrainQuietButtonStyle(width: 74, height: 46, text: 28)).accessibilityIdentifier("train.run.pace.faster")
            VStack(spacing: 0) {
                Text(verbatim: PaceUnit.perKilometre.words(pace)).font(IronroadStyle.gameFont(size: 32)).foregroundStyle(IronroadStyle.figure)
                    .accessibilityIdentifier("train.run.pace")
                Text(RaceWords.stepsOfPace).font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            Button("+") { pace = PaceUnit.perKilometre.stepped(pace, isFaster: false) }
                .buttonStyle(TrainQuietButtonStyle(width: 74, height: 46, text: 28)).accessibilityIdentifier("train.run.pace.slower")
        }
        .padding(.horizontal, 12).padding(.bottom, 12)
    }
}

/// Every past run, to pick one to race.
struct TrainRunHistoryPanel: View {
    let runs: [RunHistoryItem]
    let activity: ActivityType
    let plannedMetres: Double?
    let chosen: String?
    let pick: (RunHistoryItem) -> Void
    let close: () -> Void

    @State private var order: RunHistoryList.Order
    @State private var isUp = false
    @Environment(\.workoutMoment) private var moment
    @Environment(\.workoutInstant) private var still

    init(runs: [RunHistoryItem], activity: ActivityType, plannedMetres: Double?, chosen: String?, order: RunHistoryList.Order = .newest,
         pick: @escaping (RunHistoryItem) -> Void, close: @escaping () -> Void) {
        self.runs = runs
        self.activity = activity
        self.plannedMetres = plannedMetres
        self.chosen = chosen
        self.pick = pick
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
                IronroadStyle.numberText(RaceWords.count(runs.count, activity: activity), size: 20)
                    .font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.muted)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 12).onEnded { if $0.translation.height > 60 { shut() } })
            HStack(spacing: 0) {
                ForEach(RunHistoryList.Order.allCases.filter { $0 != .nearest || plannedMetres != nil }, id: \.self) { each in
                    Button(word(each)) { order = each }.buttonStyle(TrainPartStyle(isChosen: order == each, text: 20))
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
        case .newest: "Newest"
        case .fastest: "Fastest"
        case .nearest: "Nearest \(RaceWords.kilometres(plannedMetres ?? 0))"
        }
    }

    private var list: some View {
        let list = RunHistoryList(runs, order: order, plannedMetres: plannedMetres, activity: activity, now: still ?? .now, calendar: .current)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                ForEach(list.sections) { section in
                    Section {
                        ForEach(section.rows) { row($0) }
                    } header: {
                        if let title = section.title {
                            Text(verbatim: title).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.figure)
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

    private func row(_ row: RunHistoryList.Row) -> some View {
        let isChosen = row.id == chosen, shape = RoundedRectangle(cornerRadius: 8), colour = isChosen ? IronroadStyle.figure : IronroadStyle.cream
        return Button { shut { pick(row.item) } } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: row.day).font(IronroadStyle.gameFont(size: 24)).foregroundStyle(colour)
                    Text(verbatim: RaceWords.run(row.item)).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text(verbatim: PaceUnit.perKilometre.figure(row.item.secondsPerKilometre)).font(IronroadStyle.gameFont(size: 30)).foregroundStyle(colour)
                    .fixedSize()
            }
            .padding(.horizontal, 12).frame(minHeight: 62)
            .background { if isChosen { shape.fill(Color(hex: 0x2B2417)).strokeBorder(IronroadStyle.figure, lineWidth: 2) } }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.run.history.row")
    }
}
