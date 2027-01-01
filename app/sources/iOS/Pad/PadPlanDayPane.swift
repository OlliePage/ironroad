import IronroadCore
import SwiftUI

/// The chosen day on iPad, joined to its tile above. A session's XP, and the
/// plan beside a week of rest, open inside it with a way back.
struct PadPlanDayPane: View {
    @Bindable var store: XPForecastPhoneStore
    @Bindable var plan: PlanPlace
    let layout: PlanPageLayout
    let addToDay: () -> Void

    var body: some View {
        let tile = store.selectedTile
        PadDetailStack(path: path) {
            day(tile).phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
        } destination: { page in
            // The panel's Back has a margin of its own, which the pane has already given it.
            XPForecastPlanDayPage(store: store, plan: plan, page: page).padding(.horizontal, -12)
        }
        .padding(14)
        .background(Color(hex: 0x5A4A2A).opacity(0.22), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isTarget ? IronroadStyle.cream : PadPanes.outline, lineWidth: isTarget ? 2 : PadPanes.outlineWidth)
                .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .modifier(DropOnDay(tile: store.week == nil ? nil : tile, plan: plan, store: store))
        .containerIdentifier("pad.plan.day")
    }

    private var isTarget: Bool { store.selectedTile.map(plan.isTarget) ?? false }

    private var path: Binding<[PlanPlace.DayPage]> {
        Binding(get: { plan.dayPage?.path ?? [] }, set: { plan.dayPage = $0.last })
    }

    @ViewBuilder
    private func day(_ tile: XPForecastWeekModel.Tile?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if store.week != nil, let tile {
                HStack(alignment: .firstTextBaseline) {
                    Text(store.calendar.dayTitle(tile.day).uppercased())
                        .font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.figure).lineLimit(1)
                        .rivalStatus(store.rivalDay(tile.day.start))
                    Spacer(minLength: 4)
                    // One session's card says the same a line below.
                    if tile.actual != nil || tile.sessions.count != 1 { XPForecastDayFigure(tile: tile) }
                }
                content(tile)
            } else if let message = store.weekLoad.failureMessage {
                XPForecastStateView(title: "FORECAST UNAVAILABLE", message: message, retry: { Task { await store.refreshWeek() } })
            } else {
                XPForecastStateView(title: "WORKING IT OUT...", message: "Reading your week.", showsProgress: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func content(_ tile: XPForecastWeekModel.Tile) -> some View {
        let width = layout.day.width - 28
        if tile.state == .done, let actual = tile.actual {
            if !tile.missed.isEmpty { XPForecastMissedCard(titles: tile.missed) }
            PadPlanDoneCard(actual: actual, isWide: width >= 480)
        } else if tile.state == .missed {
            XPForecastMissedCard(titles: tile.missed)
        } else if tile.sessions.isEmpty {
            XPForecastEmptyDay(canPlan: tile.canPlan, fills: true, add: addToDay)
        } else {
            if let actual = tile.actual {
                XPForecastEarnedRow(actual: actual)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 7, seed: 9_320)
            }
            sessions(tile, columns: width >= 640 || (width >= 540 && tile.sessions.count == 2) ? 2 : 1, isWide: width >= 480)
        }
    }

    @ViewBuilder
    private func sessions(_ tile: XPForecastWeekModel.Tile, columns: Int, isWide: Bool) -> some View {
        if tile.sessions.count <= columns {
            HStack(spacing: 10) {
                ForEach(tile.sessions, id: \.planID) { session in
                    let isAlone = tile.sessions.count == 1
                    PadPlanSessionCard(store: store, plan: plan, session: session, tile: tile, isWide: isWide && isAlone, fills: true,
                                       isTight: layout.day.height < 350, showsBar: layout.day.height >= (isAlone ? 310 : 350))
                }
            }
        } else {
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(Array(stride(from: 0, to: tile.sessions.count, by: columns)), id: \.self) { first in
                        HStack(alignment: .top, spacing: 10) {
                            ForEach(tile.sessions[first..<min(first + columns, tile.sessions.count)], id: \.planID) { session in
                                PadPlanSessionCard(store: store, plan: plan, session: session, tile: tile,
                                                   isWide: isWide && columns == 1, fills: false)
                            }
                            if columns > 1, first + 1 == tile.sessions.count { Color.clear.frame(maxWidth: .infinity, maxHeight: 0) }
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }
}

private struct DropOnDay: ViewModifier {
    let tile: XPForecastWeekModel.Tile?
    let plan: PlanPlace
    let store: XPForecastPhoneStore

    func body(content: Content) -> some View {
        content.dropDestination(for: PlanDrag.self) { drags, _ in
            guard let tile, let drag = drags.first else { return false }
            return plan.land(drag, on: tile, in: store)
        } isTargeted: { isOver in
            if let tile, tile.canPlan || !isOver { plan.aim(at: tile.day.start, isOver) }
        }
    }
}

/// One planned session: what it trains, the levels it brings and, where there
/// is room, its exercises. Whatever the room, "XP breakdown" and "Remove" are in view.
private struct PadPlanSessionCard: View {
    let store: XPForecastPhoneStore
    let plan: PlanPlace
    let session: XPForecastSessionPayload
    let tile: XPForecastWeekModel.Tile
    /// Levels and exercises stand two by two.
    let isWide: Bool
    /// The card takes the pane's height, and what does not fit in it scrolls.
    let fills: Bool
    var isTight = false
    /// The lowest panes give its line to the levels.
    var showsBar = true

    var body: some View {
        VStack(alignment: .leading, spacing: isTight ? 8 : isWide ? 12 : 10) {
            header
            if showsBar { VStack(spacing: 6) { XPForecastTopSkillBar(session: session) } }
            if fills {
                ViewThatFits(in: .vertical) {
                    details
                    if !session.levelUps.isEmpty {
                        levels(withCaptions: true)
                        levels(withCaptions: false)
                        PadPlanColumns(items: session.levelUps.map { PadPlanLevel($0, isCompact: true) }, columns: isWide ? 3 : 2,
                                       spacing: isWide ? 24 : 10) { $0 }
                    }
                    ScrollView { details }.scrollIndicators(.hidden)
                }
                .frame(maxHeight: .infinity, alignment: .top)
            } else {
                details
            }
            XPForecastPlanSourceLine(store: store, planID: session.planID, canPlan: tile.canPlan)
            foot
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity, maxHeight: fills ? .infinity : nil, alignment: .topLeading)
        .stoneSurface(IronroadStyle.phoneRail, border: session.raisesPower ? IronroadStyle.figure : IronroadStyle.phoneBevelDark,
                      cornerRadius: 7, seed: 9_330)
        .contentShape(Rectangle())
        .planDrag(.moving(planID: session.planID, from: tile.day.start), plan: plan, store: store)
        .containerIdentifier("pad.plan.session.\(session.planID)")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                if let skill = Skill(forecastRaw: session.topSkill) {
                    SkillIcon(skill: skill).frame(width: 44, height: 44)
                        .frame(width: 52, height: 52)
                        .background(IronroadStyle.phoneRail, in: RoundedRectangle(cornerRadius: 5))
                        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(IronroadStyle.phoneBronze.opacity(0.6), lineWidth: 1) }
                }
                VStack(alignment: .leading, spacing: 3) {
                    ForecastRoutineTitle(session: session, plan: store.plan(id: session.planID), day: tile.day.start)
                    Text(XPForecastPlanText.meta(session.coverage))
                        .font(IronroadStyle.font(.body, size: PadPanes.Size.small))
                        .foregroundStyle(session.coverage.isComplete ? IronroadStyle.muted : IronroadStyle.lagging)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if isWide { worth }
            }
            if tile.sessions.count > 1, let suggestion = store.rivalDay(tile.day.start)?.suggestion(for: session) {
                RivalForecastLabel(suggestion)
            }
            if !isWide { worth }
        }
    }

    private var worth: some View {
        HStack(spacing: 16) {
            XPForecastSessionEstimate(session: session, size: 20)
            if session.kineticsForged > 0 { XPForecastKinetics(text: "+\(session.kineticsForged)", size: 20) }
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !session.levelUps.isEmpty { levels(withCaptions: false) }
            PadPlanColumns(items: PlanSessionLine.lines(for: session), columns: isWide ? 2 : 1, spacing: 32) { line in
                PadPlanLine(line: line)
            }
        }
    }

    private func levels(withCaptions: Bool) -> some View {
        PadPlanColumns(items: session.levelUps.map { PadPlanLevel($0, next: withCaptions ? session.nextLevels : []) },
                       columns: isWide ? 2 : 1, spacing: 32) { $0 }
    }

    private var foot: some View {
        HStack(spacing: 18) {
            XPForecastChangeExercise(store: store, plan: plan, planID: session.planID, tile: tile, size: PadPanes.Size.body)
            Button { plan.dayPage = .session(planID: session.planID) } label: {
                HStack(spacing: 10) {
                    Text("XP breakdown").font(IronroadStyle.gameFont(size: PadPanes.Size.body))
                    PhoneLinkChevron()
                }
                .foregroundStyle(IronroadStyle.figure)
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padHover()
            .accessibilityIdentifier("phone.forecast.plan.breakdown")
            Spacer(minLength: 0)
            if tile.canPlan {
                Button(role: .destructive) { Task { await store.remove(planID: session.planID) } } label: {
                    Text("Remove").font(IronroadStyle.gameFont(size: PadPanes.Size.body)).foregroundStyle(IronroadStyle.decayText)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padHover()
                .accessibilityIdentifier("phone.forecast.plan.remove")
            }
        }
        .padding(.top, 6)
        .overlay(alignment: .top) { PadPlanRule() }
    }
}

/// A day that is over: what was done, and what each skill had from it.
private struct PadPlanDoneCard: View {
    let actual: XPForecastActualDayPayload
    let isWide: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                if let skill = Skill(forecastRaw: actual.topSkill) {
                    SkillIcon(skill: skill).frame(width: 44, height: 44)
                        .frame(width: 52, height: 52)
                        .background(IronroadStyle.phoneRail, in: RoundedRectangle(cornerRadius: 5))
                        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(IronroadStyle.phoneBronze.opacity(0.6), lineWidth: 1) }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(actual.titles.joined(separator: " · ")).font(IronroadStyle.font(.body, size: 23))
                        .foregroundStyle(IronroadStyle.cream).lineLimit(2)
                    Text(XPForecastPlanText.done).font(IronroadStyle.font(.body, size: PadPanes.Size.small))
                        .foregroundStyle(IronroadStyle.muted)
                }
                Spacer(minLength: 4)
                if actual.kineticsForged > 0 { XPForecastKinetics(text: "+\(actual.kineticsForged)", size: 20) }
            }
            ScrollView {
                let earned = actual.skills.compactMap { Earned($0, levelUps: actual.levelUps) }.sorted { $0.xp > $1.xp }
                PadPlanColumns(items: earned, columns: isWide && earned.count > 4 ? 2 : 1, spacing: 32) { $0 }
            }
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 7, seed: 9_340)
    }

    private struct Earned: View, Identifiable {
        let skill: Skill
        let xp: Double
        let levelUp: XPForecastLevelUpPayload?
        nonisolated var id: Skill { skill }

        init?(_ row: XPForecastSkillAmountPayload, levelUps: [XPForecastLevelUpPayload]) {
            guard let skill = Skill(rawValue: row.skill), row.xp > 0 else { return nil }
            (self.skill, xp) = (skill, row.xp)
            levelUp = levelUps.first { $0.skill == row.skill }
        }

        var body: some View {
            HStack(spacing: 12) {
                SkillIcon(skill: skill).frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(skill.displayName).font(IronroadStyle.font(.body, size: PadPanes.Size.button)).foregroundStyle(IronroadStyle.cream)
                    IronroadStyle.numberText(XPForecastText.earned(xp) + " XP", size: PadPanes.Size.small).foregroundStyle(IronroadStyle.muted)
                }
                Spacer(minLength: 4)
                if let levelUp { PadPlanGain(gain: levelUp, size: 24) }
            }
            .lineLimit(1)
            .frame(height: 64)
            .overlay(alignment: .top) { PadPlanRule() }
        }
    }
}

/// "Quads 62 › 63", and "64 in 1 workout" where there is room for what comes next.
private struct PadPlanLevel: View, Identifiable {
    private let gain: XPForecastLevelUpPayload
    private let next: String?
    /// The levels under the name, where the column is narrow or the card short.
    private let isCompact: Bool
    nonisolated var id: String { gain.skill }

    init(_ gain: XPForecastLevelUpPayload, next: [XPForecastNextLevelPayload] = [], isCompact: Bool = false) {
        self.gain = gain
        self.next = next.first { $0.skill == gain.skill }.flatMap(XPForecastText.nextLevel)
        self.isCompact = isCompact
    }

    @ViewBuilder
    var body: some View {
        if isCompact {
            HStack(spacing: 8) {
                if let skill = Skill(rawValue: gain.skill) {
                    SkillIcon(skill: skill).frame(width: 32, height: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(skill.displayName).font(IronroadStyle.font(.body, size: PadPanes.Size.caption)).foregroundStyle(IronroadStyle.cream)
                        PadPlanGain(gain: gain, size: PadPanes.Size.small)
                    }
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 38, maxHeight: 38, alignment: .leading)
        } else {
            row
        }
    }

    private var row: some View {
        let icon: CGFloat = next == nil ? 30 : 36
        return HStack(spacing: 8) {
            if let skill = Skill(rawValue: gain.skill) {
                SkillIcon(skill: skill).frame(width: icon, height: icon)
                VStack(alignment: .leading, spacing: 1) {
                    Text(skill.displayName).font(IronroadStyle.font(.body, size: PadPanes.Size.body)).foregroundStyle(IronroadStyle.cream)
                    if let next {
                        Text(next).font(IronroadStyle.font(.body, size: PadPanes.Size.caption)).foregroundStyle(IronroadStyle.muted)
                    }
                }
            }
            Spacer(minLength: 4)
            PadPlanGain(gain: gain, size: PadPanes.Size.body)
        }
        .lineLimit(1)
        .frame(height: next == nil ? 37 : 45)
    }
}

/// "62 › 63".
private struct PadPlanGain: View {
    let gain: XPForecastLevelUpPayload
    let size: CGFloat

    var body: some View {
        HStack(spacing: 6) {
            Text("\(gain.from) ›").foregroundStyle(IronroadStyle.muted)
            Text("\(gain.to)").foregroundStyle(IronroadStyle.progress)
        }
        .font(IronroadStyle.gameFont(size: size))
    }
}

/// One exercise of a planned session.
private struct PadPlanLine: View {
    let line: PlanSessionLine

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(line.title).font(IronroadStyle.font(.body, size: PadPanes.Size.body)).foregroundStyle(IronroadStyle.cream)
                if !line.detail.isEmpty {
                    IronroadStyle.numberText(line.detail, size: PadPanes.Size.caption).foregroundStyle(IronroadStyle.muted)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            if let xp = line.xp {
                XPForecastEstimate(xp: xp, size: PadPanes.Size.body)
            } else {
                Text("?").font(IronroadStyle.gameFont(size: PadPanes.Size.body)).foregroundStyle(IronroadStyle.muted)
            }
        }
        .frame(height: 62)
        .overlay(alignment: .top) { PadPlanRule() }
    }
}

struct PadPlanRule: View {
    var body: some View {
        Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.35)).frame(height: 1)
    }
}

/// Rows side by side, read across and then down.
private struct PadPlanColumns<Item: Identifiable, Row: View>: View {
    let items: [Item]
    let columns: Int
    let spacing: CGFloat
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(stride(from: 0, to: items.count, by: columns)), id: \.self) { first in
                HStack(spacing: spacing) {
                    ForEach(items[first..<min(first + columns, items.count)]) { row($0).frame(maxWidth: .infinity) }
                    if first + columns > items.count {
                        ForEach(0..<(first + columns - items.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                    }
                }
            }
        }
    }
}
