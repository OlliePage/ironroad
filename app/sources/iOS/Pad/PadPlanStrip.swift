import IronroadCore
import SwiftUI

/// The week across the top of iPad's Plan your week. A day is chosen with a
/// tap, and takes a routine or a planned session that is let go of over it.
struct PadPlanStrip: View {
    let store: XPForecastPhoneStore
    let plan: PlanPlace
    let layout: PlanPageLayout
    let marks: PadRivalMarks

    var body: some View {
        let selected = store.selectedTile?.day.start
        HStack(spacing: layout.strip.width < 700 ? 6 : 7) {
            ForEach(store.weekModel.tiles) { tile in
                day(tile, isChosen: selected == tile.day.start)
            }
        }
    }

    private func day(_ tile: XPForecastWeekModel.Tile, isChosen: Bool) -> some View {
        Button {
            plan.dayPage = nil
            store.selectedDay = tile.day.start
        } label: {
            PadPlanTile(tile: tile, marks: marks, isChosen: isChosen, isTarget: plan.isTarget(tile),
                        guest: PadPlanCargo(on: tile, plan: plan, store: store), layout: layout)
        }
        .buttonStyle(.plain)
        .padHover(cornerRadius: 6)
        .accessibilityIdentifier("phone.forecast.plan.day.\(tile.day.day)")
        .planDay(tile, plan: plan, store: store)
    }
}

/// One day: its name, picture, what is on it, and the levels it brings.
private struct PadPlanTile: View {
    let tile: XPForecastWeekModel.Tile
    let marks: PadRivalMarks
    let isChosen: Bool
    let isTarget: Bool
    let guest: PadPlanCargo?
    let layout: PlanPageLayout
    private var iconSize: CGFloat { layout.iconSize }

    var body: some View {
        let isShort = layout.strip.height < 140, isFull = layout.strip.height >= 172
        VStack(spacing: 0) {
            Text("\(tile.weekday) \(tile.day.day)")
                .font(IronroadStyle.font(.label, size: PadPanes.Size.caption))
                .foregroundStyle(tile.isToday ? IronroadStyle.figure : IronroadStyle.cream)
                .lineLimit(1)
            icon.frame(height: iconSize).padding(.top, isShort ? 3 : isFull ? 8 : 6)
            titles.padding(.top, isShort ? 3 : isFull ? 7 : 5)
            Spacer(minLength: 0)
            if let levels = PlanDayText.levels(tile) {
                Text(levels)
                    .font(IronroadStyle.gameFont(size: isShort ? 16 : PadPanes.Size.body))
                    .foregroundStyle(levels == "?" ? IronroadStyle.muted : IronroadStyle.progress)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, isShort ? 6 : 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { RivalForecastTint(shown: marks.contains(tile.day.start), radius: 6) }
        .background(fill, in: RoundedRectangle(cornerRadius: 6))
        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(edge.colour, lineWidth: edge.width) }
        .overlay(alignment: .topTrailing) {
            if tile.raisesPower {
                Image("EquipmentWeapon").resizable().interpolation(.none).scaledToFit().frame(width: 20, height: 20).padding(4)
            }
        }
        .overlay(alignment: .topLeading) {
            if tile.state == .done, !tile.missed.isEmpty { XPForecastCross(size: 10).padding(6) }
        }
        .overlay(alignment: .bottom) { if isChosen, !layout.coversDay { neck } }
        .contentShape(Rectangle())
        .opacity(tile.state == .past && !isChosen ? 0.55 : 1)
    }

    @ViewBuilder
    private var icon: some View {
        if let guest, tile.icon == .add {
            if let skill = guest.topSkill { SkillIcon(skill: skill).frame(width: iconSize, height: iconSize).opacity(0.55) }
        } else {
            switch tile.icon {
            case .skill(let skill): SkillIcon(skill: skill).frame(width: iconSize, height: iconSize)
            case .done: XPForecastTick(size: 30).foregroundStyle(IronroadStyle.progress)
            case .missed: XPForecastCross(size: 30)
            case .add: Text("+").font(IronroadStyle.gameFont(size: 34)).foregroundStyle(IronroadStyle.figure)
            case .blank: Color.clear
            }
        }
    }

    private var titles: some View {
        let names = PlanDayText.titles(tile)
        let size: CGFloat = layout.strip.width < 700 ? PadPanes.Size.caption : PadPanes.Size.small
        // One name has two lines to itself; two have one each.
        return VStack(spacing: 1) {
            ForEach(Array(names.prefix(guest == nil ? 2 : 1).enumerated()), id: \.offset) { _, name in
                Text(name).lineLimit(names.count == 1 && guest == nil ? 2 : 1)
            }
            if let guest { Text(guest.title).lineLimit(names.isEmpty ? 2 : 1).opacity(0.55) }
        }
        .font(IronroadStyle.font(.body, size: size))
        .minimumScaleFactor(0.85)
        .foregroundStyle(IronroadStyle.cream)
        .multilineTextAlignment(.center)
    }

    private var isTraining: Bool { !tile.sessions.isEmpty || tile.actual != nil }

    private var fill: Color {
        if isChosen { return Color(hex: 0x5A4A2A) }
        if tile.state == .done { return Color(hex: 0x1E3A27) }
        if tile.state == .missed { return XPForecastMissed.fill }
        if tile.isToday { return Color(hex: 0x3A2F1A) }
        return IronroadStyle.phoneRail.opacity(0.85)
    }

    private var edge: (colour: Color, width: CGFloat) {
        if isTarget { return (IronroadStyle.cream, 2) }
        if tile.isToday { return (IronroadStyle.figure, 2) }
        if isChosen { return (PadPanes.outline, PadPanes.outlineWidth) }
        if tile.state == .done { return (Color(hex: 0x2F7A4D), 1) }
        if tile.state == .missed { return (XPForecastMissed.edge, 1) }
        return (IronroadStyle.phoneBronze.opacity(0.75), 1)
    }

    /// Joins the chosen day to its pane, in the day's own colour.
    private var neck: some View {
        let length = PlanPageLayout.gap + 2 * PadPanes.outlineWidth
        return Rectangle().fill(fill)
            .overlay(alignment: .leading) { side }
            .overlay(alignment: .trailing) { side }
            .frame(width: PadPanes.neckHeight, height: length)
            .offset(y: PlanPageLayout.gap + PadPanes.outlineWidth)
            .allowsHitTesting(false)
    }

    private var side: some View {
        Rectangle().fill(edge.colour).frame(width: PadPanes.outlineWidth)
    }
}

/// What is being dragged, as a day or a finger shows it.
struct PadPlanCargo: Equatable {
    let title: String
    let topSkill: Skill?

    /// What a day is about to be given: over it now, or let go and being saved.
    @MainActor
    init?(on tile: XPForecastWeekModel.Tile, plan: PlanPlace, store: XPForecastPhoneStore) {
        if plan.isTarget(tile), let dragging = plan.dragging {
            self.init(dragging, in: store)
        } else if let drag = plan.landings.reversed().lazy.compactMap({ $0.waiting(for: tile) }).first {
            // Once the week has it, the day shows the real thing.
            self.init(drag, in: store)
        } else {
            return nil
        }
    }

    @MainActor
    init(_ drag: PlanDrag, in store: XPForecastPhoneStore) {
        switch drag {
        case .moving(let planID, _):
            let session = store.session(planID: planID)
            title = session?.title ?? ""
            topSkill = Skill(forecastRaw: session?.topSkill)
        case .adding(let routineIDs, let pastSessionIDs):
            let routines = (store.library?.folders ?? []).flatMap(\.routines).filter { routineIDs.contains($0.id) }
            let past = (store.pastSessions?.sessions ?? []).filter { pastSessionIDs.contains($0.id) }
            let names = routines.map(\.title) + past.map(\.title)
            let count = routineIDs.count + pastSessionIDs.count
            title = count == 1 ? names.first ?? ""
                : pastSessionIDs.isEmpty ? XPForecastFolderFolding.summary(routineCount: count, tickedCount: 0)
                : XPForecastFolderFolding.summary(sessionCount: count, tickedCount: 0)
            topSkill = Skill(forecastRaw: routines.first?.estimate?.topSkill ?? past.first?.estimate?.topSkill)
        }
    }
}

/// The card under the finger.
struct PadPlanFlight: View {
    let cargo: PadPlanCargo

    var body: some View {
        HStack(spacing: 10) {
            if let skill = cargo.topSkill {
                SkillIcon(skill: skill).frame(width: 34, height: 34)
                    .frame(width: 42, height: 42)
                    .background(IronroadStyle.phoneRail, in: RoundedRectangle(cornerRadius: 5))
                    .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(IronroadStyle.phoneBronze.opacity(0.6), lineWidth: 1) }
            }
            Text(cargo.title).font(IronroadStyle.font(.body, size: 20)).foregroundStyle(IronroadStyle.cream).lineLimit(1)
        }
        .padding(.leading, cargo.topSkill == nil ? 14 : 8)
        .padding(.trailing, 14)
        .frame(height: 56)
        .background(Color(hex: 0x3A2F1A), in: RoundedRectangle(cornerRadius: 7))
        .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(PadPanes.outline, lineWidth: PadPanes.outlineWidth) }
        .contentShape(.dragPreview, RoundedRectangle(cornerRadius: 7))
    }
}

extension View {
    /// Can be picked up and let go of over a day.
    @MainActor
    func planDrag(_ drag: PlanDrag, plan: PlanPlace, store: XPForecastPhoneStore) -> some View {
        draggable(drag) {
            // Its picture is made as it is picked up, and not before.
            PadPlanFlight(cargo: PadPlanCargo(drag, in: store)).onAppear { plan.lift(drag) }
        }
    }

    /// A day of the week: it takes what is let go of over it, and alone with
    /// one session it is as good a handle for that as the session's card.
    @MainActor @ViewBuilder
    func planDay(_ tile: XPForecastWeekModel.Tile, plan: PlanPlace, store: XPForecastPhoneStore) -> some View {
        if let session = tile.sessions.first, tile.sessions.count == 1 {
            planDrag(.moving(planID: session.planID, from: tile.day.start), plan: plan, store: store)
                .planDrop(on: tile, plan: plan, store: store)
        } else {
            planDrop(on: tile, plan: plan, store: store)
        }
    }

    /// Takes what is let go of over it. A day that is over is no target at
    /// all, so what is dragged there goes back to where it came from.
    @MainActor @ViewBuilder
    func planDrop(on tile: XPForecastWeekModel.Tile, plan: PlanPlace, store: XPForecastPhoneStore) -> some View {
        if tile.canPlan {
            dropDestination(for: PlanDrag.self) { drags, _ in
                drags.first.map { plan.land($0, on: tile, in: store) } ?? false
            } isTargeted: { plan.aim(at: tile.day.start, $0) }
        } else {
            self
        }
    }
}
