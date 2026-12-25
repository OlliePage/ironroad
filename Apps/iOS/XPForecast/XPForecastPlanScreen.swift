import IronroadCore
import SwiftUI

/// "Plan your week": the week strip, the chosen day, and Add to day or Add
/// another. Any day from today on can be planned; past days cannot.
struct XPForecastPlanScreen: View {
    @Bindable var store: XPForecastPhoneStore
    let initialDay: Date
    @State private var pickerDay: PickerDay?
    /// What the picker could not add, told once it has gone.
    @State private var notAdded: String?
    @State private var showsReveal = false
    @State private var detailPlanID: String?
    @State private var hasOpened = false
    @Environment(\.dismiss) private var dismiss

    private struct PickerDay: Identifiable {
        let start: Date
        var id: Date { start }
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
            hasOpened = true
            // A week that is over cannot be planned, so this week opens instead.
            let offset = store.calendar.weekOffset(of: initialDay, from: store.today)
            let day = offset < 0 ? store.today : initialDay
            if max(0, offset) != store.weekOffset || store.week == nil {
                await store.showWeek(offset: max(0, offset), selecting: day)
            } else {
                store.selectedDay = day
            }
        }
        .sheet(item: $pickerDay, onDismiss: tellWhatWasNotAdded) { day in
            XPForecastRoutinePicker(store: store, day: day.start) {
                notAdded = $0
                pickerDay = nil
            }
                // The sheet is outside the shell panel, so its pushed routine
                // needs its own back button.
                .environment(\.isPhoneShellOverlay, false)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .fullScreenCover(isPresented: $showsReveal) {
            if let week = store.week {
                XPForecastRevealScreen(payload: week, calendar: store.calendar) {
                    store.hasSeenReveal = true
                    showsReveal = false
                    dismiss()
                }
            } else {
                XPForecastPrimaryButton(title: "Continue") {
                    showsReveal = false
                    dismiss()
                }
                .padding(20)
            }
        }
        .navigationDestination(item: $detailPlanID) { planID in
            if let session = store.week?.sessions.first(where: { $0.planID == planID }) {
                XPForecastSessionScreen(store: store, session: session)
                    .phoneShellNavigationDepth(PhoneShellNavigationDepth.secondPush)
            }
        }
        // A session the week no longer holds would leave its screen blank.
        .onChange(of: store.week?.asOf) {
            let planned = store.week?.sessions.map(\.planID) ?? []
            if let shown = detailPlanID, !planned.contains(shown) { detailPlanID = nil }
        }
    }

    private func tellWhatWasNotAdded() {
        if let notAdded { store.actionMessage = notAdded }
        notAdded = nil
    }

    @ViewBuilder
    private func day(_ tile: XPForecastWeekModel.Tile) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(store.calendar.dayTitle(tile.day).uppercased())
                .font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.figure)
                .lineLimit(1)
            Spacer(minLength: 4)
            if tile.sessions.isEmpty && tile.actual == nil {
                Text(tile.canPlan ? "NOTHING PLANNED" : "REST DAY")
                    .font(IronroadStyle.font(.body, size: 13)).tracking(1.6).foregroundStyle(IronroadStyle.muted)
            } else if tile.state == .done {
                XPForecastEarnedBadge(xp: tile.xp)
            } else if tile.actual != nil || tile.sessions.contains(where: { $0.coverage.estimatedExerciseCount > 0 }) {
                XPForecastEstimateBadge(xp: tile.xp)
            }
        }

        if tile.state == .done, let actual = tile.actual {
            XPForecastStateView(title: actual.titles.joined(separator: " · "),
                                message: "Done. This day shows what was earned.")
        } else if tile.sessions.isEmpty {
            emptyDay(tile)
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
        Button { pickerDay = PickerDay(start: tile.day.start) } label: {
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

    private func emptyDay(_ tile: XPForecastWeekModel.Tile) -> some View {
        VStack(spacing: 14) {
            SkillIcon(skill: .flexibility)
                .frame(width: 40, height: 40)
                .opacity(0.6)
                .frame(width: 72, height: 72)
                .background(IronroadStyle.well, in: Circle())
                .overlay { Circle().stroke(IronroadStyle.frame, lineWidth: 2) }
            Text(tile.canPlan ? "A rest day, for now" : "A rest day")
                .font(IronroadStyle.gameFont(size: 20)).foregroundStyle(Color(hex: 0xC9BFA0))
            if tile.canPlan {
                XPForecastPrimaryButton(title: "Add to day", systemImage: "plus") {
                    pickerDay = PickerDay(start: tile.day.start)
                }
                .accessibilityIdentifier("phone.forecast.plan.add")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 26)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity)
        .background(Color(hex: 0x1B160E), in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10).strokeBorder(Color(hex: 0x55524A), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
        }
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
                    Text(meta(session))
                        .font(IronroadStyle.font(.body, size: 16))
                        .foregroundStyle(session.coverage.isComplete ? IronroadStyle.muted : IronroadStyle.lagging)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                XPForecastSessionEstimate(session: session, size: 15)
            }
            if let top = topSkillProgress(session) {
                HStack(spacing: 6) {
                    Text(top.name).font(IronroadStyle.font(.body, size: 16)).foregroundStyle(IronroadStyle.cream)
                    Spacer(minLength: 2)
                    Text("to \(top.nextLevel)").font(IronroadStyle.font(.body, size: 15)).foregroundStyle(IronroadStyle.muted)
                }
                XPForecastProgressBar(earned: top.from, planned: max(0, top.to - top.from))
            }
            HStack(spacing: 14) {
                Button { detailPlanID = session.planID } label: {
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
            if let plan = store.plan(id: session.planID), plan.kind == .pastSession, let date = plan.sourceDate {
                Text(XPForecastText.repeatsSession(from: date, calendar: store.calendar))
                    .font(IronroadStyle.font(.body, size: 15)).foregroundStyle(IronroadStyle.muted)
                    .accessibilityIdentifier("phone.forecast.plan.repeats")
            } else if let plan = store.plan(id: session.planID), plan.source != .current {
                HStack(spacing: 10) {
                    Text(plan.source == .deleted ? "This routine was deleted; the saved copy still counts."
                                                  : "This routine has changed since you planned it.")
                        .font(IronroadStyle.font(.body, size: 15)).foregroundStyle(IronroadStyle.lagging)
                    if plan.source == .newerAvailable, tile.canPlan {
                        Spacer(minLength: 0)
                        Button { Task { await store.refreshSource(planID: session.planID) } } label: {
                            Text("Update").font(IronroadStyle.gameFont(size: 14)).foregroundStyle(IronroadStyle.figure)
                                .padding(.horizontal, 12).frame(minHeight: 40).contentShape(Rectangle())
                                .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(IronroadStyle.phoneBronze, lineWidth: 1) }
                        }
                        .buttonStyle(.plain)
                        .disabled(store.isUpdating(planID: session.planID))
                        .accessibilityIdentifier("phone.forecast.plan.update")
                    }
                }
            }
        }
        .padding(10)
        .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8).strokeBorder(session.raisesPower ? IronroadStyle.figure : Color(hex: 0x4A3D2A), lineWidth: 2)
        }
    }

    private func meta(_ session: XPForecastSessionPayload) -> String {
        let count = session.coverage.exerciseCount
        var parts = ["\(count) exercise\(count == 1 ? "" : "s")"]
        if !session.coverage.isComplete {
            parts.append(session.coverage.estimatedExerciseCount == 0 ? "not estimated"
                         : "\(session.coverage.notEstimatedExerciseCount) not estimated")
        }
        return parts.joined(separator: " · ")
    }

    /// The top skill's bar: progress through its level now, and after the
    /// session ("13% › 69% to 34").
    private func topSkillProgress(_ session: XPForecastSessionPayload) -> (name: String, from: Double, to: Double, nextLevel: Int)? {
        guard let skill = Skill(forecastRaw: session.topSkill),
              let next = session.nextLevels.first(where: { $0.skill == skill.rawValue }),
              let gained = session.skills.first(where: { $0.skill == skill.rawValue })?.xp else { return nil }
        let levelSpan = Double(LevelCurve.xp(forLevel: next.level) - LevelCurve.xp(forLevel: max(1, next.level - 1)))
        guard levelSpan > 0 else { return nil }
        let after = 1 - next.xpRemaining / levelSpan
        let before = session.levelUps.contains { $0.skill == skill.rawValue } ? 0 : max(0, after - gained / levelSpan)
        return (skill.displayName, before, after, next.level)
    }

    private var footer: some View {
        VStack(spacing: 10) {
            if let week = store.week {
                NavigationLink {
                    XPForecastCompareScreen(payload: week, calendar: store.calendar)
                        .phoneShellNavigationDepth(PhoneShellNavigationDepth.secondPush)
                } label: {
                    HStack(spacing: 10) {
                        Image("EquipmentWeapon").resizable().interpolation(.none).scaledToFit().frame(width: 24, height: 30)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(store.weekOffset == 0 ? "THIS WEEK" : "THAT WEEK")
                                .font(IronroadStyle.font(.body, size: 13)).tracking(1.6).foregroundStyle(IronroadStyle.muted)
                            HStack(spacing: 4) {
                                Text("Power \(week.powerBeforePlan) ›").font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.cream)
                                Text("\(week.plan.end.power)").font(IronroadStyle.gameFont(size: 18))
                                    .foregroundStyle(week.plan.end.power > week.powerBeforePlan ? IronroadStyle.progress : IronroadStyle.cream)
                            }
                        }
                        Spacer(minLength: 4)
                        XPForecastEstimate(xp: week.plannedXP)
                        if week.plannedXP != nil { XPForecastKinetics(text: "+\(week.plannedKinetics)", size: 16) }
                        PhoneLinkChevron().foregroundStyle(IronroadStyle.header)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
                    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: 0x4A3D2A), lineWidth: 2) }
                }
                .buttonStyle(.plain)
                .phoneLinkIndicatorHidden()
                .accessibilityIdentifier("phone.forecast.plan.compare")
            }
            XPForecastSecondaryButton(title: "Save") {
                if store.hasSeenReveal || store.plans.isEmpty { dismiss() } else { showsReveal = true }
            }
            .accessibilityIdentifier("phone.forecast.plan.save")
        }
    }
}

/// "Your routines" for one day: the routines in their folders, then the
/// past sessions that can be planned again, a running tally of what the
/// ticked ones add, search and refresh, then Add.
struct XPForecastRoutinePicker: View {
    @Bindable var store: XPForecastPhoneStore
    let day: Date
    /// Closes the picker, with what to say if something was not added.
    let close: (String?) -> Void
    @State private var search = ""
    @State private var detailRoutineID: String?
    @State private var detailPastSessionID: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                header
                tally
                searchRow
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
            .navigationDestination(item: $detailRoutineID) { id in
                XPForecastRoutineScreen(store: store, routineID: id, day: day) {
                    store.pickedRoutineIDs.insert(id)
                    detailRoutineID = nil
                }
            }
            .navigationDestination(item: $detailPastSessionID) { id in
                XPForecastRoutineScreen(store: store, routineID: nil, pastSessionID: id, day: day) {
                    store.pickedPastSessionIDs.insert(id)
                    detailPastSessionID = nil
                }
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
                Text("ADD TO \(store.calendar.dayTitle(store.calendar.day(containing: day)).uppercased())")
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

    private var tally: some View {
        let estimate = store.pickedEstimate(for: day)
        return HStack(spacing: 12) {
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
        .padding(.horizontal, 14)
    }

    private var searchRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(IronroadStyle.header)
                TextField(store.pastSessions == nil ? "Search routines" : "Search routines and past sessions", text: $search)
                    .font(IronroadStyle.font(.body, size: 20))
                    .foregroundStyle(IronroadStyle.cream)
                    .textInputAutocapitalization(.never)
                    .accessibilityIdentifier("phone.forecast.picker.search")
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 40)
            .background(Color(hex: 0x1B160E), in: RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).stroke(Color(hex: 0x4A3D2A), lineWidth: 1) }
            Button { Task { await store.loadLibrary(for: day, refresh: true) } } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .heavy))
                    if let fetchedAt = store.library?.fetchedAt {
                        Text(fetchedAt.formatted(date: .omitted, time: .shortened)).font(IronroadStyle.font(.label, size: 15))
                    }
                }
                .foregroundStyle(IronroadStyle.muted)
                .padding(.horizontal, 10)
                .frame(minHeight: 40)
                .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).stroke(Color(hex: 0x4A3D2A), lineWidth: 1) }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("phone.forecast.picker.refresh")
        }
        .padding(.horizontal, 14)
    }

    @ViewBuilder
    private var content: some View {
        if let library = store.library {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let problem = library.problem {
                        XPForecastStateView(title: library.fetchedAt == nil ? "ROUTINES UNAVAILABLE" : "SHOWING THE LAST COPY",
                                            message: XPForecastText.problem(problem))
                    }
                    if library.fetchedAt != nil && library.isEmpty {
                        XPForecastStateView(title: "NO ROUTINES YET",
                                            message: "Save a routine in your workout app and refresh to see it here.")
                    }
                    ForEach(Array(library.folders.enumerated()), id: \.offset) { _, folder in
                        let routines = folder.routines.filter {
                            search.isEmpty || $0.title.localizedCaseInsensitiveContains(search)
                        }
                        if !routines.isEmpty {
                            let key = XPForecastFolderFolding.key(forFolderID: folder.folderID)
                            let open = store.folderFolding.showsRoutines(forKey: key, searching: !search.isEmpty)
                            VStack(alignment: .leading, spacing: 6) {
                                folderHeading(folder, key: key, open: open)
                                if open {
                                    ForEach(routines) { routine in row(routine) }
                                }
                            }
                        }
                    }
                    pastSessionsGroup
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
            }
        } else if let message = store.libraryLoad.failureMessage {
            XPForecastStateView(title: "ROUTINES UNAVAILABLE", message: message,
                                retry: { Task { await store.loadLibrary(for: day, refresh: true) } })
                .padding(.horizontal, 14)
            Spacer()
        } else {
            XPForecastStateView(title: "READING YOUR ROUTINES...", message: "This can take a moment the first time.",
                                showsProgress: true)
                .padding(.horizontal, 14)
            Spacer()
        }
    }

    private func folderHeading(_ folder: XPForecastRoutineFolderPayload, key: String, open: Bool) -> some View {
        heading(title: folder.title, key: key, open: open,
                summary: XPForecastFolderFolding.summary(routineCount: folder.routines.count,
                                                         tickedCount: folder.routines.filter { store.pickedRoutineIDs.contains($0.id) }.count),
                ticked: folder.routines.contains { store.pickedRoutineIDs.contains($0.id) })
    }

    /// "Past sessions", below the folders: the latest of each session from
    /// the last 90 days, found by the same search and folded like a folder,
    /// under the same folder glyph (no new system symbol; pixel art pending).
    /// Left out entirely when the server does not offer past sessions.
    @ViewBuilder
    private var pastSessionsGroup: some View {
        if let past = store.pastSessions {
            let matches = past.sessions.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }
            if !matches.isEmpty || search.isEmpty {
                let key = XPForecastFolderFolding.pastSessionsKey
                let open = store.folderFolding.showsRoutines(forKey: key, searching: !search.isEmpty)
                let ticked = past.sessions.filter { store.pickedPastSessionIDs.contains($0.id) }.count
                VStack(alignment: .leading, spacing: 6) {
                    heading(title: "Past sessions", key: key, open: open,
                            summary: XPForecastFolderFolding.summary(sessionCount: past.sessions.count, tickedCount: ticked),
                            ticked: ticked > 0)
                    if past.sessions.isEmpty {
                        Text("No past sessions in the last \(past.days) days")
                            .font(IronroadStyle.font(.body, size: 17)).foregroundStyle(IronroadStyle.muted)
                            .padding(.vertical, 6)
                            .accessibilityIdentifier("phone.forecast.picker.past.empty")
                    } else if open {
                        ForEach(matches) { session in pastRow(session) }
                    }
                }
            }
        }
    }

    private func heading(title: String, key: String, open: Bool, summary: String, ticked: Bool) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.18)) { store.toggleFolder(key) }
        } label: {
            HStack(spacing: 8) {
                PhoneLinkChevron().foregroundStyle(IronroadStyle.header)
                    .rotationEffect(.degrees(open ? 90 : 0))
                    .frame(width: 14)
                Image(systemName: "folder").font(.system(size: 13)).foregroundStyle(Color(hex: 0xC8A060))
                Text(title).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.cream).lineLimit(1)
                Spacer(minLength: 4)
                Text(summary)
                    .font(IronroadStyle.font(.body, size: 16))
                    .foregroundStyle(ticked ? IronroadStyle.figure : IronroadStyle.muted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("phone.forecast.picker.folder.\(key)")
    }

    private func row(_ routine: XPForecastRoutineSummaryPayload) -> some View {
        pickRow(id: "routine.\(routine.id)", detailID: "detail.\(routine.id)", title: routine.title, meta: meta(routine),
                estimate: routine.estimate, picked: store.pickedRoutineIDs.contains(routine.id),
                toggle: {
                    if store.pickedRoutineIDs.contains(routine.id) { store.pickedRoutineIDs.remove(routine.id) }
                    else { store.pickedRoutineIDs.insert(routine.id) }
                },
                detail: { detailRoutineID = routine.id })
    }

    /// A past session ticks like a routine. Its › opens a past workout in
    /// full; a Health activity has nothing more to show, so it has none.
    private func pastRow(_ session: XPForecastPastSessionPayload) -> some View {
        pickRow(id: "past.\(session.id)", detailID: "past-detail.\(session.id)", title: session.title,
                meta: XPForecastText.pastSessionMeta(session, calendar: store.calendar),
                estimate: session.estimate, picked: store.pickedPastSessionIDs.contains(session.id),
                toggle: { store.togglePastSession(session.id) },
                detail: session.source == .workout ? { detailPastSessionID = session.id } : nil)
    }

    private func pickRow(id: String, detailID: String, title: String, meta: String, estimate: XPForecastRoutineEstimatePayload?,
                         picked: Bool, toggle: @escaping () -> Void, detail: (() -> Void)?) -> some View {
        let complete = estimate?.coverage.isComplete ?? false
        return HStack(spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 5).fill(picked ? IronroadStyle.figure : Color(hex: 0x1B160E))
                        RoundedRectangle(cornerRadius: 5).strokeBorder(picked ? IronroadStyle.figure : Color(hex: 0x55524A), lineWidth: 2)
                        if picked {
                            XPForecastTick(size: 13).foregroundStyle(IronroadStyle.background)
                        }
                    }
                    .frame(width: 26, height: 26)
                    Group {
                        if let skill = Skill(forecastRaw: estimate?.topSkill) {
                            SkillIcon(skill: skill).frame(width: 34, height: 34)
                        } else {
                            Image(systemName: "list.bullet").foregroundStyle(IronroadStyle.muted)
                        }
                    }
                    .frame(width: 42, height: 42)
                    .background(Color(hex: 0x1B160E))
                    .overlay { Rectangle().stroke(Color(hex: 0x4A3D2A), lineWidth: 1) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(IronroadStyle.font(.body, size: 23)).foregroundStyle(IronroadStyle.cream).lineLimit(1)
                        Text(meta).font(IronroadStyle.font(.body, size: 16))
                            .foregroundStyle(complete || estimate == nil ? IronroadStyle.muted : IronroadStyle.lagging)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if let estimate {
                        IronroadStyle.numberText(estimate.coverage.estimatedExerciseCount == 0 ? "?" : XPForecastText.estimate(estimate.xp), size: 16).foregroundStyle(IronroadStyle.levelUp)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.trailing, detail == nil ? 4 : 0)
                .frame(minHeight: 62)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("phone.forecast.picker.\(id)")
            if let detail {
                Button(action: detail) {
                    PhoneLinkChevron().foregroundStyle(IronroadStyle.header)
                        .frame(width: 44)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .overlay(alignment: .leading) { Rectangle().fill(IronroadStyle.frame).frame(width: 1) }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.forecast.picker.\(detailID)")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(picked ? Color(hex: 0x3A2F1A) : IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(picked ? IronroadStyle.figure : Color(hex: 0x4A3D2A), lineWidth: 2) }
    }

    private func meta(_ routine: XPForecastRoutineSummaryPayload) -> String {
        var parts = ["\(routine.exerciseCount) exercise\(routine.exerciseCount == 1 ? "" : "s")"]
        if let coverage = routine.estimate?.coverage, !coverage.isComplete {
            parts.append(coverage.estimatedExerciseCount == 0 ? "not estimated" : "\(coverage.notEstimatedExerciseCount) not estimated")
        }
        return parts.joined(separator: " · ")
    }
}
