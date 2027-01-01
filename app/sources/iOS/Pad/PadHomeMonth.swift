import IronroadCore
import SwiftUI

/// The month, with the chosen day and where the month ends always in view
/// below it.
struct PadHomeMonth: View {
    @Bindable var store: XPForecastPhoneStore
    @Bindable var place: HomePlace
    let plan: PlanPlace
    let isCovering: Bool
    /// The room the page has. A shallow one drops the names from the days.
    let size: CGSize
    /// The height of everything but the weeks, which share what is left.
    @State private var otherHeight: CGFloat = 300

    /// The player's day while it is in the month on show; otherwise today, or
    /// the month's first.
    private func chosen(in model: XPForecastMonthModel) -> XPForecastMonthModel.Cell? {
        let days = model.cells.filter(\.inMonth)
        return days.first { $0.day.start == place.monthDay } ?? days.first(where: \.isToday) ?? days.first
    }

    var body: some View {
        let model = store.monthModel
        let failure = store.month == nil ? store.monthLoad.failureMessage : nil
        let cell = chosen(in: model)
        let weeks = CGFloat((model.cells.count + 6) / 7)
        let marks = PadRivalMarks(store: store, dates: store.month == nil ? [] : model.cells.filter(\.inMonth).map(\.day.start))
        let dayHeight = dayHeight(weeks: weeks)
        // Six weeks and a long day may be more than the shallowest page holds
        // at a size a finger can use.
        ScrollView {
            VStack(spacing: isShallow ? 8 : 12) {
                PadHomeForecastHeader(
                    store: store, showing: .month, label: model.label, isCurrent: store.monthOffset == 0,
                    canGoBack: store.monthOffset > 0, back: isCovering ? { place.back() } : nil,
                    turn: { months in Task { await store.showMonth(offset: store.monthOffset + months) } },
                    today: {
                        place.monthDay = nil
                        Task { await store.showMonth(offset: 0) }
                    },
                    show: { _ in place.close() },
                    plan: { plan.open(on: cell.map(\.day.start) ?? store.today) })
                grid(model, chosen: cell, dayHeight: dayHeight, marks: marks)
                    .overlay {
                        if store.month == nil {
                            PadHomeUnread(load: store.monthLoad, what: "Reading your month.") { Task { await store.refreshMonth() } }
                                .background(IronroadStyle.well.opacity(failure == nil ? 0.6 : 0.94), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                XPForecastMonthLegend(isPad: true).frame(maxWidth: .infinity, alignment: .leading)
                if store.month != nil {
                    HStack(alignment: .top, spacing: 12) {
                        if let cell { detail(cell) }
                        end(model).frame(width: endWidth)
                    }
                    // Kept steady, so the weeks stay where they are as days are chosen.
                    .frame(minHeight: lowerHeight)
                    .fixedSize(horizontal: false, vertical: true)
                } else if failure == nil {
                    Color.clear.frame(height: lowerHeight)
                }
            }
            .onGeometryChange(for: CGFloat.self) { ($0.size.height - weeks * dayHeight).rounded(.up) } action: { otherHeight = $0 }
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .task { await store.refreshMonth() }
        .containerIdentifier("phone.forecast.month")
    }

    private var isShallow: Bool { size.height < 700 }
    private var showsLevels: Bool { size.height >= 780 }
    private var lowerHeight: CGFloat { showsLevels ? 208 : 146 }

    private func dayHeight(weeks: CGFloat) -> CGFloat {
        guard weeks > 0 else { return 0 }
        return min(150, max(44, ((size.height - otherHeight) / weeks).rounded(.down)))
    }

    private var endWidth: CGFloat { size.width >= 700 ? 190 : 170 }

    private func grid(_ model: XPForecastMonthModel, chosen: XPForecastMonthModel.Cell?, dayHeight: CGFloat, marks: PadRivalMarks) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"], id: \.self) { day in
                    Text(day).font(IronroadStyle.gameFont(size: PadPanes.Size.caption)).foregroundStyle(IronroadStyle.muted)
                        .frame(maxWidth: .infinity)
                }
            }
            ForEach(Array(stride(from: 0, to: model.cells.count, by: 7)), id: \.self) { first in
                HStack(spacing: 6) {
                    ForEach(model.cells[first..<min(first + 7, model.cells.count)]) { cell in
                        Button { if cell.canBeChosen { place.monthDay = cell.day.start } } label: {
                            PadHomeMonthCell(cell: cell, marks: marks, isChosen: cell.id == chosen?.id)
                        }
                        .buttonStyle(.plain)
                        .allowsHitTesting(cell.canBeChosen)
                        .padHover(cornerRadius: 5)
                        .accessibilityIdentifier("phone.forecast.month.day.\(cell.day.month)-\(cell.day.day)")
                    }
                }
                .frame(height: dayHeight)
            }
        }
    }

    private func detail(_ cell: XPForecastMonthModel.Cell) -> some View {
        let title = store.calendar.dayTitle(cell.day)
        let rival = store.rivalDay(cell.day.start)
        let joined = rival?.joinedSession(in: cell.sessions)
        let dayHeading = rival != nil && joined == nil && !cell.sessions.isEmpty
        return VStack(alignment: .leading, spacing: 10) {
            if dayHeading {
                Text(title).font(IronroadStyle.font(.body, size: 17)).foregroundStyle(IronroadStyle.muted)
                    .rivalStatus(rival)
            }
            if let actual = cell.actual {
                SectionLabel(cell.state == .done ? "Done" : title, colour: IronroadStyle.progress, size: PadPanes.Size.caption)
                HStack(spacing: 10) {
                    Text(actual.titles.joined(separator: " · ")).font(IronroadStyle.gameFont(size: 21)).lineLimit(1)
                        .foregroundStyle(IronroadStyle.cream)
                    Spacer(minLength: 4)
                    XPForecastEarnedBadge(xp: actual.xp, size: 18)
                }
                if !dayHeading {
                    Text(title).font(IronroadStyle.font(.body, size: 17)).foregroundStyle(IronroadStyle.muted)
                        .rivalStatus(joined == nil ? rival : nil)
                }
            }
            if !cell.missed.isEmpty {
                if cell.actual == nil && !dayHeading {
                    SectionLabel(title, colour: IronroadStyle.lagging, size: PadPanes.Size.caption)
                        .rivalStatus(joined == nil ? rival : nil)
                }
                XPForecastMissedRows(titles: cell.missed, size: 21)
            }
            if cell.actual == nil && cell.sessions.isEmpty && cell.missed.isEmpty {
                SectionLabel("Nothing planned", colour: IronroadStyle.muted, size: PadPanes.Size.caption)
                HStack {
                    Text("Rest day · \(title)").font(IronroadStyle.gameFont(size: 21)).foregroundStyle(IronroadStyle.cream)
                        .rivalStatus(rival)
                    Spacer(minLength: 4)
                    Button { plan.open(on: cell.day.start) } label: {
                        Text("+ Add to day").font(IronroadStyle.gameFont(size: 18)).padHomeBronzeButton().frame(width: 160)
                    }
                    .buttonStyle(.plain)
                    .padHover(cornerRadius: 5)
                    .accessibilityIdentifier("phone.forecast.month.add")
                }
                .frame(maxHeight: .infinity)
            } else {
                let others = CGFloat(cell.sessions.count - 1)
                let room = size.width - endWidth - 12 - 28 - others * 29
                // Three or more share the width evenly.
                let width = others > 1 ? room / (others + 1) : room - others * 140
                HStack(alignment: .top, spacing: 14) {
                    ForEach(Array(cell.sessions.enumerated()), id: \.element.planID) { index, session in
                        if index > 0 { Rectangle().fill(PadHomeStone.divider).frame(width: 1) }
                        Button { place.push(.session(planID: session.planID)) } label: {
                            planned(session, title: dayHeading ? nil : title, isFirst: index == 0, width: width,
                                    day: joined == session.planID ? rival : nil)
                        }
                        .frame(width: index > 0 && others == 1 ? 140 : nil)
                        .buttonStyle(.plain)
                        .padHover(cornerRadius: 5)
                        .accessibilityIdentifier("phone.forecast.month.session")
                    }
                }
            }
        }
        .padding(isShallow ? 10 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(PadHomeStone.chosenDay.opacity(0.22), in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(PadPanes.outline, lineWidth: PadPanes.outlineWidth).allowsHitTesting(false) }
    }

    /// The day's first session has the width; any others stand beside it with
    /// their own figures and no more.
    private func planned(_ session: XPForecastSessionPayload, title: String?, isFirst: Bool, width: CGFloat, day: RivalForecastDay?) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionLabel("Planned", colour: IronroadStyle.figure, size: PadPanes.Size.caption)
            pair(isWide: isFirst) {
                Text(session.title).font(IronroadStyle.gameFont(size: 21)).lineLimit(isFirst ? 1 : 2)
                    .foregroundStyle(IronroadStyle.cream).multilineTextAlignment(.leading)
            } trailing: {
                XPForecastSessionEstimate(session: session, size: 18)
            }
            if title != nil || session.kineticsForged > 0 {
                pair(isWide: isFirst) {
                    if let title {
                        Text(title).font(IronroadStyle.font(.body, size: 17)).foregroundStyle(IronroadStyle.muted)
                            .rivalStatus(day)
                    }
                } trailing: {
                    if session.kineticsForged > 0 { XPForecastKinetics(text: "+\(session.kineticsForged)", size: 18) }
                }
            }
            if session.raisesPower {
                Text("This session takes Power to \(session.powerAfter)")
                    .font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.figure)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
            // The first few, so that a shallow page still shows the whole month.
            if isFirst, !session.levelUps.isEmpty, showsLevels {
                Rectangle().fill(PadHomeStone.rule).frame(height: 1)
                let isNamed = width >= 330
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: isNamed ? 2 : 3), alignment: .leading, spacing: 8) {
                    ForEach(session.levelUps.prefix(isNamed ? 4 : 6), id: \.skill) { up in
                        if let skill = Skill(rawValue: up.skill) {
                            HStack(spacing: 6) {
                                SkillIcon(skill: skill).frame(width: 28, height: 28)
                                if isNamed {
                                    Text(skill.displayName).foregroundStyle(IronroadStyle.cream).minimumScaleFactor(0.8)
                                    Spacer(minLength: 0)
                                }
                                Text("\(up.from) ›").foregroundStyle(IronroadStyle.muted).fixedSize()
                                Text("\(up.to)").foregroundStyle(IronroadStyle.progress).fixedSize()
                                if !isNamed { Spacer(minLength: 0) }
                            }
                            .font(IronroadStyle.gameFont(size: PadPanes.Size.small)).lineLimit(1)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func pair(isWide: Bool, @ViewBuilder leading: () -> some View, @ViewBuilder trailing: () -> some View) -> some View {
        let line = isWide ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 9))
        return line {
            leading()
            if isWide { Spacer(minLength: 4) }
            trailing()
        }
    }

    private func end(_ model: XPForecastMonthModel) -> some View {
        VStack(alignment: .leading, spacing: isShallow ? 5 : 10) {
            if model.showsEndFigures {
                SectionLabel("End of month", colour: IronroadStyle.muted, size: PadPanes.Size.caption)
                HStack(spacing: 8) {
                    Image("EquipmentWeapon").resizable().interpolation(.none).scaledToFit().frame(width: 30, height: 30)
                    Text("\(model.endPower)").font(IronroadStyle.gameFont(size: 28)).foregroundStyle(IronroadStyle.figure)
                }
                Text("Total \(model.endTotalLevel)").font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.cream)
            }
            if let milestone = model.milestone {
                if model.showsEndFigures { Rectangle().fill(PadHomeStone.rule).frame(height: 1) }
                SectionLabel("Next milestone", colour: IronroadStyle.muted, size: PadPanes.Size.caption)
                Text(milestone).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.levelUp)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padHomeCard(seed: 4_630, padding: isShallow ? 10 : 14)
    }
}

private struct PadHomeMonthCell: View {
    let cell: XPForecastMonthModel.Cell
    let marks: PadRivalMarks
    let isChosen: Bool

    private var titles: [String] { cell.actual?.titles ?? cell.sessions.map(\.title) + cell.missed }

    private var isPlanned: Bool { cell.state != .done && !cell.sessions.isEmpty }
    private var fill: Color {
        isChosen ? PadHomeStone.chosenDay : isPlanned ? PadHomeStone.brown : cell.fill
    }
    /// A day that raises Power has the sword for it, so gold is left to today.
    private var edge: Color {
        if isChosen { return PadPanes.outline }
        if cell.state == .done { return Color(hex: 0x2F7A4D) }
        if cell.state == .missed { return XPForecastMissed.edge }
        return isPlanned ? PadHomeStone.brownEdge : cell.edge
    }

    var body: some View {
        // The name of what was done goes first when the days are shallow.
        ViewThatFits(in: .vertical) {
            // Only an iPad held upright has days this tall.
            content(icon: 56, lines: 2).frame(minHeight: 120)
            content(icon: 40, lines: 2)
            content(icon: 32, lines: 2)
            content(icon: 36, lines: 1)
            content(icon: 26, lines: 1)
            content(icon: 30, lines: 0)
            content(icon: 20, lines: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { RivalForecastTint(shown: marks.contains(cell.day.start), radius: 5) }
        .background(fill, in: RoundedRectangle(cornerRadius: 5))
        .overlay {
            RoundedRectangle(cornerRadius: 5).strokeBorder(
                edge,
                style: StrokeStyle(lineWidth: isChosen ? 1.5 : 1, dash: cell.isFree && !isChosen && !cell.isToday ? [3, 2] : []))
        }
        .overlay { if cell.isToday { RoundedRectangle(cornerRadius: 5).strokeBorder(IronroadStyle.figure, lineWidth: 2) } }
        .opacity(cell.inMonth ? 1 : 0.45)
    }

    private func content(icon: CGFloat, lines: Int) -> some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                HStack(alignment: .top, spacing: 3) {
                    Text("\(cell.day.day)").font(IronroadStyle.gameFont(size: 16))
                        .foregroundStyle(cell.inMonth ? IronroadStyle.cream : IronroadStyle.subdued)
                    Spacer(minLength: 0)
                    if cell.raisesPower {
                        Image("EquipmentWeapon").resizable().interpolation(.none).scaledToFit().frame(width: 16, height: 16)
                    }
                    Text(cell.sessions.isEmpty || cell.levels > 0 || cell.state == .done ? cell.tag : "?")
                        .font(IronroadStyle.gameFont(size: PadPanes.Size.caption))
                        .foregroundStyle(cell.state == .missed ? IronroadStyle.lagging : cell.isToday && cell.topSkill == nil ? IronroadStyle.figure
                            : cell.tag.isEmpty ? IronroadStyle.muted : IronroadStyle.progress)
                }
                if let top = cell.topSkill {
                    SkillIcon(skill: top).frame(width: icon, height: icon).padding(.top, 14)
                        .frame(minHeight: icon + 14, maxHeight: icon > 40 ? .infinity : nil)
                } else {
                    Color.clear.frame(height: icon + 14)
                }
            }
            if lines > 0 {
                if icon <= 40 || cell.topSkill == nil { Spacer(minLength: 0) }
                // Two sessions have a line each; one line has to hold them all.
                VStack(spacing: 1) {
                    ForEach(Array((lines > 1 ? titles : [titles.joined(separator: " · ")]).prefix(lines).enumerated()), id: \.offset) { _, title in
                        Text(title).lineLimit(1).truncationMode(.tail)
                    }
                }
                .font(IronroadStyle.font(.body, size: PadPanes.Size.caption)).foregroundStyle(IronroadStyle.cream)
                .frame(maxWidth: .infinity, minHeight: 19)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
    }
}
