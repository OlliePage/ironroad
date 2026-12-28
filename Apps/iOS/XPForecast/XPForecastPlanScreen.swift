import IronroadCore
import SwiftUI

/// "Plan your week": the week strip, the chosen day, and Add to day or Add
/// another. Any day from today on can be planned; past days cannot.
struct XPForecastPlanScreen: View {
    @Bindable var store: XPForecastPhoneStore
    let initialDay: Date
    /// Until then the list of routines, and the first forecast, wait.
    @State private var hasOpened = false
    @Environment(ShellPlace.self) private var place
    @Environment(\.dismiss) private var dismiss

    private var plan: PlanPlace { place.plan }
    @Environment(\.pageIsInFront) private var isInFront

    /// What is open on this page, from the place it shares with the iPad's.
    private func opened<Value>(_ value: ReferenceWritableKeyPath<PlanPlace, Value?>) -> Binding<Value?> {
        Binding(get: { hasOpened ? plan[keyPath: value] : nil }, set: { plan[keyPath: value] = $0 })
    }

    var body: some View {
        XPForecastScreen(title: "Plan your week", identifier: "phone.forecast.plan") {
            let model = store.weekModel
            XPForecastPeriodNavigator(
                label: model.label, isCurrent: store.weekOffset == 0, canGoBack: store.weekOffset > 0,
                back: { Task { await store.showWeek(offset: store.weekOffset - 1) } },
                forward: { Task { await store.showWeek(offset: store.weekOffset + 1) } },
                home: { Task { await store.showWeek(offset: 0) } },
                identifier: "phone.forecast.plan.week")
            XPForecastWeekStrip(model: model, selected: store.selectedTile?.day.start, identifier: "phone.forecast.plan.day") { tile in
                store.selectedDay = tile.day.start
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
        .task {
            // Back from a page it opened, the strip stays where it was left.
            guard !hasOpened else { return }
            let isNew = plan.arriveOnPhone(on: store.selectedTile.flatMap { $0.canPlan ? $0.day.start : nil },
                                           hasPicked: store.hasPicked)
            hasOpened = true
            if isNew { await store.showPlan(on: initialDay) }
        }
        .modifier(XPForecastPickerSheet(store: store, plan: plan, pickerDay: opened(\.pickerDay).waiting(unless: isInFront)))
        .xpForecastReveal(store: store, plan: plan, isReady: hasOpened) { dismiss() }
    }

    @ViewBuilder
    private func day(_ tile: XPForecastWeekModel.Tile) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(store.calendar.dayTitle(tile.day).uppercased())
                .font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.figure)
                .lineLimit(1)
            Spacer(minLength: 4)
            XPForecastDayFigure(tile: tile)
        }

        if tile.state == .done, let actual = tile.actual {
            XPForecastStateView(title: actual.titles.joined(separator: " · "), message: XPForecastPlanText.done)
        } else if tile.sessions.isEmpty {
            XPForecastEmptyDay(canPlan: tile.canPlan) { plan.pick(for: tile.day.start) }
        } else {
            if let actual = tile.actual {
                XPForecastEarnedRow(actual: actual)
                    .padding(10)
                    .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
                    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: 0x4A3D2A), lineWidth: 2) }
            }
            ForEach(tile.sessions, id: \.planID) { session in sessionCard(session, tile: tile) }
        }
        if tile.canPlan, tile.actual != nil || !tile.sessions.isEmpty { addAnother(to: tile) }
    }

    private func addAnother(to tile: XPForecastWeekModel.Tile) -> some View {
        Button { plan.pick(for: tile.day.start) } label: {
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
            HStack(spacing: 10) {
                if let skill = Skill(forecastRaw: session.topSkill) {
                    SkillIcon(skill: skill).frame(width: 34, height: 34)
                        .frame(width: 42, height: 42)
                        .background(Color(hex: 0x1B160E))
                        .overlay { Rectangle().stroke(Color(hex: 0x4A3D2A), lineWidth: 1) }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.title).font(IronroadStyle.font(.body, size: 23)).foregroundStyle(IronroadStyle.cream)
                        .lineLimit(1).truncationMode(.tail)
                    Text(XPForecastPlanText.meta(session.coverage))
                        .font(IronroadStyle.font(.body, size: 16))
                        .foregroundStyle(session.coverage.isComplete ? IronroadStyle.muted : IronroadStyle.lagging)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                XPForecastSessionEstimate(session: session, size: 15)
            }
            XPForecastTopSkillBar(session: session)
            HStack(spacing: 14) {
                Button { plan.dayPage = .session(planID: session.planID) } label: {
                    Text("XP breakdown ›").font(IronroadStyle.gameFont(size: 14)).foregroundStyle(IronroadStyle.figure)
                        .frame(minHeight: 40).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.forecast.plan.breakdown")
                Spacer(minLength: 0)
                if tile.canPlan {
                    Button(role: .destructive) { Task { await store.remove(planID: session.planID) } } label: {
                        Text("Remove").font(IronroadStyle.gameFont(size: 14)).foregroundStyle(IronroadStyle.decayText)
                            .frame(minHeight: 40).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("phone.forecast.plan.remove")
                }
            }
            XPForecastPlanSourceLine(store: store, planID: session.planID, canPlan: tile.canPlan)
        }
        .padding(10)
        .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8).strokeBorder(session.raisesPower ? IronroadStyle.figure : Color(hex: 0x4A3D2A), lineWidth: 2)
        }
    }

    private var footer: some View {
        VStack(spacing: 10) {
            if let week = store.week {
                Button { plan.dayPage = .compare } label: {
                    XPForecastPlanTotals(week: week, isThisWeek: store.weekOffset == 0)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.forecast.plan.compare")
            }
            XPForecastSecondaryButton(title: "Save") {
                if store.showsRevealOnSave { plan.showReveal() } else { dismiss() }
            }
            .disabled(!plan.canSave(in: store))
            .accessibilityIdentifier("phone.forecast.plan.save")
        }
    }
}

/// The iPhone's list of routines, over the plan.
private struct XPForecastPickerSheet: ViewModifier {
    let store: XPForecastPhoneStore
    let plan: PlanPlace
    @Binding var pickerDay: PlanPlace.PickerDay?

    func body(content: Content) -> some View {
        content
        .sheet(item: $pickerDay, onDismiss: tellWhatWasNotAdded) { day in
            XPForecastRoutinePicker(store: store, plan: plan, day: day.start) { plan.closePicker(notAdded: $0, in: store) }
                // The sheet is outside the shell panel, so its pushed routine
                // needs its own back button.
                .environment(\.isPhoneShellOverlay, false)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .onAppear { plan.isListUp = true }
                .onDisappear { plan.isListUp = false }
        }
    }

    private func tellWhatWasNotAdded() {
        if let notAdded = plan.notAdded { store.actionMessage = notAdded }
        plan.notAdded = nil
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

    /// The first Save with a plan plays the forecast out; every other closes.
    var showsRevealOnSave: Bool { !hasSeenReveal && !plans.isEmpty }
}

enum XPForecastPlanText {
    static let done = "Done. This day shows what was earned."

    /// "ADD TO WEDNESDAY 7".
    static func addTo(_ day: Date, in calendar: XPForecastCalendar) -> String {
        "ADD TO \(calendar.dayTitle(calendar.day(containing: day)).uppercased())"
    }

    /// "6 exercises · 1 not estimated".
    static func meta(_ coverage: XPForecastCoveragePayload) -> String {
        meta(exerciseCount: coverage.exerciseCount, coverage: coverage)
    }

    static func meta(exerciseCount count: Int, coverage: XPForecastCoveragePayload?) -> String {
        var parts = ["\(count) exercise\(count == 1 ? "" : "s")"]
        if let coverage, !coverage.isComplete {
            parts.append(coverage.estimatedExerciseCount == 0 ? "not estimated"
                         : "\(coverage.notEstimatedExerciseCount) not estimated")
        }
        return parts.joined(separator: " · ")
    }
}

/// What a day is worth, beside its name: earned, estimated, or nothing yet.
struct XPForecastDayFigure: View {
    let tile: XPForecastWeekModel.Tile

    var body: some View {
        if tile.sessions.isEmpty && tile.actual == nil {
            Text(tile.canPlan ? "NOTHING PLANNED" : "REST DAY")
                .font(IronroadStyle.font(.body, size: 13)).tracking(1.6).foregroundStyle(IronroadStyle.muted)
        } else if tile.state == .done {
            XPForecastEarnedBadge(xp: tile.xp)
        } else if tile.actual != nil || tile.sessions.contains(where: { $0.coverage.estimatedExerciseCount > 0 }) {
            XPForecastEstimateBadge(xp: tile.xp)
        }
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
                    Text("Power \(week.powerBeforePlan) ›").font(IronroadStyle.gameFont(size: figureSize)).foregroundStyle(IronroadStyle.cream)
                    Text("\(week.plan.end.power)").font(IronroadStyle.gameFont(size: figureSize))
                        .foregroundStyle(week.plan.end.power > week.powerBeforePlan ? IronroadStyle.progress : IronroadStyle.cream)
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

extension View {
    /// The first forecast, played over everything after the first Save.
    func xpForecastReveal(store: XPForecastPhoneStore, plan: PlanPlace, isReady: Bool,
                          finish: @escaping () -> Void) -> some View {
        modifier(XPForecastRevealCover(store: store, plan: plan, showsReveal: Binding(
            get: { isReady && plan.showsReveal }, set: { plan.showsReveal = $0 }), finish: finish))
    }
}

private struct XPForecastRevealCover: ViewModifier {
    let store: XPForecastPhoneStore
    @Bindable var plan: PlanPlace
    @Binding var showsReveal: Bool
    let finish: () -> Void

    func body(content: Content) -> some View {
        content
        .fullScreenCover(isPresented: $showsReveal) {
            if let week = store.week {
                XPForecastRevealScreen(payload: week, calendar: store.calendar, step: $plan.revealStep) {
                    store.hasSeenReveal = true
                    showsReveal = false
                    finish()
                }
            } else {
                XPForecastPrimaryButton(title: "Continue") {
                    showsReveal = false
                    finish()
                }
                .padding(20)
            }
        }
    }
}

/// "Your routines" for one day: the routines in their folders, then the
/// past sessions that can be planned again, a running tally of what the
/// ticked ones add, search and refresh, then Add.
struct XPForecastRoutinePicker: View {
    @Bindable var store: XPForecastPhoneStore
    @Bindable var plan: PlanPlace
    let day: Date
    /// Closes the picker, with what to say if something was not added.
    let close: (String?) -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                header
                XPForecastPickerTally(store: store, day: day).padding(.horizontal, 14)
                XPForecastPickerSearch(store: store, search: $plan.search, day: day).padding(.horizontal, 14)
                XPForecastUpdateLine(store: store).padding(.horizontal, 14)
                content
                XPForecastPrimaryButton(title: "Add", enabled: store.hasPicked && !store.isSaving) {
                    Task { close(await store.addPicked(to: day)) }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
                .accessibilityIdentifier("phone.forecast.picker.add")
            }
            .background(IronroadStyle.well)
            .accessibilityIdentifier("phone.forecast.picker")
            .navigationDestination(item: $plan.routinePage) { page in
                XPForecastRoutineScreen(store: store, page: page, day: day) { plan.take(page, in: store) }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
        // It closes itself once what was picked is in the plan.
        .interactiveDismissDisabled(store.isSaving)
        .task { await store.loadLibrary(for: day, refresh: false) }
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(XPForecastPlanText.addTo(day, in: store.calendar))
                    .font(IronroadStyle.font(.body, size: 15)).tracking(1.4).foregroundStyle(IronroadStyle.muted)
                    .lineLimit(1)
                Text("Your routines").font(IronroadStyle.gameFont(size: 26)).foregroundStyle(IronroadStyle.figure)
            }
            Spacer(minLength: 0)
            Button { close(nil) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .heavy))
                    .foregroundStyle(IronroadStyle.cream)
                    .frame(width: 40, height: 40)
                    .background(IronroadStyle.frame, in: Circle())
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.plain)
            .disabled(store.isSaving)
            .accessibilityIdentifier("phone.forecast.picker.close")
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
    }

    @ViewBuilder
    private var content: some View {
        if let library = store.library {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    XPForecastLibraryNotice(library: library)
                    ForEach(store.pickGroups(matching: plan.search)) { group in
                        let open = store.folderFolding.showsRoutines(forKey: group.key, searching: !plan.search.isEmpty)
                        VStack(alignment: .leading, spacing: 6) {
                            XPForecastPickHeading(group: group, isOpen: open) { store.toggleFolder(group.key) }
                            if let empty = group.empty {
                                XPForecastNoPastSessions(message: empty)
                            } else if open {
                                ForEach(group.rows) { XPForecastPickRow(store: store, plan: plan, pick: $0) }
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
            }
        } else {
            XPForecastLibraryWait(store: store, day: day)
                .padding(.horizontal, 14)
            Spacer()
        }
    }
}

/// What the ticked routines add, to the day and to its week.
struct XPForecastPickerTally: View {
    let store: XPForecastPhoneStore
    let day: Date

    var body: some View {
        let estimate = store.pickedEstimate(for: day)
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("SELECTED").font(IronroadStyle.font(.label, size: 13)).tracking(1.6).foregroundStyle(IronroadStyle.muted)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    IronroadStyle.numberText(XPForecastText.estimate(estimate.xp), size: 32).foregroundStyle(IronroadStyle.levelUp)
                        .contentTransition(.numericText())
                        .animation(.easeOut(duration: 0.4), value: estimate.xp)
                    Text("XP").font(IronroadStyle.font(.label, size: 15)).tracking(1.2).foregroundStyle(IronroadStyle.muted)
                }
                if estimate.notEstimated > 0 {
                    Text("+ \(estimate.notEstimated) routine\(estimate.notEstimated == 1 ? "" : "s") not estimated")
                        .font(IronroadStyle.font(.body, size: 16)).foregroundStyle(IronroadStyle.lagging)
                }
            }
            Spacer(minLength: 4)
            if let weekXP = estimate.weekXP {
                VStack(alignment: .trailing, spacing: 4) {
                    Text(store.calendar.weekOffset(of: day, from: store.today) == 0 ? "THIS WEEK" : "THAT WEEK")
                        .font(IronroadStyle.font(.label, size: 13)).tracking(1.6).foregroundStyle(IronroadStyle.muted)
                    IronroadStyle.numberText(XPForecastText.estimate(weekXP), size: 17).foregroundStyle(IronroadStyle.cream)
                    if let kinetics = estimate.weekKinetics { XPForecastKinetics(text: "+\(kinetics)", size: 16) }
                }
                .padding(.leading, 12)
                .overlay(alignment: .leading) { Rectangle().fill(Color(hex: 0x4A3D2A)).frame(width: 1) }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(store.hasPicked ? IronroadStyle.figure : IronroadStyle.phoneBronze, lineWidth: 2)
        }
    }
}

/// The search over routines and past sessions, and the button that reads them again.
struct XPForecastPickerSearch: View {
    let store: XPForecastPhoneStore
    @Binding var search: String
    let day: Date
    var height: CGFloat = 40
    var focus: FocusState<Bool>.Binding?

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(IronroadStyle.header)
                field
                    .font(IronroadStyle.font(.body, size: 20))
                    .foregroundStyle(IronroadStyle.cream)
                    .textInputAutocapitalization(.never)
                    .accessibilityIdentifier("phone.forecast.picker.search")
            }
            .padding(.horizontal, 10)
            .frame(minHeight: height)
            .background(Color(hex: 0x1B160E), in: RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).stroke(Color(hex: 0x4A3D2A), lineWidth: 1) }
            Button { Task { await store.loadLibrary(for: day, refresh: true) } } label: {
                HStack(spacing: 6) {
                    TurningArrow(isTurning: store.isRefreshingLibrary)
                    if let fetchedAt = store.library?.fetchedAt {
                        Text(fetchedAt.formatted(date: .omitted, time: .shortened)).font(IronroadStyle.font(.label, size: 15))
                    }
                }
                .foregroundStyle(IronroadStyle.muted)
                .padding(.horizontal, 10)
                .frame(minHeight: height)
                .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).stroke(Color(hex: 0x4A3D2A), lineWidth: 1) }
            }
            .buttonStyle(.plain)
            .disabled(store.isRefreshingLibrary)
            .accessibilityIdentifier("phone.forecast.picker.refresh")
        }
    }

    @ViewBuilder
    private var field: some View {
        let words = store.pastSessions == nil ? "Search routines" : "Search routines and past sessions"
        if let focus {
            TextField(words, text: $search).focused(focus)
        } else {
            TextField(words, text: $search)
        }
    }
}

/// What a refresh brought, under the search until it has been read.
struct XPForecastUpdateLine: View {
    let store: XPForecastPhoneStore

    var body: some View {
        ZStack {
            if let words = store.updateWords {
                IronroadStyle.wordsText(words, size: 17)
                    .foregroundStyle(IronroadStyle.cream)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("phone.forecast.picker.update")
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.25), value: store.updateWords)
    }
}

/// The refresh arrow, which goes round until the answer is in.
private struct TurningArrow: View {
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

/// What the list says of itself above the folders: that the connection to Hevy
/// is refused, or that there are no routines in it yet.
struct XPForecastLibraryNotice: View {
    let library: XPForecastRoutineLibraryPayload

    var body: some View {
        // The routines are kept here whatever Hevy says, so only an empty list has nothing to
        // show. A key that Hevy refuses stays refused until the player does something about it.
        if let problem = library.problem, library.isEmpty || problem == .unauthorised && library.fetchedAt != nil {
            XPForecastStateView(title: library.isEmpty ? "ROUTINES UNAVAILABLE" : "NOT UPDATED FROM HEVY", message: XPForecastText.problem(problem))
        }
        if library.fetchedAt != nil && library.isEmpty {
            XPForecastStateView(title: "NO ROUTINES YET",
                                message: "Make one in Train, or save one in your workout app and refresh.")
        }
    }
}

/// In the list's place until the routines have been read.
struct XPForecastLibraryWait: View {
    let store: XPForecastPhoneStore
    let day: Date

    var body: some View {
        if let message = store.libraryLoad.failureMessage {
            XPForecastStateView(title: "ROUTINES UNAVAILABLE", message: message,
                                retry: { Task { await store.loadLibrary(for: day, refresh: true) } })
        } else {
            XPForecastStateView(title: "READING YOUR ROUTINES...", message: "This can take a moment the first time.",
                                showsProgress: true)
        }
    }
}

struct XPForecastNoPastSessions: View {
    let message: String

    var body: some View {
        Text(message)
            .font(IronroadStyle.font(.body, size: 17)).foregroundStyle(IronroadStyle.muted)
            .padding(.vertical, 6)
            .accessibilityIdentifier("phone.forecast.picker.past.empty")
    }
}

/// A folder of routines, or the past sessions below the folders.
struct XPForecastPickGroup: Identifiable {
    /// Its place in the list; the past sessions are last.
    let id: Int
    let key: String
    let title: String
    let summary: String
    let isTicked: Bool
    /// What a search left of it.
    let rows: [XPForecastPick]
    /// Said in place of the rows when there have never been any.
    var empty: String?
}

/// One thing that can be ticked: a routine, or a past session to do again.
struct XPForecastPick: Identifiable {
    /// The end of its row's identifier, and of its ›'s.
    let id: String
    let detailID: String
    let page: PlanPlace.RoutinePage
    let title: String
    let meta: String
    let estimate: XPForecastRoutineEstimatePayload?
    /// A Health activity has nothing more to show than its row, so it has no ›.
    let hasDetail: Bool
    var isFromHevy = false
    /// It came in with the last update.
    var isNew = false
    /// The player has changed it, and Hevy has a newer version.
    var isNewer = false
}

extension XPForecastPhoneStore {
    /// The routines in their folders and then "Past sessions": the latest of
    /// each session from the last 90 days, found by the same search and folded
    /// like a folder, under the same folder glyph (no new system symbol; pixel
    /// art pending). Left out entirely when the server does not offer them.
    func pickGroups(matching search: String) -> [XPForecastPickGroup] {
        func isFound(_ title: String) -> Bool { search.isEmpty || title.localizedCaseInsensitiveContains(search) }
        let folders = library?.folders ?? []
        var groups: [XPForecastPickGroup] = folders.enumerated().compactMap { offset, folder in
            let routines = folder.routines.filter { isFound($0.title) }
            guard !routines.isEmpty else { return nil }
            let ticked = folder.routines.filter { pickedRoutineIDs.contains($0.id) }.count
            return XPForecastPickGroup(
                id: offset, key: XPForecastFolderFolding.key(forFolderID: folder.folderID), title: folder.title,
                summary: XPForecastFolderFolding.summary(routineCount: folder.routines.count, tickedCount: ticked),
                isTicked: ticked > 0, rows: routines.map(pick))
        }
        if let past = pastSessions {
            let matches = past.sessions.filter { isFound($0.title) }
            if !matches.isEmpty || search.isEmpty {
                let ticked = past.sessions.filter { pickedPastSessionIDs.contains($0.id) }.count
                groups.append(XPForecastPickGroup(
                    id: folders.count, key: XPForecastFolderFolding.pastSessionsKey, title: "Past sessions",
                    summary: XPForecastFolderFolding.summary(sessionCount: past.sessions.count, tickedCount: ticked),
                    isTicked: ticked > 0, rows: matches.map(pick),
                    empty: past.sessions.isEmpty ? "No past sessions in the last \(past.days) days" : nil))
            }
        }
        return groups
    }

    private func pick(_ routine: XPForecastRoutineSummaryPayload) -> XPForecastPick {
        XPForecastPick(id: "routine.\(routine.id)", detailID: "detail.\(routine.id)", page: .routine(routine.id), title: routine.title,
                       meta: XPForecastPlanText.meta(exerciseCount: routine.exerciseCount, coverage: routine.estimate?.coverage),
                       estimate: routine.estimate, hasDetail: true, isFromHevy: routine.isFromHevy == true,
                       isNew: newRoutineIDs.contains(routine.id), isNewer: routine.isNewerInHevy == true)
    }

    private func pick(_ session: XPForecastPastSessionPayload) -> XPForecastPick {
        XPForecastPick(id: "past.\(session.id)", detailID: "past-detail.\(session.id)", page: .pastSession(session.id),
                       title: session.title, meta: XPForecastText.pastSessionMeta(session, calendar: calendar),
                       estimate: session.estimate, hasDetail: session.source == .workout)
    }

    func isPicked(_ page: PlanPlace.RoutinePage) -> Bool {
        switch page {
        case .routine(let id): pickedRoutineIDs.contains(id)
        case .pastSession(let id): pickedPastSessionIDs.contains(id)
        }
    }

    func togglePick(_ page: PlanPlace.RoutinePage) {
        switch page {
        case .routine(let id):
            if pickedRoutineIDs.contains(id) { pickedRoutineIDs.remove(id) } else { pickedRoutineIDs.insert(id) }
        case .pastSession(let id): togglePastSession(id)
        }
    }
}

struct XPForecastPickHeading: View {
    let group: XPForecastPickGroup
    let isOpen: Bool
    let toggle: () -> Void

    var body: some View {
        Button {
            withAnimation(.easeOut(duration: 0.18)) { toggle() }
        } label: {
            HStack(spacing: 8) {
                PhoneLinkChevron().foregroundStyle(IronroadStyle.header)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    .frame(width: 14)
                Image(systemName: "folder").font(.system(size: 13)).foregroundStyle(Color(hex: 0xC8A060))
                Text(group.title).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.cream).lineLimit(1)
                Spacer(minLength: 4)
                Text(group.summary)
                    .font(IronroadStyle.font(.body, size: 16))
                    .foregroundStyle(group.isTicked ? IronroadStyle.figure : IronroadStyle.muted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("phone.forecast.picker.folder.\(group.key)")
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

/// A row that ticks, with a › that opens it in full.
struct XPForecastPickRow: View {
    /// The iPhone's row, and the closer one of iPad's list.
    struct Measures {
        var height: CGFloat = 62, box: CGFloat = 42, title: CGFloat = 23, meta: CGFloat = 16, line: CGFloat = 2, border: CGFloat = 2
        /// The estimate stands on the title's line, so that the line under it has the whole width.
        var isTight = false
        static func pane(width: CGFloat) -> Measures {
            Measures(height: 46, box: 38, title: 20, meta: 15, line: 0, border: 1, isTight: width < 380)
        }
    }

    let store: XPForecastPhoneStore
    let plan: PlanPlace
    let pick: XPForecastPick
    var measures = Measures()

    var body: some View {
        let picked = store.isPicked(pick.page)
        let complete = pick.estimate?.coverage.isComplete ?? false
        HStack(spacing: 0) {
            Button { store.togglePick(pick.page) } label: {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 5).fill(picked ? IronroadStyle.figure : Color(hex: 0x1B160E))
                        RoundedRectangle(cornerRadius: 5).strokeBorder(picked ? IronroadStyle.figure : Color(hex: 0x55524A), lineWidth: 2)
                        if picked {
                            XPForecastTick(size: 13).foregroundStyle(IronroadStyle.background)
                        }
                    }
                    .frame(width: 26, height: 26)
                    XPForecastPickIcon(topSkill: pick.estimate?.topSkill, box: measures.box)
                    VStack(alignment: .leading, spacing: measures.line) {
                        HStack(spacing: 4) {
                            Text(pick.title).font(IronroadStyle.font(.body, size: measures.title)).foregroundStyle(IronroadStyle.cream).lineLimit(1)
                            if measures.isTight {
                                Spacer(minLength: 0)
                                estimate
                            }
                        }
                        HStack(spacing: 6) {
                            Text(pick.meta).font(IronroadStyle.font(.body, size: measures.meta))
                                .foregroundStyle(complete || pick.estimate == nil ? IronroadStyle.muted : IronroadStyle.lagging)
                                .lineLimit(1)
                            if pick.isFromHevy { HevyMark(size: 30, isTag: true) }
                        }
                        RoutineUpdateMark(isNew: pick.isNew, isNewer: pick.isNewer, size: measures.meta)
                    }
                    .padding(.vertical, pick.isNew || pick.isNewer ? 6 : 0)
                    if !measures.isTight {
                        Spacer(minLength: 4)
                        estimate
                    }
                }
                .padding(.horizontal, 10)
                .padding(.trailing, pick.hasDetail ? 0 : 4)
                .frame(minHeight: measures.height)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("phone.forecast.picker.\(pick.id)")
            if pick.hasDetail {
                Button { plan.routinePage = pick.page } label: {
                    PhoneLinkChevron().foregroundStyle(IronroadStyle.header)
                        .frame(width: 44)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .overlay(alignment: .leading) { Rectangle().fill(IronroadStyle.frame).frame(width: 1) }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.forecast.picker.\(pick.detailID)")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(picked ? Color(hex: 0x3A2F1A) : IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(picked ? IronroadStyle.figure : Color(hex: 0x4A3D2A), lineWidth: measures.border) }
    }

    @ViewBuilder
    private var estimate: some View {
        if let estimate = pick.estimate {
            IronroadStyle.numberText(estimate.coverage.estimatedExerciseCount == 0 ? "?" : XPForecastText.estimate(estimate.xp), size: 16).foregroundStyle(IronroadStyle.levelUp)
        }
    }
}
