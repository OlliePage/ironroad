import IronroadCore
import SwiftUI

/// One routine in full, from the picker's ›: its order, sets, rest,
/// supersets and notes, each exercise's estimate, and what is not estimated.
struct XPForecastRoutineScreen: View {
    @Bindable var store: XPForecastPhoneStore
    /// A routine, or a past workout from the picker's Past sessions, read-only.
    let page: PlanPlace.RoutinePage
    let day: Date
    /// iPad opens it in the list's own pane, where Back and Add stay in view.
    var back: (() -> Void)?
    /// "Add to Wednesday".
    let add: () -> Void
    @State private var detail: XPForecastRoutineDetailPayload?
    @State private var failure: String?

    var body: some View {
        Group {
            if let back {
                pane(back)
            } else {
                XPForecastScreen(title: title, subtitle: detail?.folderTitle, identifier: "phone.forecast.routine") {
                    if let detail {
                        content(detail)
                    } else {
                        wait
                    }
                }
            }
        }
        // Its estimate is for the day it would be added to, which iPad's page can change under it.
        .task(id: day) { await load() }
    }

    private var title: String { detail?.title ?? "Routine" }

    @ViewBuilder
    private var wait: some View {
        if let failure {
            XPForecastStateView(title: "ROUTINE UNAVAILABLE", message: failure, retry: { Task { await load() } })
        } else {
            XPForecastStateView(title: "READING THE ROUTINE...", message: "", showsProgress: true)
        }
    }

    private func load() async {
        let routineID: String?, pastSessionID: String?
        switch page {
        case .routine(let id): (routineID, pastSessionID) = (id, nil)
        case .pastSession(let id): (routineID, pastSessionID) = (nil, id)
        }
        do {
            let answer = try await store.routineDetail(routineID: routineID, pastSessionID: pastSessionID, day: day)
            guard !Task.isCancelled else { return }
            detail = answer
            failure = nil
        } catch {
            guard !Task.isCancelled else { return }
            failure = XPForecastPhoneStore.message(error)
        }
    }

    @ViewBuilder
    private func content(_ detail: XPForecastRoutineDetailPayload) -> some View {
        estimate(detail)
        exercises(detail)
        XPForecastPrimaryButton(title: addTitle(day), action: add)
            .accessibilityIdentifier("phone.forecast.routine.add")
    }

    private func pane(_ back: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PadPlanBack(identifier: "pad.plan.routine.back", action: back)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 18) {
                    XPForecastScreenTitle(title: title, subtitle: detail?.folderTitle).fixedSize()
                    if let detail { estimate(detail).frame(minWidth: 260, alignment: .leading) }
                }
                VStack(alignment: .leading, spacing: 10) {
                    XPForecastScreenTitle(title: title, subtitle: detail?.folderTitle)
                    if let detail { estimate(detail) }
                }
            }
            if let detail {
                ScrollView {
                    VStack(alignment: .leading, spacing: 9) { exercises(detail) }
                        .padding(.bottom, 4)
                }
                .scrollIndicators(.hidden)
            } else {
                wait
                Spacer(minLength: 0)
            }
            PadPlanButton(title: addTitle(day), isPrimary: true,
                          enabled: detail != nil && store.calendar.canPlan(store.calendar.day(containing: day), today: store.today),
                          action: add)
                .frame(height: 50)
                .accessibilityIdentifier("phone.forecast.routine.add")
        }
        .containerIdentifier("phone.forecast.routine")
    }

    private func estimate(_ detail: XPForecastRoutineDetailPayload) -> some View {
        HStack {
            if let session = detail.session {
                XPForecastSessionEstimate(session: session, size: 22)
                if !session.coverage.isComplete, session.coverage.estimatedExerciseCount > 0 {
                    Text("\(session.coverage.notEstimatedExerciseCount) not estimated")
                        .font(IronroadStyle.font(.body, size: 16)).foregroundStyle(IronroadStyle.lagging)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func exercises(_ detail: XPForecastRoutineDetailPayload) -> some View {
        ForEach(Array(detail.exercises.enumerated()), id: \.offset) { index, exercise in
            if let superset = exercise.supersetID,
               index == 0 || detail.exercises[index - 1].supersetID != superset {
                Text("SUPERSET").font(IronroadStyle.font(.label, size: 13)).tracking(1.6).foregroundStyle(Color(hex: 0xC8A060))
            }
            exerciseCard(exercise)
        }
    }

    /// "Add to Wednesday".
    private func addTitle(_ day: Date) -> String {
        let title = store.calendar.dayTitle(store.calendar.day(containing: day))
        let weekday = title.split(separator: " ").first.map(String.init) ?? "day"
        return "Add to " + weekday
    }

    private func exerciseCard(_ exercise: XPForecastRoutineExercisePayload) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    IronroadStyle.numberText(exercise.title, size: 21).foregroundStyle(IronroadStyle.cream)
                        .lineLimit(1)
                    IronroadStyle.numberText(meta(exercise), size: 16).foregroundStyle(IronroadStyle.muted).lineLimit(1)
                }
                Spacer(minLength: 4)
                if let xp = exercise.xp {
                    XPForecastEstimateBadge(xp: xp, size: 15)
                } else if exercise.notEstimatedReason != nil {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("Not").font(IronroadStyle.font(.body, size: 15))
                        Text("estimated").font(IronroadStyle.font(.body, size: 15))
                    }
                    .foregroundStyle(IronroadStyle.lagging)
                }
            }
            if exercise.notEstimatedReason == nil {
                FlowRow(items: exercise.sets.map { XPForecastText.set($0) })
            } else if let reason = exercise.notEstimatedReason {
                Text(reason).font(IronroadStyle.font(.body, size: 16)).foregroundStyle(IronroadStyle.lagging)
            }
            if let notes = exercise.notes, !notes.isEmpty {
                Text(notes).font(IronroadStyle.font(.body, size: 16)).italic().foregroundStyle(IronroadStyle.muted)
            }
        }
        .padding(10)
        .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: 0x4A3D2A), lineWidth: exercise.supersetID == nil ? 1 : 2)
        }
    }

    private func meta(_ exercise: XPForecastRoutineExercisePayload) -> String {
        var parts: [String] = []
        if let range = exercise.sets.first(where: { $0.repRangeEnd != nil }), let start = range.repRangeStart, let end = range.repRangeEnd {
            parts.append("\(XPForecastText.number(start))–\(XPForecastText.number(end)) reps")
        }
        if let rest = exercise.restSeconds, rest > 0 { parts.append(XPForecastText.rest(rest)) }
        return parts.joined(separator: " · ")
    }
}

/// Set chips that wrap onto as many lines as they need.
private struct FlowRow: View {
    let items: [String]

    var body: some View {
        WrappingLayout(spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                Text(item)
                    .font(IronroadStyle.gameFont(size: 14))
                    .foregroundStyle(item.hasPrefix("W ") ? IronroadStyle.figure : IronroadStyle.cream)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(item.hasPrefix("W ") ? Color(hex: 0x6E5426) : IronroadStyle.frame, in: RoundedRectangle(cornerRadius: 4))
            }
        }
    }
}

private struct WrappingLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(width, widest), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// The reveal after the first save: the week's days light up one by one,
/// then Power, then the totals. Shown once per player.
struct XPForecastRevealScreen: View {
    let payload: XPForecastPayload
    let calendar: XPForecastCalendar
    /// How much of it has played: kept by the page, which an iPad can redraw halfway.
    @Binding var step: Int
    let finish: () -> Void
    @Environment(\.shellLayout) private var shell

    private var isPad: Bool { shell.style == .pad }

    private var model: XPForecastWeekModel { XPForecastWeekModel(payload: payload, calendar: calendar) }

    private var training: [XPForecastWeekModel.Tile] { model.tiles.filter { !$0.sessions.isEmpty } }

    var body: some View {
        let tiles = model.tiles
        let lit = Set(training.prefix(step).map(\.day.start))
        let powerShown = step > training.count
        let rise = payload.sessions.first(where: \.raisesPower)
        let powerDay = rise.map { calendar.day(containing: $0.plannedAt).start }
        let card = VStack(spacing: 0) {
            XPForecastBand(isLarge: isPad)
            Rectangle().fill(IronroadStyle.phoneBronze).frame(height: 2)
            VStack(spacing: isPad ? 24 : 14) {
                XPForecastPowerMedallion(
                    from: payload.powerBeforePlan, to: powerShown ? payload.plan.end.power : nil,
                    caption: powerShown ? rise.map {
                        "Power, \(XPForecastText.when($0.plannedAt, today: payload.asOf, calendar: calendar))"
                    } : nil, isLarge: isPad)
                    .scaleEffect(step == training.count + 1 ? 1.08 : 1)
                HStack(spacing: isPad ? 7 : 4) {
                    ForEach(tiles) { tile in
                        let shown = lit.contains(tile.day.start)
                        let powerUp = powerShown && tile.day.start == powerDay
                        VStack(spacing: 2) {
                            Text(String(tile.weekday.prefix(1))).font(IronroadStyle.gameFont(size: isPad ? 18 : 13)).foregroundStyle(Color(hex: 0xC9BFA0))
                            if isPad { Spacer(minLength: 0) }
                            if let skill = tile.topSkill, !tile.sessions.isEmpty {
                                SkillIcon(skill: skill).frame(width: isPad ? 40 : 26, height: isPad ? 40 : 26).opacity(shown ? 1 : 0.55)
                            } else {
                                Color.clear.frame(height: isPad ? 40 : 26)
                            }
                            if isPad { Spacer(minLength: 0) }
                            Text(tile.sessions.isEmpty ? " " : (shown ? levels(tile) : "?"))
                                .font(IronroadStyle.gameFont(size: isPad ? 18 : 14))
                                .foregroundStyle(!shown ? IronroadStyle.figure : levels(tile) == "?" ? IronroadStyle.muted : IronroadStyle.progress)
                        }
                        .padding(.vertical, isPad ? 10 : 0)
                        .frame(maxWidth: .infinity, minHeight: isPad ? 112 : 72)
                        .background(tile.sessions.isEmpty ? Color.clear : IronroadStyle.skillStone, in: RoundedRectangle(cornerRadius: 5))
                        .overlay {
                            if tile.sessions.isEmpty {
                                RoundedRectangle(cornerRadius: 5).strokeBorder(IronroadStyle.frame, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            } else {
                                RoundedRectangle(cornerRadius: 5).strokeBorder(powerUp ? IronroadStyle.figure : IronroadStyle.skillEdge,
                                                                               lineWidth: powerUp ? 2 : 1)
                            }
                        }
                        .scaleEffect(training.prefix(step).last?.day.start == tile.day.start ? 1.08 : 1)
                    }
                }
                // iPad's card stands in the middle, so its last part has its room from the start.
                if step > training.count + 1 || isPad {
                    VStack(spacing: isPad ? 24 : 10) {
                        Rectangle().fill(Color(hex: 0x4A3D2A)).frame(height: 1)
                        HStack(spacing: 0) {
                            figure("LEVELS", "+\(payload.levelsByEnd)", IronroadStyle.progress)
                            divider
                            figure("TOTAL LEVEL", "\(payload.periodStart.totalLevel) › \(payload.plan.end.totalLevel)", IronroadStyle.figure)
                            divider
                            VStack(spacing: isPad ? 8 : 2) {
                                Text("KINETICS").font(IronroadStyle.font(.label, size: isPad ? 15 : 12)).tracking(1.2).foregroundStyle(IronroadStyle.muted)
                                XPForecastKinetics(text: "+\(payload.kineticsByEnd)", size: isPad ? 24 : 20)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .opacity(step > training.count + 1 ? 1 : 0)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
                XPForecastPrimaryButton(title: "Continue", enabled: step > training.count + 1, action: finish)
                    .keyboardShortcut(isPad ? .defaultAction : nil)
                    .accessibilityIdentifier("phone.forecast.reveal.continue")
            }
            .padding(.horizontal, isPad ? 24 : 12)
            .padding(.top, isPad ? 26 : 14)
            .padding(.bottom, isPad ? 24 : 12)
        }
        .modifier(XPForecastGoldCard())
        Group {
            if isPad {
                // The week it speaks of stays in view behind it, dimmed.
                GeometryReader { proxy in
                    ScrollView {
                        card.frame(width: 580).fixedSize(horizontal: false, vertical: true).padding(24)
                            .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicators(.hidden)
                }
                .background(IronroadStyle.background.opacity(0.72).ignoresSafeArea())
                .presentationBackground(.clear)
            } else {
                card
                    .padding(.horizontal, 16)
                    .padding(.top, 24)
                    .frame(maxWidth: 520, maxHeight: .infinity, alignment: .top)
                    .frame(maxWidth: .infinity)
                    .background(IronroadStyle.background.ignoresSafeArea())
            }
        }
        .preferredColorScheme(.dark)
        .task(id: training.count) {
            // From wherever it had got to, when an iPad's window changed its layout
            // under it, or the week was read with another day of training in it.
            while step < training.count + 2 {
                guard (try? await Task.sleep(nanoseconds: 750_000_000)) != nil else { return }
                withAnimation(.spring(duration: 0.35)) { step += 1 }
            }
        }
        .accessibilityIdentifier("phone.forecast.reveal")
    }

    /// iPad's says "?" where its week does, for training whose levels are not known.
    private func levels(_ tile: XPForecastWeekModel.Tile) -> String {
        isPad ? PlanDayText.levels(tile) ?? "+0" : "+\(tile.levels)"
    }

    private var divider: some View {
        Rectangle().fill(Color(hex: 0x4A3D2A)).frame(width: 1, height: isPad ? 58 : 34)
    }

    private func figure(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(spacing: isPad ? 8 : 2) {
            IronroadStyle.numberText(title, size: isPad ? 15 : 12).tracking(1.2).foregroundStyle(IronroadStyle.muted)
            IronroadStyle.numberText(value, size: isPad ? 24 : 20).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}

/// The plan beside no training to the same instant: Power, total level, XP
/// earned, Atrophy and Kinetics, the difference, then skill by skill.
struct XPForecastCompareScreen: View {
    static let title = "Plan vs rest"
    let payload: XPForecastPayload
    let calendar: XPForecastCalendar
    /// The room the comparison has on iPad, where its title and Back are the
    /// pane's. Nil for a page of its own.
    var pane: CGSize?

    var body: some View {
        if let pane {
            comparison(in: pane)
        } else {
            page
        }
    }

    private var page: some View {
        XPForecastScreen(title: Self.title, subtitle: "By \(endLabel)", identifier: "phone.forecast.compare") {
            HStack(spacing: 8) {
                card("WITH PLAN", scenario: payload.plan, highlighted: true)
                card("NO TRAINING", scenario: payload.rest, highlighted: false)
            }
            difference
            XPForecastHeading(title: "SKILL BY SKILL", detail: "PLAN · REST")
            list(Skill.allCases)
        }
    }

    /// The whole comparison at once: the two scenarios, what the plan makes of
    /// them, and every skill, in as many columns as there is room for.
    private func comparison(in pane: CGSize) -> some View {
        let columns = pane.width >= 560 ? 2 : 1
        let rows = CGFloat((Skill.allCases.count + columns - 1) / columns)
        // The rows share the height that the cards above them leave.
        let rowHeight = min(86, max(44, ((pane.height - 300) / rows).rounded(.down)))
        return VStack(alignment: .leading, spacing: PadPanes.gap) {
            HStack(spacing: PadPanes.gap) {
                card("WITH PLAN", scenario: payload.plan, highlighted: true)
                card("NO TRAINING", scenario: payload.rest, highlighted: false)
            }
            .fixedSize(horizontal: false, vertical: true)
            difference
            HStack(alignment: .top, spacing: PadPanes.gap) {
                let half = (Skill.allCases.count + columns - 1) / columns
                ForEach(0..<columns, id: \.self) { column in
                    VStack(alignment: .leading, spacing: 8) {
                        XPForecastHeading(title: column == 0 ? "SKILL BY SKILL" : " ", detail: "PLAN · REST")
                        list(Array(Skill.allCases.dropFirst(column * half).prefix(half)), rowHeight: rowHeight)
                    }
                }
            }
        }
        .containerIdentifier("phone.forecast.compare")
    }

    private var difference: some View {
        HStack(spacing: 14) {
            Text("DIFFERENCE").font(IronroadStyle.font(.label, size: 15)).tracking(1.6).foregroundStyle(IronroadStyle.cream)
            Text(XPForecastText.levels(max(0, payload.plan.end.totalLevel - payload.rest.end.totalLevel)))
                .font(IronroadStyle.gameFont(size: 19)).foregroundStyle(IronroadStyle.progress)
            Text("Power +\(max(0, payload.plan.end.power - payload.rest.end.power))")
                .font(IronroadStyle.gameFont(size: 19)).foregroundStyle(IronroadStyle.figure)
            XPForecastKinetics(text: "+\(payload.plan.kineticsForged - payload.rest.kineticsForged)", size: 19)
        }
        .frame(maxWidth: .infinity, minHeight: 48)
        .background(IronroadStyle.phoneFrame, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(IronroadStyle.phoneBronze, lineWidth: 2) }
    }

    private func list(_ skills: [Skill], rowHeight: CGFloat = 44) -> some View {
        VStack(spacing: 0) {
            ForEach(skills, id: \.self) { skill in
                row(skill).frame(minHeight: rowHeight)
                if skill != skills.last { Divider().overlay(IronroadStyle.frame) }
            }
        }
        .background(pane == nil ? IronroadStyle.darkLabel : PadHomeStone.brown, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: 0x4A3D2A), lineWidth: 2) }
    }

    var endLabel: String {
        let day = calendar.day(containing: payload.to.addingTimeInterval(-1))
        return calendar.dayTitle(day) + " " + ["January", "February", "March", "April", "May", "June", "July", "August",
                                               "September", "October", "November", "December"][day.month - 1]
    }

    private func card(_ title: String, scenario: XPForecastScenarioPayload, highlighted: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            IronroadStyle.numberText(title, size: 18).foregroundStyle(highlighted ? IronroadStyle.figure : IronroadStyle.muted)
            // Beside each other where the card is wide enough for both.
            let row = (pane?.width ?? 0) >= 560
                ? AnyLayout(HStackLayout(spacing: 20)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            row {
                power(of: scenario, highlighted: highlighted)
                facts(of: scenario, highlighted: highlighted)
            }
        }
        .padding(pane == nil ? 12 : 16)
        .frame(maxWidth: .infinity, maxHeight: pane == nil ? nil : .infinity, alignment: .topLeading)
        .background(ground(highlighted: highlighted), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8).strokeBorder(
                highlighted ? (pane == nil ? IronroadStyle.figure : PadPanes.outline) : IronroadStyle.frame, lineWidth: 2)
        }
    }

    /// On iPad the rest is the darker of the two, as an unlit card is.
    private func ground(highlighted: Bool) -> Color {
        if pane == nil { return highlighted ? IronroadStyle.darkLabel : IronroadStyle.well }
        return highlighted ? PadHomeStone.brown : IronroadStyle.inset.opacity(0.8)
    }

    private func power(of scenario: XPForecastScenarioPayload, highlighted: Bool) -> some View {
        HStack(spacing: 8) {
            Image("EquipmentWeapon").resizable().interpolation(.none).scaledToFit()
                .frame(width: pane == nil ? 24 : 44, height: pane == nil ? 30 : 44)
                .opacity(highlighted ? 1 : 0.5)
            Text("\(scenario.end.power)").font(IronroadStyle.gameFont(size: pane == nil ? 38 : 44))
                .foregroundStyle(highlighted && scenario.end.power > payload.now.power ? IronroadStyle.progress : Color(hex: 0xC9BFA0))
        }
        .fixedSize()
    }

    private func facts(of scenario: XPForecastScenarioPayload, highlighted: Bool) -> some View {
        VStack(spacing: pane == nil ? 4 : 8) {
            line("Total level", "\(scenario.end.totalLevel)")
            line("XP earned", highlighted ? payload.planXP.map(XPForecastText.estimate) ?? "?" : "0",
                 color: highlighted ? IronroadStyle.levelUp : IronroadStyle.cream)
            line("Atrophy", scenario.atrophy > 0 ? "−" + XPForecastText.whole(scenario.atrophy) : "0", color: IronroadStyle.decayText)
            HStack {
                Text("Kinetics").font(IronroadStyle.font(.body, size: 17)).foregroundStyle(IronroadStyle.muted)
                Spacer(minLength: 2)
                XPForecastKinetics(text: !highlighted ? "0" : payload.planXP == nil ? "?" : "+\(scenario.kineticsForged)", size: 16)
            }
        }
    }

    private func line(_ title: String, _ value: String, color: Color = IronroadStyle.cream) -> some View {
        HStack {
            IronroadStyle.numberText(title, size: 17).foregroundStyle(IronroadStyle.muted)
            Spacer(minLength: 2)
            IronroadStyle.numberText(value, size: 16).foregroundStyle(color)
        }
    }

    private func row(_ skill: Skill) -> some View {
        let plan = payload.plan.end.level(skill)
        let rest = payload.rest.end.level(skill)
        let planLoss = payload.plan.atrophyBySkill.first { $0.skill == skill.rawValue }?.xp ?? 0
        let restLoss = payload.rest.atrophyBySkill.first { $0.skill == skill.rawValue }?.xp ?? 0
        let loss: String? = planLoss > 0 && restLoss > 0
            ? "Both: −\(XPForecastText.whole(planLoss)) XP"
            : (restLoss > 0 ? "Rest: −\(XPForecastText.whole(restLoss)) XP" : nil)
        return HStack(spacing: 8) {
            SkillIcon(skill: skill).frame(width: pane == nil ? 30 : 40, height: pane == nil ? 30 : 40)
            VStack(alignment: .leading, spacing: 0) {
                Text(skill.displayName).font(IronroadStyle.font(.body, size: 20)).foregroundStyle(IronroadStyle.cream)
                if let loss { IronroadStyle.numberText(loss, size: 15).foregroundStyle(IronroadStyle.decayText) }
            }
            Spacer(minLength: 4)
            Text("\(plan)").font(IronroadStyle.gameFont(size: 20))
                .foregroundStyle(plan > rest ? IronroadStyle.progress : IronroadStyle.cream)
                .frame(width: 44, alignment: .trailing)
            Text("\(rest)").font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.muted)
                .frame(width: 44, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
    }
}
