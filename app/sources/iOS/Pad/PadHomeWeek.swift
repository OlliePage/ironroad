import IronroadCore
import SwiftUI

/// Reserve a strip across all the tiles only when this period has a mark.
@MainActor
struct PadRivalMarks {
    private var marked = Set<Date>()
    private(set) var legend: String?

    init(store: XPForecastPhoneStore, dates: [Date]) {
        for date in dates {
            if let day = store.rivalDay(date) {
                marked.insert(date)
                legend = day.legend
            }
        }
    }

    var hasMarks: Bool { legend != nil }

    @ViewBuilder func strip(on date: Date) -> some View {
        if hasMarks {
            ZStack {
                if marked.contains(date) { RivalForecastMark() }
            }
            .frame(height: 10)
        }
    }
}

/// A joint session carries its own label. Keep a separate day line only
/// for days Rook trains independently.
struct PadRivalHeadline: View {
    let store: XPForecastPhoneStore
    let date: Date
    let sessions: [XPForecastSessionPayload]

    var body: some View {
        if let day = store.rivalDay(date), !sessions.contains(where: { day.suggestion(for: $0) != nil }) {
            RivalForecastLabel(day.headline)
        }
    }
}

/// The title, the period and the two views of the forecast, which the week and
/// the month share. Where it is all too wide for one line the period goes below.
struct PadHomeForecastHeader: View {
    enum Showing { case week, month }

    let store: XPForecastPhoneStore
    let showing: Showing
    let label: String
    let isCurrent: Bool
    let canGoBack: Bool
    /// The month, when it covers the page it was opened from.
    var back: (() -> Void)?
    let turn: (Int) -> Void
    let today: () -> Void
    let show: (Showing) -> Void
    let plan: () -> Void
    var rivalLegend: String?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                title(size: 26)
                Spacer(minLength: 0)
                navigator(labelSize: 19).frame(width: 296)
                Spacer(minLength: 0)
                controls(padding: 14)
            }
            HStack(spacing: 5) {
                title(size: 22)
                Spacer(minLength: 0)
                navigator(labelSize: 17).frame(width: 254)
                Spacer(minLength: 0)
                controls(padding: 9)
            }
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    title(size: 24)
                    Spacer(minLength: 0)
                    controls(padding: 14)
                }
                navigator(labelSize: 19).frame(maxWidth: 320)
            }
        }
    }

    private func title(size: CGFloat) -> some View {
        HStack(spacing: 4) {
            if let back { PadHomeBack(action: back) }
            VStack(alignment: .leading, spacing: 2) {
                Text("XP FORECAST").font(IronroadStyle.gameFont(size: size)).foregroundStyle(IronroadStyle.figure).lineLimit(1).fixedSize()
                if let rivalLegend { RivalForecastLabel(rivalLegend) }
            }
        }
    }

    private func navigator(labelSize: CGFloat) -> some View {
        XPForecastPeriodNavigator(
            label: label, isCurrent: isCurrent, canGoBack: canGoBack, back: { turn(-1) }, forward: { turn(1) }, home: today,
            identifier: showing == .week ? "phone.home.forecast.week" : "phone.forecast.month.period", labelSize: labelSize, spacing: -2,
            keepsHome: true)
    }

    private func controls(padding: CGFloat) -> some View {
        HStack(spacing: 6) {
            segment("WEEK", .week, padding: padding, identifier: "pad.home.forecast.week")
            segment("MONTH", .month, padding: padding, identifier: "phone.home.forecast.month")
            Button(action: plan) {
                XPForecastPencil(colour: IronroadStyle.cream).scaleEffect(1.5)
                    .frame(width: 48, height: 44)
                    .background(IronroadStyle.frame, in: RoundedRectangle(cornerRadius: 4))
                    .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(IronroadStyle.skillBevel, lineWidth: 1) }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padHover(cornerRadius: 4)
            .accessibilityIdentifier("phone.home.forecast.edit")
        }
    }

    private func segment(_ words: String, _ view: Showing, padding: CGFloat, identifier: String) -> some View {
        let isOn = view == showing
        return Button { if !isOn { show(view) } } label: {
            Text(words).font(IronroadStyle.gameFont(size: 17)).lineLimit(1).fixedSize()
                .foregroundStyle(isOn ? IronroadStyle.figure : IronroadStyle.muted)
                .padding(.horizontal, padding)
                .frame(minHeight: 44)
                .background(isOn ? IronroadStyle.phoneSelectedTile : PadHomeStone.brown, in: RoundedRectangle(cornerRadius: 5))
                .overlay {
                    RoundedRectangle(cornerRadius: 5).strokeBorder(isOn ? Color(hex: 0xA67C45) : PadHomeStone.brownEdge, lineWidth: 1)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padHover(cornerRadius: 5)
        .accessibilityIdentifier(identifier)
    }
}

/// "‹ Back", for a page that covers the one it was opened from.
struct PadHomeBack: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Back", systemImage: "chevron.left").font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure)
                .frame(minWidth: 64, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padHover(cornerRadius: 5)
        .accessibilityIdentifier("phone.panel.back")
        .swipesBack(action)
    }
}

/// The name of a page that opens beside Home's cards.
struct PadHomePageTitle: View {
    let name: String

    var body: some View {
        IronroadStyle.numberText(name.uppercased(), size: PadPanes.Size.cardTitle).lineLimit(1)
            .foregroundStyle(IronroadStyle.figure)
    }
}

/// The forecast's week: seven days, the chosen one with what it is worth, and
/// beside that the chosen session's XP, exercise by exercise.
struct PadHomeWeek: View {
    @Bindable var store: XPForecastPhoneStore
    let place: HomePlace
    let plan: PlanPlace
    /// The session the player asked for; otherwise the day's first is shown.
    let breakdown: String?
    /// The pane's own height, or nil where the week stands in a page that
    /// scrolls and takes the height it needs.
    let height: CGFloat?
    let width: CGFloat
    /// Room for the breakdown beside the day.
    let showsBreakdown: Bool
    let tileHeight: CGFloat
    let dayWidth: CGFloat

    @Environment(\.padHomeIsShort) private var isShort
    private var gap: CGFloat { isShort ? 9 : 14 }
    private var model: XPForecastWeekModel { store.weekModel }
    private var tile: XPForecastWeekModel.Tile? { store.chosenTile }

    var body: some View {
        let model = model
        let marks = PadRivalMarks(store: store, dates: store.week == nil ? [] : model.tiles.map(\.day.start))
        VStack(spacing: gap) {
            PadHomeForecastHeader(
                store: store, showing: .week, label: model.label, isCurrent: store.weekOffset == 0, canGoBack: true,
                turn: { PadHomeWeek.turn($0, store: store, place: place) },
                today: { PadHomeWeek.showToday(store: store, place: place) },
                show: { _ in place.open(.month) },
                plan: { plan.open(on: tile?.day.start ?? store.today) }, rivalLegend: marks.legend)
            strip(model, marks).zIndex(1)
            Group {
                if store.week != nil {
                    day
                } else {
                    PadHomeUnread(load: store.weekLoad, what: "Reading your plan.") { Task { await store.refreshWeek() } }
                }
            }
            .frame(maxHeight: .infinity)
            .background(PadHomeStone.chosenDay.opacity(0.22), in: RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(PadPanes.outline, lineWidth: PadPanes.outlineWidth).allowsHitTesting(false) }
            if let week = store.week { totals(week, model) }
        }
    }

    static func turn(_ weeks: Int, store: XPForecastPhoneStore, place: HomePlace) {
        place.close()
        Task { await store.showWeek(offset: store.weekOffset + weeks) }
    }

    static func showToday(store: XPForecastPhoneStore, place: HomePlace) {
        place.close()
        let today = store.calendar.day(containing: store.today).start
        if store.weekOffset == 0 { store.selectedDay = today } else { Task { await store.showWeek(offset: 0, selecting: today) } }
    }

    private func strip(_ model: XPForecastWeekModel, _ marks: PadRivalMarks) -> some View {
        HStack(spacing: 7) {
            ForEach(model.tiles) { tile in
                let isChosen = tile.id == self.tile?.id
                Button {
                    store.selectedDay = tile.day.start
                    place.close()
                } label: {
                    PadHomeDayTile(tile: tile, marks: marks, isChosen: isChosen, isTarget: plan.isTarget(tile),
                                   guest: PadPlanCargo(on: tile, plan: plan, store: store), height: tileHeight, gap: gap)
                }
                .buttonStyle(.plain)
                .padHover(cornerRadius: 6)
                .accessibilityIdentifier("phone.forecast.day.\(tile.day.day)")
                .planDay(tile, plan: plan, store: store)
            }
        }
    }

    @ViewBuilder
    private var day: some View {
        if let tile {
            let session = tile.sessions.first { $0.planID == breakdown } ?? tile.sessions.first
            if let session {
                HStack(alignment: .top, spacing: 0) {
                    PadHomeFitted(scrolls: height != nil) { density in
                        PadHomeDay(store: store, plan: plan, tile: tile, session: session, isWide: !showsBreakdown, density: density,
                                   choose: { place.open(.session(planID: $0)) },
                                   openBreakdown: showsBreakdown ? nil : { place.open(.session(planID: session.planID)) })
                            .padding(.vertical, density == .roomy ? 14 : 10).padding(.horizontal, isShort ? 13 : 16)
                    }
                    .frame(width: showsBreakdown ? dayWidth : nil)
                    if showsBreakdown {
                        Rectangle().fill(PadHomeStone.divider).frame(width: 1).padding(.vertical, 14)
                        PadHomeFitted(scrolls: height != nil) { density in
                            XPForecastSessionReading(store: store, planID: session.planID) {
                                PadHomeBreakdown(session: session, density: density) {
                                    place.choose(exerciseID: $0, planID: session.planID)
                                }
                            }
                            .padding(.vertical, density == .roomy ? 14 : 10).padding(.horizontal, isShort ? 13 : 16)
                        }
                    }
                }
            } else if let actual = tile.actual {
                PadHomeFitted(scrolls: height != nil) { density in
                    PadHomeDoneDay(store: store, tile: tile, actual: actual, isRoomy: density == .roomy).padding(16)
                }
            } else if tile.state == .missed {
                PadHomeMissedDay(store: store, tile: tile, line: tile.dayLine(store.calendar))
            } else {
                PadHomeFreeDay(store: store, tile: tile, line: tile.dayLine(store.calendar)) { plan.open(on: tile.day.start) }
            }
        }
    }

    private func totals(_ week: XPForecastPayload, _ model: XPForecastWeekModel) -> some View {
        let hasRest = !week.isOver
        return HStack(spacing: 12) {
            total("Total level") { Text(model.totalLevel).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure) }
            total("Levels") { Text(model.levels).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure) }
            total("Kinetics") { Text(model.kinetics).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure) }
            // A week that is over has no plan left to set against a rest.
            if hasRest {
                Button { place.open(.compare) } label: {
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: isShort ? 3 : 7) {
                            Text("Against a week of rest").font(IronroadStyle.font(.body, size: PadPanes.Size.caption))
                                .foregroundStyle(IronroadStyle.muted).minimumScaleFactor(0.8)
                            Text(model.againstRest).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.progress)
                        }
                        Spacer(minLength: 0)
                        PhoneLinkChevron().foregroundStyle(IronroadStyle.cream)
                    }
                    .lineLimit(1)
                    .padHomeCard(seed: 4_620, padding: isShort ? 9 : 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padHover()
                .frame(width: min(262, width * 0.33))
                .accessibilityIdentifier("phone.home.forecast.compare")
            } else if let kept = model.kept {
                total(XPForecastWeekModel.Kept.title) {
                    Text(kept.words).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(kept.isShort ? IronroadStyle.lagging : IronroadStyle.progress)
                }
                .containerIdentifier("phone.home.forecast.kept")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func total(_ title: String, @ViewBuilder figure: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: isShort ? 3 : 7) {
            SectionLabel(title, colour: IronroadStyle.muted, size: PadPanes.Size.caption)
            figure()
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padHomeCard(seed: 4_610, padding: isShort ? 9 : 12)
    }
}

extension XPForecastPhoneStore {
    /// The day the week stands on beside Home: the player's, or the one the
    /// week opens on.
    var chosenTile: XPForecastWeekModel.Tile? {
        let model = weekModel
        let chosen = selectedDay.map { calendar.day(containing: $0).start }
        return model.tiles.first { $0.day.start == chosen } ?? model.openingTile
    }

    func showDay(of planID: String) {
        guard let session = session(planID: planID) else { return }
        let day = calendar.day(containing: session.plannedAt).start
        let offset = calendar.weekOffset(of: day, from: today)
        if weekOffset == offset { selectedDay = day } else { Task { await showWeek(offset: offset, selecting: day) } }
    }
}

/// How close together a panel's lines stand.
enum PadHomeDensity {
    case roomy, snug, dense
}

/// Fills the height it is given when its content fits. Where it does not, the
/// content is asked for closer together, and only then does it scroll.
struct PadHomeFitted<Content: View>: View {
    let scrolls: Bool
    @ViewBuilder let content: (PadHomeDensity) -> Content

    var body: some View {
        if scrolls {
            ViewThatFits(in: .vertical) {
                content(.roomy)
                content(.snug)
                content(.dense)
                ScrollView { content(.dense) }
                    .scrollIndicators(.hidden)
                    .contentMargins(.bottom, 0, for: .scrollContent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else {
            content(.roomy).frame(maxWidth: .infinity, alignment: .top)
        }
    }
}

/// A period that has not been read, over the whole of the area it would fill.
struct PadHomeUnread: View {
    let load: XPForecastPhoneStore.Load
    let what: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            if let message = load.failureMessage {
                IconAsset(.logBook).frame(width: 64, height: 64).grayscale(1).opacity(0.7)
                Text("FORECAST UNAVAILABLE").font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.cream)
                Text(message).font(IronroadStyle.font(.body, size: 18)).foregroundStyle(IronroadStyle.muted)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 420)
                Button(action: retry) {
                    Text("Try again").font(IronroadStyle.gameFont(size: 20)).padHomeBronzeButton().frame(width: 220)
                }
                .buttonStyle(.plain)
                .padHover(cornerRadius: 5)
                .accessibilityIdentifier("phone.forecast.retry")
            } else {
                ProgressView().tint(IronroadStyle.progress).controlSize(.large)
                Text("WORKING IT OUT...").font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.cream)
                Text(what).font(IronroadStyle.font(.body, size: 18)).foregroundStyle(IronroadStyle.muted)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 240, maxHeight: .infinity)
    }
}

/// One day. A gold border is today and nothing else; bronze is the day chosen,
/// joined to its figures below; green is a day that is done.
private struct PadHomeDayTile: View {
    let tile: XPForecastWeekModel.Tile
    let marks: PadRivalMarks
    let isChosen: Bool
    /// A session is held over it, or was just let go there.
    let isTarget: Bool
    let guest: PadPlanCargo?
    let height: CGFloat
    let gap: CGFloat

    private var isDone: Bool { tile.state == .done }
    private var isLow: Bool { height < 100 }
    private var iconSize: CGFloat { (isLow ? 32 : 44) - (marks.hasMarks ? 6 : 0) }

    var body: some View {
        VStack(spacing: 0) {
            IronroadStyle.numberText("\(tile.weekday.uppercased()) \(tile.day.day)", size: PadPanes.Size.caption).lineLimit(1)
                .foregroundStyle(tile.isToday ? IronroadStyle.figure : IronroadStyle.cream)
            Spacer(minLength: 0)
            icon.frame(height: iconSize)
            Spacer(minLength: 0)
            figure.frame(height: 20)
            marks.strip(on: tile.day.start)
        }
        .padding(.vertical, (isLow ? 6 : 9) - (marks.hasMarks ? 2 : 0))
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(fill, in: RoundedRectangle(cornerRadius: 6))
        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(edge, lineWidth: 1) }
        .overlay(alignment: .topTrailing) {
            if tile.raisesPower {
                Image("EquipmentWeapon").resizable().interpolation(.none).scaledToFit().frame(width: 20, height: 20).padding(isLow ? 1 : 3)
            }
        }
        .overlay(alignment: .topLeading) {
            if isDone, !tile.missed.isEmpty { XPForecastCross(size: 10).padding(isLow ? 4 : 6) }
        }
        .opacity(tile.state == .past ? 0.55 : 1)
        .padChosen(isChosen, joins: .bottom, gap: gap, cornerRadius: 6, fill: PadHomeStone.chosenDay)
        .overlay {
            if isTarget || tile.isToday {
                RoundedRectangle(cornerRadius: 6).strokeBorder(isTarget ? IronroadStyle.cream : IronroadStyle.figure, lineWidth: 2)
            }
        }
    }

    @ViewBuilder
    private var icon: some View {
        if let skill = tile.topSkill ?? guest?.topSkill {
            SkillIcon(skill: skill).frame(width: iconSize, height: iconSize).opacity(tile.topSkill == nil ? 0.55 : 1)
        } else {
            switch tile.icon {
            case .done: XPForecastTick(size: 24).foregroundStyle(IronroadStyle.progress)
            case .missed: XPForecastCross(size: 24)
            case .add:
                Text("+").font(IronroadStyle.gameFont(size: 30)).foregroundStyle(IronroadStyle.figure)
            case .skill, .blank: Color.clear
            }
        }
    }

    @ViewBuilder
    private var figure: some View {
        if let figure = tile.figure {
            Text(figure).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(tile.levels > 0 ? IronroadStyle.progress : IronroadStyle.muted)
        } else {
            Color.clear
        }
    }

    private var fill: Color {
        if isChosen { return PadHomeStone.chosenDay }
        if isDone { return Color(hex: 0x1E3A27) }
        if tile.state == .missed { return XPForecastMissed.fill }
        return tile.isToday ? Color(hex: 0x3A2F1A) : PadHomeStone.brown
    }

    private var edge: Color {
        isDone ? Color(hex: 0x2F7A4D) : tile.state == .missed ? XPForecastMissed.edge : PadHomeStone.brownEdge
    }
}

/// The chosen day's session: its name, what it is worth, the levels it brings.
private struct PadHomeDay: View {
    let store: XPForecastPhoneStore
    let plan: PlanPlace
    let tile: XPForecastWeekModel.Tile
    let session: XPForecastSessionPayload
    /// The whole width is the day's, so its level-ups stand in two columns.
    let isWide: Bool
    let density: PadHomeDensity
    let choose: (String) -> Void
    let openBreakdown: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            if !isWide || tile.actual != nil || tile.sessions.count > 1 { day }
            if let actual = tile.actual {
                XPForecastEarnedRow(actual: actual)
                Rectangle().fill(PadHomeStone.rule).frame(height: 1)
            }
            PadRivalHeadline(store: store, date: tile.day.start, sessions: tile.sessions)
            if tile.sessions.count > 1 { sessions }
            XPForecastSessionReading(store: store, planID: session.planID) { worth }
            if let openBreakdown {
                Button(action: openBreakdown) {
                    Text("XP breakdown ›").font(IronroadStyle.gameFont(size: 20)).padHomeBronzeButton()
                }
                .buttonStyle(.plain)
                .padHover(cornerRadius: 5)
                .accessibilityIdentifier("phone.home.forecast.breakdown")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var day: some View {
        SectionLabel(tile.dayLine(store.calendar), colour: tile.state == .done ? IronroadStyle.progress : IronroadStyle.muted,
                     size: PadPanes.Size.caption)
    }

    /// A day with several sessions shows one of them; the others are here.
    private var sessions: some View {
        let layout = isWide ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 6))
        return layout {
            ForEach(tile.sessions, id: \.planID) { other in
                let isOn = other.planID == session.planID
                Button { choose(other.planID) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(other.title).font(IronroadStyle.gameFont(size: 17)).lineLimit(1)
                            .foregroundStyle(isOn ? IronroadStyle.figure : IronroadStyle.muted)
                        if let suggestion = store.rivalDay(tile.day.start)?.suggestion(for: other) {
                            RivalForecastLabel(suggestion)
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .background(isOn ? IronroadStyle.phoneSelectedTile : PadHomeStone.brown, in: RoundedRectangle(cornerRadius: 5))
                    .overlay {
                        RoundedRectangle(cornerRadius: 5).strokeBorder(isOn ? Color(hex: 0xA67C45) : PadHomeStone.brownEdge, lineWidth: 1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padHover(cornerRadius: 5)
                .accessibilityIdentifier("phone.home.forecast.session.\(other.planID)")
                .planDrag(.moving(planID: other.planID, from: tile.day.start), plan: plan, store: store)
            }
        }
    }

    private var spacing: CGFloat { density == .roomy ? 10 : 6 }

    private var worth: some View {
        VStack(alignment: .leading, spacing: spacing) {
            if isWide {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        if tile.actual == nil, tile.sessions.count == 1 { day }
                        name
                    }
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 8) {
                        estimate
                        missing
                    }
                }
            } else {
                name
                estimate
                missing
            }
            Rectangle().fill(PadHomeStone.rule).frame(height: 1)
            if session.levelUps.isEmpty, !session.skills.isEmpty {
                Text(XPForecastSessionPayload.noLevelUps)
                    .font(IronroadStyle.font(.body, size: 17)).foregroundStyle(IronroadStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            PadHomeLevelUps(session: session, isCompact: isWide, density: density)
            if !isWide {
                Rectangle().fill(PadHomeStone.rule).frame(height: 1)
                PadHomePowerLine(session: session).frame(minHeight: density == .roomy ? 40 : 32)
            }
        }
    }

    private var name: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(session.title).font(IronroadStyle.gameFont(size: 22)).lineLimit(2).foregroundStyle(IronroadStyle.figure)
            if tile.sessions.count == 1, let suggestion = store.rivalDay(tile.day.start)?.suggestion(for: session) {
                RivalForecastLabel(suggestion)
            }
        }
        .contentShape(Rectangle())
        .planDrag(.moving(planID: session.planID, from: tile.day.start), plan: plan, store: store)
    }

    private var estimate: some View {
        HStack(spacing: 10) {
            XPForecastSessionEstimate(session: session, size: 18)
            if session.kineticsForged > 0 { XPForecastKinetics(text: "+\(session.kineticsForged)", size: 18) }
        }
    }

    @ViewBuilder
    private var missing: some View {
        if !session.coverage.isComplete, session.coverage.estimatedExerciseCount > 0 {
            Text(XPForecastPlanText.meta(session.coverage))
                .font(IronroadStyle.font(.body, size: PadPanes.Size.small)).foregroundStyle(IronroadStyle.lagging)
        }
    }
}

/// "Power 49", and where the session raises it, from what.
struct PadHomePowerLine: View {
    let session: XPForecastSessionPayload
    var iconSize: CGFloat = 30
    var textSize: CGFloat = 20

    var body: some View {
        HStack(spacing: 10) {
            Image("EquipmentWeapon").resizable().interpolation(.none).scaledToFit().frame(width: iconSize, height: iconSize)
            Text("Power \(session.powerAfter)").font(IronroadStyle.gameFont(size: textSize)).foregroundStyle(IronroadStyle.figure)
            Spacer(minLength: 0)
            if session.powerAfter > session.powerBefore {
                HStack(spacing: 5) {
                    Text("\(session.powerBefore) ›").foregroundStyle(IronroadStyle.muted)
                    Text("\(session.powerAfter)").foregroundStyle(IronroadStyle.progress)
                }
                .font(IronroadStyle.gameFont(size: 18))
            }
        }
        .lineLimit(1)
    }
}

/// Each skill a session levels, with how far the next level is. Compact, they
/// stand in two columns and Power takes the place after the last.
struct PadHomeLevelUps: View {
    let session: XPForecastSessionPayload
    var isCompact = false
    var density = PadHomeDensity.roomy

    private struct Row {
        let skill: Skill
        /// Nil for a skill that only moves closer to its next level.
        let from: Int?
        let level: Int
        let next: String?
    }

    /// The level-ups; without any, the skills the session feeds most.
    private var rows: [Row] {
        let nexts = Dictionary(session.levelTiles.map { ($0.skill, $0.next) }, uniquingKeysWith: { first, _ in first })
        if session.levelUps.isEmpty {
            return session.levelTiles.prefix(6).map { Row(skill: $0.skill, from: nil, level: $0.level, next: $0.next) }
        }
        return session.levelUps.compactMap { up in
            Skill(rawValue: up.skill).map { Row(skill: $0, from: up.from, level: up.to, next: nexts[$0] ?? nil) }
        }
    }

    var body: some View {
        if isCompact {
            // Down the first column, then down the second.
            let lines = (rows.count + 2) / 2
            HStack(alignment: .top, spacing: 28) {
                VStack(spacing: 0) { ForEach(0..<lines, id: \.self) { place($0) } }
                VStack(spacing: 0) { ForEach(lines..<(2 * lines), id: \.self) { place($0) } }
            }
        } else {
            VStack(spacing: 0) {
                ForEach(rows, id: \.skill) { row($0).frame(minHeight: density == .dense ? 34 : density == .snug ? 42 : 46, maxHeight: 82) }
            }
        }
    }

    @ViewBuilder
    private func place(_ index: Int) -> some View {
        Group {
            if rows.indices.contains(index) {
                row(rows[index])
            } else if index == rows.count {
                PadHomePowerLine(session: session, iconSize: 26, textSize: 18)
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 34)
    }

    /// No room under a name for how far the next level is.
    private var isShallow: Bool { isCompact || density == .dense }

    private var iconSize: CGFloat { isShallow ? 28 : density == .snug ? 36 : 40 }

    private func row(_ row: Row) -> some View {
        HStack(spacing: 10) {
            SkillIcon(skill: row.skill).frame(width: iconSize, height: iconSize)
            VStack(alignment: .leading, spacing: density == .snug ? 1 : 4) {
                Text(row.skill.displayName).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.cream)
                if !isShallow, let next = row.next { way(to: next) }
            }
            Spacer(minLength: 4)
            if let from = row.from {
                HStack(spacing: 5) {
                    Text("\(from) ›").foregroundStyle(IronroadStyle.muted)
                    Text("\(row.level)").foregroundStyle(IronroadStyle.progress)
                }
                .font(IronroadStyle.gameFont(size: 18))
                .fixedSize()
            } else if isShallow, let next = row.next {
                way(to: next)
            } else {
                Text("\(row.level)").font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.muted)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity)
    }

    private func way(to next: String) -> some View {
        Text(next).font(IronroadStyle.font(.body, size: PadPanes.Size.caption)).foregroundStyle(IronroadStyle.muted)
            .minimumScaleFactor(0.8)
    }
}

/// A session's XP, exercise by exercise. Each opens its sets.
struct PadHomeBreakdown: View {
    let session: XPForecastSessionPayload
    let density: PadHomeDensity
    let open: (String) -> Void

    var body: some View {
        let count = session.coverage.exerciseCount
        VStack(alignment: .leading, spacing: 0) {
            PadHomeHeading(title: "XP breakdown", detail: "\(count) exercise\(count == 1 ? "" : "s")")
                .padding(.bottom, density == .roomy ? 10 : 6)
            ForEach(session.exercises, id: \.exerciseID) { exercise in
                rule
                Button { open(exercise.exerciseID) } label: {
                    PadHomeExerciseLine(title: exercise.title, detail: exercise.setsLine, density: density) {
                        if exercise.hasNoWeight {
                            Text(XPForecastGapNotice.addWeight).font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.figure)
                        } else {
                            XPForecastEstimateBadge(xp: exercise.xp, size: 18)
                            PhoneLinkChevron().foregroundStyle(IronroadStyle.cream)
                        }
                    }
                }
                .buttonStyle(.plain)
                .padHover(cornerRadius: 5)
                .accessibilityIdentifier("phone.forecast.session.exercise.\(exercise.exerciseID)")
            }
            ForEach(Array(session.activities.enumerated()), id: \.offset) { _, activity in
                rule
                PadHomeExerciseLine(title: activity.title, detail: "Cardio", density: density) { XPForecastEstimateBadge(xp: activity.xp, size: 18) }
            }
            ForEach(XPForecastGapNotice(coverage: session.coverage, exercises: session.exercises).others) { gap in
                rule
                PadHomeExerciseLine(title: gap.title, detail: gap.line ?? "", density: density) {
                    Text("?").font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.muted).padding(.trailing, 24)
                }
            }
            rule
            PadHomeAssumptions(session: session).padding(.top, density == .roomy ? 12 : 7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var rule: some View { Rectangle().fill(PadHomeStone.rule).frame(height: 1) }
}

struct PadHomeAssumptions: View {
    let session: XPForecastSessionPayload

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(session.assumptions, id: \.self) { line in
                Text(line).font(IronroadStyle.font(.body, size: PadPanes.Size.caption)).foregroundStyle(IronroadStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct PadHomeExerciseLine<Figure: View>: View {
    let title: String
    let detail: String
    let density: PadHomeDensity
    @ViewBuilder let figure: () -> Figure

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: density == .roomy ? 5 : 1) {
                Text(title).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.cream)
                if !detail.isEmpty {
                    IronroadStyle.numberText(detail, size: PadPanes.Size.caption).foregroundStyle(IronroadStyle.muted)
                }
            }
            Spacer(minLength: 4)
            figure()
        }
        .lineLimit(1)
        // Whatever its words take, a row is a whole finger high.
        .frame(minHeight: density == .roomy ? 52 : 44, maxHeight: 82)
        .contentShape(Rectangle())
    }
}

/// A day gone well: what it earned, and every level it brought.
private struct PadHomeDoneDay: View {
    let store: XPForecastPhoneStore
    let tile: XPForecastWeekModel.Tile
    let actual: XPForecastActualDayPayload
    /// The prizes are as large as the panel lets them be.
    let isRoomy: Bool

    private var tileHeight: CGFloat { isRoomy ? 150 : 88 }
    private var art: CGFloat { isRoomy ? 84 : 64 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(tile.dayLine(store.calendar), colour: tile.state == .done ? IronroadStyle.progress : IronroadStyle.muted,
                                 size: PadPanes.Size.caption)
                    Text(actual.titles.isEmpty ? "Training" : actual.titles.joined(separator: " · "))
                        .font(IronroadStyle.gameFont(size: 24)).lineLimit(2).foregroundStyle(IronroadStyle.cream)
                }
                Spacer(minLength: 4)
                XPForecastEarnedBadge(xp: actual.xp, size: 22)
                if actual.kineticsForged > 0 { XPForecastKinetics(text: "+\(actual.kineticsForged)", size: 22) }
            }
            PadRivalHeadline(store: store, date: tile.day.start, sessions: tile.sessions)
            if !tile.missed.isEmpty { XPForecastMissedRows(titles: tile.missed, size: 20) }
            Rectangle().fill(PadHomeStone.rule).frame(height: 1)
            let ups = actual.levelUps.compactMap { up in Skill(rawValue: up.skill).map { (skill: $0, up: up) } }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 10)], spacing: 10) {
                ForEach(ups, id: \.up.skill) { item in
                    HStack(spacing: 12) {
                        SkillIcon(skill: item.skill).frame(width: art, height: art)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(item.skill.displayName).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure)
                                .minimumScaleFactor(0.7)
                            HStack(spacing: 6) {
                                Text("\(item.up.from) ›").foregroundStyle(IronroadStyle.muted)
                                Text("\(item.up.to)").foregroundStyle(IronroadStyle.progress)
                            }
                            .font(IronroadStyle.gameFont(size: 24))
                        }
                        Spacer(minLength: 0)
                    }
                    .lineLimit(1)
                    .padding(12)
                    .frame(minHeight: tileHeight)
                    .background(PadHomeStone.slot, in: RoundedRectangle(cornerRadius: 6))
                    .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(PadHomeStone.slotEdge, lineWidth: 1) }
                }
                if actual.raisesPower {
                    HStack(spacing: 12) {
                        Image("EquipmentWeapon").resizable().interpolation(.none).scaledToFit().frame(width: art, height: art)
                        Text("Power level \(actual.powerAfter)").font(IronroadStyle.gameFont(size: 20)).lineLimit(2)
                            .foregroundStyle(IronroadStyle.figure)
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .frame(minHeight: tileHeight)
                    .background(PadHomeStone.slot, in: RoundedRectangle(cornerRadius: 6))
                    .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(IronroadStyle.figure.opacity(0.7), lineWidth: 1) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A day that was planned for and not trained: what it was, and that it was missed.
private struct PadHomeMissedDay: View {
    let store: XPForecastPhoneStore
    let tile: XPForecastWeekModel.Tile
    let line: String

    var body: some View {
        VStack(spacing: 16) {
            SectionLabel(line, colour: tile.dayColour, size: PadPanes.Size.caption)
            PadRivalHeadline(store: store, date: tile.day.start, sessions: tile.sessions)
            XPForecastMissedRows(titles: tile.missed, size: 24).frame(maxWidth: 480)
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 220, maxHeight: .infinity)
    }
}

/// Nothing planned: the whole panel says so, and offers to change it.
private struct PadHomeFreeDay: View {
    let store: XPForecastPhoneStore
    let tile: XPForecastWeekModel.Tile
    let line: String
    let add: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            SectionLabel(line, colour: IronroadStyle.muted, size: PadPanes.Size.caption)
            IronroadStyle.numberText(tile.canPlan ? XPForecastWeekModel.Tile.nothingPlanned : XPForecastWeekModel.Tile.restDay, size: 24)
                .foregroundStyle(IronroadStyle.cream)
            PadRivalHeadline(store: store, date: tile.day.start, sessions: tile.sessions)
            if tile.canPlan {
                Button(action: add) {
                    Text("+ Add to day").font(IronroadStyle.gameFont(size: 20)).padHomeBronzeButton(height: 50).frame(width: 240)
                }
                .buttonStyle(.plain)
                .padHover(cornerRadius: 5)
                .accessibilityIdentifier("phone.home.forecast.add")
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 220, maxHeight: .infinity)
    }
}

/// Before anything is planned: Power with a question mark, seven unknown days
/// and the one thing to do about them, over the whole work area.
struct PadHomeTeaser: View {
    let week: XPForecastPayload
    let height: CGFloat?
    let setUp: () -> Void

    var body: some View {
        let isTall = (height ?? 700) >= 680
        VStack(spacing: 0) {
            XPForecastBandTitle(size: isTall ? 28 : 24).frame(maxWidth: .infinity, minHeight: isTall ? 72 : 54)
                .background(IronroadStyle.phoneFrame)
            Rectangle().fill(IronroadStyle.phoneBronze).frame(height: 2)
            VStack(spacing: 0) {
                Spacer(minLength: 14)
                medallion(isTall ? 200 : 130)
                Spacer(minLength: 14)
                HStack(spacing: 8) {
                    ForEach(["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"], id: \.self) { day in
                        VStack(spacing: 0) {
                            IronroadStyle.numberText(day, size: PadPanes.Size.caption).foregroundStyle(Color(hex: 0xC9BFA0))
                            Text("?").font(IronroadStyle.gameFont(size: 40)).foregroundStyle(IronroadStyle.figure)
                                .frame(maxHeight: .infinity)
                        }
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: 96, maxHeight: 176)
                        .background(IronroadStyle.skillStone, in: RoundedRectangle(cornerRadius: 6))
                        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(IronroadStyle.skillEdge, lineWidth: 1) }
                    }
                }
                Spacer(minLength: 14)
                Text("See what your week will earn").font(IronroadStyle.gameFont(size: isTall ? PadPanes.Size.cardTitle : 22))
                    .foregroundStyle(IronroadStyle.cream).multilineTextAlignment(.center)
                    .padding(.bottom, isTall ? 26 : 14)
                Button(action: setUp) {
                    Text("Set up ›").font(IronroadStyle.gameFont(size: 25)).padHomeBronzeButton(height: isTall ? 62 : 50)
                        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(IronroadStyle.figure, lineWidth: 2) }
                }
                .buttonStyle(.plain)
                .padHover(cornerRadius: 5)
                .accessibilityIdentifier("phone.home.forecast.set-up")
            }
            .padding(isTall ? 28 : 18)
        }
        .frame(maxHeight: .infinity)
        .modifier(XPForecastGoldCard())
    }

    private func medallion(_ size: CGFloat) -> some View {
        HStack(spacing: size / 6) {
            Image("EquipmentWeapon").resizable().interpolation(.none).scaledToFit()
                .frame(width: size > 150 ? 110 : 66, height: size > 150 ? 110 : 66)
                .frame(width: size, height: size)
                .background(Color(hex: 0x1B160E), in: Circle())
                .overlay { Circle().strokeBorder(IronroadStyle.phoneBronze, lineWidth: 3) }
                .shadow(color: IronroadStyle.figure.opacity(0.35), radius: 14)
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text("\(week.now.power)").font(IronroadStyle.gameFont(size: size * 0.44)).foregroundStyle(IronroadStyle.cream)
                Text("›").font(IronroadStyle.gameFont(size: size * 0.26)).foregroundStyle(IronroadStyle.phoneBronze)
                Text("?").font(IronroadStyle.gameFont(size: size * 0.52)).foregroundStyle(IronroadStyle.figure)
                    .shadow(color: IronroadStyle.figure.opacity(0.6), radius: 8)
            }
        }
    }
}
