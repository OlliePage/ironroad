import IronroadCore
import SwiftUI

/// "Plan your week": the week strip, the chosen day, and Add to day or Add
/// another. Any day from today on can be planned; past days cannot.
struct XPForecastPlanScreen: View {
    @Bindable var store: XPForecastPhoneStore
    let initialDay: Date
    /// Until then the list of routines waits.
    @State private var hasOpened = false
    @Environment(ShellPlace.self) private var place
    @Environment(LiveWorkoutStore.self) private var live: LiveWorkoutStore?

    /// Of a planned session's own buttons.
    private static let buttonHeight: CGFloat = 36

    private var plan: PlanPlace { place.plan }

    var body: some View {
        Group {
            if hasOpened, let day = plan.pickerDay {
                chooser(for: day).preference(key: PhonePanelOwnBackPreferenceKey.self, value: true)
            } else { week }
        }
        .task {
            // Back from a page it opened, the strip stays where it was left.
            guard !hasOpened else { return }
            let isNew = plan.arriveOnPhone(on: store.selectedTile.flatMap { $0.canPlan ? $0.day.start : nil },
                                           hasPicked: store.hasPicked)
            hasOpened = true
            if isNew { await store.showPlan(on: initialDay) }
        }
    }

    /// The list, in the week's place until something is added or the player goes back.
    @ViewBuilder
    private func chooser(for day: Date) -> some View {
        if let page = plan.routinePage {
            XPForecastRoutineScreen(store: store, page: page, day: day, back: { plan.routinePage = nil }) {
                Task { await plan.add(page.pick, to: day, in: store) }
            }
        } else {
            PlanChooser(store: store, plan: plan, day: day,
                        make: live.flatMap { live in live.canMakeRoutines ? { place.train.makeRoutine(live, for: day) } : nil },
                        open: { plan.open($0, for: day, live: live, train: place.train) },
                        close: { plan.closePicker(notAdded: $0, in: store) })
                // Its button stands where TRAIN's START does.
                .padding(.bottom, live.map { place.train.footInset($0) } ?? PhoneShellOverlayLayout.resourceOverlap + 6)
                .navigationBarBackButtonHidden(true)
                .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var week: some View {
        // With one workout planned, what the week comes to is in sight over the bar of figures. So it is drawn this close.
        XPForecastScreen(title: "Plan your week", identifier: "phone.forecast.plan", top: 10) {
            let model = store.weekModel
            VStack(spacing: 10) {
                XPForecastPeriodNavigator(
                    label: model.label, isCurrent: store.weekOffset == 0, canGoBack: store.weekOffset > 0,
                    back: { Task { await store.showWeek(offset: store.weekOffset - 1) } },
                    forward: { Task { await store.showWeek(offset: store.weekOffset + 1) } },
                    home: { Task { await store.showWeek(offset: 0) } },
                    identifier: "phone.forecast.plan.week")
                XPForecastWeekStrip(store: store, model: model, selected: store.selectedTile?.day.start, identifier: "phone.forecast.plan.day") { tile in
                    store.selectedDay = tile.day.start
                }
            }
            if store.week != nil, let tile = store.selectedTile {
                day(tile)
                footer
            } else if let message = store.weekLoad.failureMessage {
                XPForecastStateView(title: "FORECAST UNAVAILABLE", message: message,
                                    retry: { Task { await store.refreshWeek() } })
            } else {
                XPForecastStateView(title: "WORKING IT OUT...", message: "Reading your week.", showsProgress: true)
            }
        }
    }

    private func day(_ tile: XPForecastWeekModel.Tile) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(store.calendar.dayTitle(tile.day).uppercased())
                    .font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.figure)
                    .lineLimit(1)
                    .rivalStatus(store.rivalDay(tile.day.start))
                Spacer(minLength: 4)
                XPForecastDayFigure(tile: tile)
            }
            .frame(minHeight: 22)
            VStack(alignment: .leading, spacing: 10) { cards(of: tile) }
        }
    }

    @ViewBuilder
    private func cards(of tile: XPForecastWeekModel.Tile) -> some View {
        if tile.state == .done, let actual = tile.actual {
            XPForecastStateView(title: actual.titles.joined(separator: " · "), message: XPForecastPlanText.done)
            if !tile.missed.isEmpty { XPForecastMissedCard(titles: tile.missed) }
        } else if tile.state == .missed {
            XPForecastMissedCard(titles: tile.missed)
        } else if tile.sessions.isEmpty {
            XPForecastEmptyDay(canPlan: tile.canPlan) { plan.pick(for: tile.day.start, in: store) }
        } else {
            if let actual = tile.actual {
                XPForecastEarnedRow(actual: actual)
                    .padding(10)
                    .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
                    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: 0x4A3D2A), lineWidth: 2) }
            }
            ForEach(tile.sessions, id: \.planID) { session in
                if tile.sessions.count > 1, let suggestion = store.rivalDay(tile.day.start)?.suggestion(for: session) {
                    RivalForecastLabel(suggestion)
                }
                sessionCard(session, tile: tile)
            }
        }
        if tile.canPlan, tile.actual != nil || !tile.sessions.isEmpty { addAnother(to: tile) }
    }

    private func addAnother(to tile: XPForecastWeekModel.Tile) -> some View {
        Button { plan.pick(for: tile.day.start, in: store) } label: {
            Label("Add another", systemImage: "plus")
                .font(IronroadStyle.gameFont(size: 19))
                .foregroundStyle(IronroadStyle.figure)
                .frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(IronroadStyle.phoneBronze, style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
                }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("phone.forecast.plan.add-another")
    }

    private func sessionCard(_ session: XPForecastSessionPayload, tile: XPForecastWeekModel.Tile) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(spacing: 0) {
                summary(session, day: tile.day.start)
                buttons(session, tile: tile)
            }
            XPForecastPlanSourceLine(store: store, planID: session.planID, canPlan: tile.canPlan)
        }
        .padding(12)
        .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8).strokeBorder(session.raisesPower ? IronroadStyle.figure : Color(hex: 0x4A3D2A), lineWidth: 2)
        }
    }

    private func summary(_ session: XPForecastSessionPayload, day: Date) -> some View {
        HStack(spacing: 10) {
            if let skill = Skill(forecastRaw: session.topSkill) {
                SkillIcon(skill: skill).frame(width: 34, height: 34)
                    .frame(width: 42, height: 42)
                    .background(Color(hex: 0x1B160E))
                    .overlay { Rectangle().stroke(Color(hex: 0x4A3D2A), lineWidth: 1) }
            }
            VStack(alignment: .leading, spacing: 2) {
                ForecastRoutineTitle(session: session, plan: store.plan(id: session.planID), day: day)
                Text(XPForecastPlanText.meta(session.coverage))
                    .font(IronroadStyle.font(.body, size: 16))
                    .foregroundStyle(session.coverage.isComplete ? IronroadStyle.muted : IronroadStyle.lagging)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            XPForecastSessionEstimate(session: session, size: 15)
        }
        .frame(minHeight: 43)
    }

    private func buttons(_ session: XPForecastSessionPayload, tile: XPForecastWeekModel.Tile) -> some View {
        HStack(spacing: 14) {
            XPForecastChangeExercise(store: store, plan: plan, planID: session.planID, tile: tile, size: 14, height: Self.buttonHeight)
            Button { plan.dayPage = .session(planID: session.planID) } label: {
                Text("XP breakdown ›").font(IronroadStyle.gameFont(size: 14)).foregroundStyle(IronroadStyle.figure)
                    .frame(minHeight: Self.buttonHeight).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("phone.forecast.plan.breakdown")
            Spacer(minLength: 0)
            if tile.canPlan {
                Button(role: .destructive) { Task { await store.remove(planID: session.planID) } } label: {
                    Text("Remove").font(IronroadStyle.gameFont(size: 14)).foregroundStyle(IronroadStyle.decayText)
                        .frame(minHeight: Self.buttonHeight).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.forecast.plan.remove")
            }
        }
    }

    @ViewBuilder
    private var footer: some View {
        if let week = store.week {
            Button { plan.dayPage = .compare } label: {
                XPForecastPlanTotals(week: week, isThisWeek: store.weekOffset == 0)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("phone.forecast.plan.compare")
        }
    }
}

/// What Plan your week opens over the chosen day: a session's XP and then its
/// sets, or the plan beside a week of rest.
struct XPForecastPlanDayPage: View {
    @Bindable var store: XPForecastPhoneStore
    @Bindable var plan: PlanPlace
    let page: PlanPlace.DayPage

    /// As last read, while its week is being read again.
    private func session(_ planID: String) -> XPForecastSessionPayload? {
        store.week?.sessions.first { $0.planID == planID } ?? store.session(planID: planID)
    }

    var body: some View {
        switch page {
        case .session(let planID):
            if let session = session(planID) {
                XPForecastSessionScreen(store: store, session: session,
                                        openSets: { plan.dayPage = .sets(planID: planID, exerciseID: $0) })
                    .phoneShellNavigationDepth(PhoneShellNavigationDepth.secondPush)
            }
        case .sets(let planID, let exerciseID):
            if let session = session(planID) {
                XPForecastSetScreen(store: store, session: session, exerciseID: exerciseID, keptSet: $plan.openSet)
                    .phoneShellNavigationDepth(PhoneShellNavigationDepth.thirdPush)
            }
        case .compare:
            XPForecastCompare(store: store).phoneShellNavigationDepth(PhoneShellNavigationDepth.secondPush)
        }
    }
}

/// The plan against a week of rest, or why that week is not on hand.
struct XPForecastCompare: View {
    let store: XPForecastPhoneStore

    var body: some View {
        if let week = store.week {
            XPForecastCompareScreen(payload: week, calendar: store.calendar)
        } else {
            XPForecastScreen(title: XPForecastCompareScreen.title, identifier: "phone.forecast.compare") {
                if let message = store.weekLoad.failureMessage {
                    XPForecastStateView(title: "FORECAST UNAVAILABLE", message: message, retry: { Task { await store.refreshWeek() } })
                } else {
                    XPForecastStateView(title: "WORKING IT OUT...", message: "Reading your week.", showsProgress: true)
                }
            }
        }
    }
}

extension XPForecastPhoneStore {
    /// Turns the week to the day planning opens on. A week that is over cannot
    /// be planned, so this week opens instead.
    func showPlan(on initialDay: Date) async {
        let offset = calendar.weekOffset(of: initialDay, from: today)
        let day = offset < 0 ? today : initialDay
        if max(0, offset) != weekOffset || week == nil {
            await showWeek(offset: max(0, offset), selecting: day)
        } else {
            selectedDay = day
        }
    }

    /// The first time a week with a plan is left, its forecast plays (`FirstForecast`).
    var showsFirstForecast: Bool { !hasSeenReveal && !plans.isEmpty }
}

enum XPForecastPlanText {
    static let done = "Done. This day shows what was earned."

    static func meta(_ coverage: XPForecastCoveragePayload) -> String {
        XPForecastText.exercises(coverage.exerciseCount, coverage: coverage)
    }
}

/// What a day is worth, beside its name: earned, estimated, or nothing yet.
struct XPForecastDayFigure: View {
    let tile: XPForecastWeekModel.Tile

    var body: some View {
        if tile.state == .missed {
            Text(XPForecastMissed.word.uppercased())
                .font(IronroadStyle.font(.body, size: 13)).tracking(1.6).foregroundStyle(IronroadStyle.lagging).lineLimit(1)
        } else if tile.sessions.isEmpty && tile.actual == nil {
            Text(tile.canPlan ? "NOTHING PLANNED" : "REST DAY")
                .font(IronroadStyle.font(.body, size: 13)).tracking(1.6).foregroundStyle(IronroadStyle.muted)
        } else if tile.state == .done {
            XPForecastEarnedBadge(xp: tile.xp)
        } else if tile.actual != nil || tile.sessions.contains(where: { $0.coverage.estimatedExerciseCount > 0 }) {
            XPForecastEstimateBadge(xp: tile.xp)
        }
    }
}

/// A day gone by and what it missed, on the planning pages of iPhone and iPad.
struct XPForecastMissedCard: View {
    let titles: [String]

    var body: some View {
        XPForecastMissedRows(titles: titles)
            .padding(14)
            .frame(maxWidth: .infinity)
            .background(XPForecastMissed.fill, in: RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(XPForecastMissed.edge, lineWidth: 2) }
    }
}

/// A day with nothing on it. On iPad it fills the day's pane, and its button
/// stops at a button's width.
struct XPForecastEmptyDay: View {
    let canPlan: Bool
    var fills = false
    let add: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            SkillIcon(skill: .flexibility)
                .frame(width: 40, height: 40)
                .opacity(0.6)
                .frame(width: 72, height: 72)
                .background(IronroadStyle.well, in: Circle())
                .overlay { Circle().stroke(IronroadStyle.frame, lineWidth: 2) }
            Text(canPlan ? "A rest day, for now" : "A rest day")
                .font(IronroadStyle.gameFont(size: 20)).foregroundStyle(Color(hex: 0xC9BFA0))
            if canPlan {
                XPForecastPrimaryButton(title: "Add to day", systemImage: "plus") {
                    add()
                }
                .frame(maxWidth: fills ? PadPanes.buttonWidth : nil)
                .accessibilityIdentifier("phone.forecast.plan.add")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 26)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, maxHeight: fills ? .infinity : nil)
        .background(Color(hex: 0x1B160E).opacity(fills ? 0.7 : 1), in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10).strokeBorder(Color(hex: 0x55524A), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
        }
    }
}

/// A session's leading skill: its progress now, and after the session ("to 64").
struct XPForecastTopSkillBar: View {
    let session: XPForecastSessionPayload

    var body: some View {
        if let top = progress {
            HStack(spacing: 6) {
                Text(top.name).font(IronroadStyle.font(.body, size: 16)).foregroundStyle(IronroadStyle.cream)
                Spacer(minLength: 2)
                Text("to \(top.nextLevel)").font(IronroadStyle.font(.body, size: 15)).foregroundStyle(IronroadStyle.muted)
            }
            XPForecastProgressBar(earned: top.from, planned: max(0, top.to - top.from))
        }
    }

    /// The top skill's bar: progress through its level now, and after the
    /// session ("13% › 69% to 34").
    private var progress: (name: String, from: Double, to: Double, nextLevel: Int)? {
        guard let skill = Skill(forecastRaw: session.topSkill),
              let next = session.nextLevels.first(where: { $0.skill == skill.rawValue }),
              let gained = session.skills.first(where: { $0.skill == skill.rawValue })?.xp else { return nil }
        let levelSpan = Double(LevelCurve.xp(forLevel: next.level) - LevelCurve.xp(forLevel: max(1, next.level - 1)))
        guard levelSpan > 0 else { return nil }
        let after = 1 - next.xpRemaining / levelSpan
        let before = session.levelUps.contains { $0.skill == skill.rawValue } ? 0 : max(0, after - gained / levelSpan)
        return (skill.displayName, before, after, next.level)
    }
}

/// "Change", for an exercise planned by itself: its page, to set it to
/// something else. What it was planned from has sets of its own to change.
struct XPForecastChangeExercise: View {
    let store: XPForecastPhoneStore
    let plan: PlanPlace
    let planID: String
    let tile: XPForecastWeekModel.Tile
    let size: CGFloat
    var height: CGFloat = 40

    var body: some View {
        if tile.canPlan, let exercise = store.plan(id: planID)?.exercise {
            Button { plan.openExercise(exercise, planID: planID, on: tile.day.start) } label: {
                Text("Change").font(IronroadStyle.gameFont(size: size)).foregroundStyle(IronroadStyle.figure)
                    .frame(minHeight: height).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("phone.forecast.plan.change")
        }
    }
}

/// Where a planned session came from, when there is something to say of it: it
/// repeats a past one, or its routine has changed or gone since.
struct XPForecastPlanSourceLine: View {
    @Bindable var store: XPForecastPhoneStore
    let planID: String
    let canPlan: Bool

    var body: some View {
        if let plan = store.plan(id: planID), plan.kind == .pastSession, let date = plan.sourceDate {
            Text(XPForecastText.repeatsSession(from: date, calendar: store.calendar))
                .font(IronroadStyle.font(.body, size: 15)).foregroundStyle(IronroadStyle.muted)
                .accessibilityIdentifier("phone.forecast.plan.repeats")
        } else if let plan = store.plan(id: planID), plan.source != .current {
            HStack(spacing: 10) {
                Text(plan.source == .deleted ? "This routine was deleted; the saved copy still counts."
                                              : "This routine has changed since you planned it.")
                    .font(IronroadStyle.font(.body, size: 15)).foregroundStyle(IronroadStyle.lagging)
                if plan.source == .newerAvailable, canPlan {
                    Spacer(minLength: 0)
                    Button { Task { await store.refreshSource(planID: planID) } } label: {
                        Text("Update").font(IronroadStyle.gameFont(size: 14)).foregroundStyle(IronroadStyle.figure)
                            .padding(.horizontal, 12).frame(minHeight: 40).contentShape(Rectangle())
                            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(IronroadStyle.phoneBronze, lineWidth: 1) }
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isUpdating(planID: planID))
                    .accessibilityIdentifier("phone.forecast.plan.update")
                }
            }
        }
    }
}

/// "THIS WEEK", what the plan does to Power, and what it should earn. It opens
/// the plan beside a week of rest.
struct XPForecastPlanTotals: View {
    let week: XPForecastPayload
    let isThisWeek: Bool
    /// iPad's foot of the page: the height is the page's, and the sword is at its own size.
    var isLarge = false

    var body: some View {
        HStack(spacing: isLarge ? 14 : 10) {
            Image("EquipmentWeapon").resizable().interpolation(.none).scaledToFit()
                .frame(width: isLarge ? 44 : 24, height: isLarge ? 44 : 30)
            VStack(alignment: .leading, spacing: isLarge ? 2 : 0) {
                Text(isThisWeek ? "THIS WEEK" : "THAT WEEK")
                    .font(IronroadStyle.font(.body, size: isLarge ? 15 : 13)).tracking(isLarge ? 1 : 1.6)
                    .foregroundStyle(IronroadStyle.muted)
                HStack(spacing: 4) {
                    let power = week.powerBeforePlan, end = week.plan.end.power
                    Text(end == power ? "Power \(power)" : "Power \(power) ›").font(IronroadStyle.gameFont(size: figureSize)).foregroundStyle(IronroadStyle.cream)
                    if end != power {
                        Text("\(end)").font(IronroadStyle.gameFont(size: figureSize)).foregroundStyle(end > power ? IronroadStyle.progress : IronroadStyle.cream)
                    }
                }
            }
            Spacer(minLength: 4)
            XPForecastEstimate(xp: week.plannedXP, size: isLarge ? 20 : 17)
            if week.plannedXP != nil { XPForecastKinetics(text: "+\(week.plannedKinetics)", size: isLarge ? 20 : 16) }
            PhoneLinkChevron().foregroundStyle(isLarge ? IronroadStyle.cream : IronroadStyle.header)
        }
        .padding(.horizontal, isLarge ? 16 : 12)
        .padding(.vertical, isLarge ? 0 : 10)
        .frame(maxHeight: isLarge ? .infinity : nil)
        .modifier(Ground(isStone: isLarge))
    }

    private struct Ground: ViewModifier {
        let isStone: Bool

        func body(content: Content) -> some View {
            if isStone {
                content.stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 7, seed: 9_310)
                    .contentShape(Rectangle())
            } else {
                content
                    .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
                    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: 0x4A3D2A), lineWidth: 2) }
            }
        }
    }

    private var figureSize: CGFloat { isLarge ? 20 : 18 }
}

/// The first forecast, over everything, once the first week planned is left: by Back, a swipe or another
/// tab. On iPad Save plays it over the week itself. It stands on Home, which is there whichever way was taken.
struct FirstForecast: ViewModifier {
    let store: XPForecastPhoneStore
    @Bindable var plan: PlanPlace
    /// The week being planned is the page in front.
    let isPlanning: Bool
    @Environment(\.shellLayout) private var layout

    func body(content: Content) -> some View {
        content
            .onChange(of: isPlanning) { plan.weekIsInFront(isPlanning, in: store) }
            .onChange(of: plan.isForecastDue(in: store)) { _, isDue in
                guard isDue else { return }
                var transaction = Transaction()
                // An iPad's is a card over the dimmed page, so it does not slide up from the bottom.
                transaction.disablesAnimations = layout.style == .pad
                withTransaction(transaction) { plan.playForecast() }
            }
            .modifier(ForecastReveal(store: store, plan: plan, isPlanning: isPlanning,
                                     showsReveal: Binding(get: { plan.showsReveal && store.week != nil }, set: { plan.showsReveal = $0 })))
    }
}

/// The week played over the whole screen, once.
private struct ForecastReveal: ViewModifier {
    let store: XPForecastPhoneStore
    @Bindable var plan: PlanPlace
    let isPlanning: Bool
    @Binding var showsReveal: Bool

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $showsReveal) {
                if let week = store.week {
                    XPForecastRevealScreen(payload: week, calendar: store.calendar, step: $plan.revealStep) {
                        store.hasSeenReveal = true
                        plan.showsReveal = false
                        // Save leaves the week as well.
                        if isPlanning { plan.close() }
                    }
                }
            }
    }
}

/// The refresh arrow, which goes round until the answer is in.
struct TurningArrow: View {
    let isTurning: Bool
    @State private var turn = 0.0

    var body: some View {
        Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .heavy))
            .rotationEffect(.degrees(turn))
            .task(id: isTurning) {
                guard isTurning else {
                    // On to the top, where it stops upright.
                    withAnimation(.easeOut(duration: 0.2)) { turn = (turn / 360).rounded(.up) * 360 }
                    return
                }
                while !Task.isCancelled {
                    withAnimation(.linear(duration: 0.8)) { turn += 360 }
                    try? await Task.sleep(for: .seconds(0.8))
                }
            }
    }
}

struct XPForecastNoPastSessions: View {
    let message: String

    var body: some View {
        Text(message)
            .font(IronroadStyle.font(.body, size: 17)).foregroundStyle(IronroadStyle.muted)
            .padding(.vertical, 6)
            .accessibilityIdentifier("chooser.past.empty")
    }
}

/// The picture on a routine's row: the skill it trains most.
struct XPForecastPickIcon: View {
    let topSkill: String?
    let box: CGFloat

    var body: some View {
        Group {
            if let skill = Skill(forecastRaw: topSkill) {
                SkillIcon(skill: skill).frame(width: 34, height: 34)
            } else {
                Image(systemName: "list.bullet").foregroundStyle(IronroadStyle.muted)
            }
        }
        .frame(width: box, height: box)
        .background(Color(hex: 0x1B160E))
        .overlay { Rectangle().stroke(Color(hex: 0x4A3D2A), lineWidth: 1) }
    }
}
