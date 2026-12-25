import IronroadCore
import SwiftUI

/// A planned session and its XP: the total, Kinetics, the level each skill
/// reaches with a small "+n" for levels gained and "43 in 2 workouts" for the
/// next, Power, and each exercise's XP.
struct XPForecastSessionScreen: View {
    @Bindable var store: XPForecastPhoneStore
    /// The session the page was opened for. The link behind it goes on to the
    /// next one once this is done, and must not take the page along.
    @State private var opened: XPForecastSessionPayload

    init(store: XPForecastPhoneStore, session: XPForecastSessionPayload) {
        self.store = store
        _opened = State(initialValue: session)
    }

    /// As last read, so a change to its sets moves these figures.
    private var session: XPForecastSessionPayload { store.session(planID: opened.planID) ?? opened }

    var body: some View {
        XPForecastScreen(title: session.title, subtitle: dateLine, identifier: "phone.forecast.session") {
            // Once a change to it was saved, what the page opened with is out
            // of date, and stays so for as long as it cannot be read again.
            let unread = store.holds(planID: opened.planID) ? nil : store.unread
            if let unread, let failure = unread.load.failureMessage {
                XPForecastStateView(title: "FORECAST UNAVAILABLE", message: failure, retry: { Task { await unread.retry() } })
            } else if unread != nil || store.isUpdating(planID: opened.planID) {
                XPForecastStateView(title: "WORKING IT OUT...", message: "Reading your plan.", showsProgress: true)
            } else {
                figures
            }
        }
    }

    @ViewBuilder
    private var figures: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            XPForecastSessionEstimate(session: session, size: 30)
            if session.coverage.estimatedExerciseCount > 0 {
                Text("XP ·").font(IronroadStyle.font(.label, size: 16)).foregroundStyle(IronroadStyle.muted)
                XPForecastKinetics(text: "+\(session.kineticsForged)", size: 22)
            }
            Spacer(minLength: 0)
        }
        let notice = XPForecastGapNotice(coverage: session.coverage, exercises: session.exercises)
        if !notice.isEmpty {
            XPForecastGapNoticeView(notice: notice) { exerciseID in
                XPForecastSetScreen(store: store, session: session, exerciseID: exerciseID)
                    .phoneShellNavigationDepth(PhoneShellNavigationDepth.thirdPush)
            }
        }

        XPForecastHeading(title: "LEVEL UPS", detail: session.levelUps.isEmpty ? "NONE THIS TIME" : nil)
        if session.levelUps.isEmpty {
            Text("No level-ups this time, but every skill below moves closer.")
                .font(IronroadStyle.font(.body, size: 17)).foregroundStyle(IronroadStyle.muted)
        }
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6),
                            GridItem(.flexible(), spacing: 6)], spacing: 6) {
            ForEach(tiles, id: \.skill) { tile in
                XPForecastLevelTile(skill: tile.skill, level: tile.level, gained: tile.gained, next: tile.next)
            }
        }

        HStack(spacing: 8) {
            Image("EquipmentWeapon").resizable().interpolation(.none).scaledToFit().frame(width: 22, height: 28)
            Text("Power \(session.powerAfter)").font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure)
            Spacer(minLength: 0)
            if session.powerAfter > session.powerBefore {
                Text("\(session.powerBefore) ›").font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.muted)
                Text("\(session.powerAfter)").font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.progress)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 48)
        .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: 0x4A3D2A), lineWidth: 2) }

        if !session.exercises.isEmpty || !session.activities.isEmpty {
            XPForecastHeading(title: "EXERCISES", detail: "XP")
            VStack(spacing: 0) {
                ForEach(session.exercises, id: \.exerciseID) { exercise in
                    NavigationLink {
                        XPForecastSetScreen(store: store, session: session, exerciseID: exercise.exerciseID)
                            .phoneShellNavigationDepth(PhoneShellNavigationDepth.thirdPush)
                    } label: {
                        exerciseRow(title: exercise.title, detail: detail(exercise), xp: exercise.xp, link: true,
                                    noWeight: exercise.unweightedSetCount == exercise.sets.count && !exercise.sets.isEmpty)
                    }
                    .buttonStyle(.plain)
                    .phoneLinkIndicatorHidden()
                    .accessibilityIdentifier("phone.forecast.session.exercise.\(exercise.exerciseID)")
                    Divider().overlay(IronroadStyle.frame)
                }
                ForEach(Array(session.activities.enumerated()), id: \.offset) { _, activity in
                    exerciseRow(title: activity.title, detail: "Cardio", xp: activity.xp, link: false, noWeight: false)
                    Divider().overlay(IronroadStyle.frame)
                }
            }
            .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: 0x4A3D2A), lineWidth: 2) }
        }

        if !session.assumptions.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(session.assumptions, id: \.self) { line in
                    Text(line).font(IronroadStyle.font(.body, size: 15)).foregroundStyle(IronroadStyle.subdued)
                }
            }
        }
    }

    private var dateLine: String {
        let day = store.calendar.day(containing: session.plannedAt)
        let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
                      "November", "December"]
        return "\(store.calendar.dayTitle(day)) \(months[day.month - 1])"
    }

    private struct Tile {
        let skill: Skill
        let level: Int
        let gained: Int
        let next: String?
    }

    /// Skills this session levels first, then the others it feeds.
    private var tiles: [Tile] {
        let gained = Dictionary(uniqueKeysWithValues: session.levelUps.map { ($0.skill, $0) })
        let fed = session.skills.sorted { $0.xp > $1.xp }.compactMap { Skill(rawValue: $0.skill) }
        let ordered = fed.sorted { (gained[$0.rawValue] != nil ? 0 : 1) < (gained[$1.rawValue] != nil ? 0 : 1) }
        return ordered.prefix(6).map { skill in
            let next = session.nextLevels.first { $0.skill == skill.rawValue }
            let up = gained[skill.rawValue]
            return Tile(skill: skill, level: up?.to ?? max(1, (next?.level ?? 2) - 1), gained: up.map { $0.to - $0.from } ?? 0,
                        next: next.flatMap(XPForecastText.nextLevel))
        }
    }

    private func detail(_ exercise: XPForecastExercisePayload) -> String {
        let summary = XPForecastText.summary(exercise.sets)
        guard let missing = exercise.unweightedSetCount, missing > 0, missing < exercise.sets.count else { return summary }
        return "\(summary) · \(missing) with no weight yet"
    }

    private func exerciseRow(title: String, detail: String, xp: Double, link: Bool, noWeight: Bool) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(IronroadStyle.font(.body, size: 20)).foregroundStyle(IronroadStyle.cream).lineLimit(1)
                Text(detail).font(IronroadStyle.font(.body, size: 16)).foregroundStyle(IronroadStyle.muted).lineLimit(1)
            }
            Spacer(minLength: 4)
            if noWeight {
                Text("No weight yet").font(IronroadStyle.font(.body, size: 16)).foregroundStyle(IronroadStyle.lagging)
            } else {
                IronroadStyle.numberText(XPForecastText.whole(xp), size: 17).foregroundStyle(IronroadStyle.levelUp)
            }
            if link {
                PhoneLinkChevron().foregroundStyle(IronroadStyle.header)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }
}

/// One exercise, set by set, for this plan only: change a set's weight,
/// reps or type and see what it does to the XP, add a set, or Reset. The
/// what-ifs are worked out on the phone by `WorkoutScoring.calculate` from
/// the forecast's scoring context, so they match the forecast exactly.
struct XPForecastSetScreen: View {
    @Bindable var store: XPForecastPhoneStore
    let session: XPForecastSessionPayload
    let exerciseID: String
    @State private var edit: XPForecastSetEdit?
    /// The account the sets were opened in. Switching to another closes the page.
    @State private var owner: XPForecastPhoneStore.Connection?
    @State private var selected: Int?
    @State private var editingWeight = true
    @Environment(\.scenePhase) private var scenePhase

    /// As last read. The link that opened the page may be gone by then, with
    /// the notice that this exercise has no weight yet.
    private var current: XPForecastSessionPayload { store.session(planID: session.planID) ?? session }
    private var context: XPForecastScoringContextPayload? { current.whatIfContext }
    private var exercise: XPForecastExercisePayload? { current.exercises.first { $0.exerciseID == exerciseID } }
    private var opening: (sets: [XPForecastScoringContextPayload.SetInput], routine: [XPForecastScoringContextPayload.SetInput])? {
        exercise.map { exercise in
            XPForecastSetEdit.opening(exercise, lastRead: context?.exercises.first { $0.id == exerciseID }?.sets ?? [],
                                      changes: store.changesNotWorkedOut(planID: session.planID))
        }
    }
    private var sets: [XPForecastScoringContextPayload.SetInput] { edit?.sets ?? [] }
    /// A bodyweight exercise has no weight of the plan's to change.
    private var editsWeight: Bool { editingWeight && exercise?.usesBodyMass != true }

    var body: some View {
        XPForecastScreen(title: current.title, identifier: "phone.forecast.sets") {
            if let exercise, let context {
                let scored = score(sets)
                let planned = score(edit?.opened ?? [])
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(exercise.title).font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.cream)
                        Spacer(minLength: 4)
                        IronroadStyle.numberText(XPForecastText.whole(scored.exercise), size: 22)
                            .foregroundStyle(IronroadStyle.levelUp)
                            .accessibilityIdentifier("phone.forecast.sets.xp")
                    }
                    HStack {
                        if let best = context.bestEstimate(exerciseID: exerciseID) {
                            Text("Best estimate \(XPForecastText.number((best * 10).rounded() / 10)) kg")
                                .font(IronroadStyle.font(.body, size: 16)).foregroundStyle(IronroadStyle.muted)
                        }
                        Spacer(minLength: 4)
                        delta(scored.exercise - planned.exercise)
                    }
                    Text("YOUR PLAN ONLY").font(IronroadStyle.font(.label, size: 13)).tracking(1.6).foregroundStyle(IronroadStyle.subdued)
                }

                header
                ForEach(Array(sets.enumerated()), id: \.offset) { index, set in
                    row(index, set, xp: scored.sets.indices.contains(index) ? scored.sets[index] : 0,
                        plannedXP: planned.sets.indices.contains(index) ? planned.sets[index] : 0, previous: previous(index))
                    if selected == index { editor(index) }
                }

                Button { addSet() } label: {
                    IronroadStyle.numberText("+ Add set  (\(addSetDelta(current: scored.exercise)) XP)", size: 15).foregroundStyle(IronroadStyle.figure)
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                        .overlay {
                            RoundedRectangle(cornerRadius: 8).strokeBorder(IronroadStyle.phoneBronze, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.forecast.sets.add")

                Button {
                    edit?.reset()
                    selected = nil
                } label: {
                    Text("Reset").frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }
                .font(IronroadStyle.gameFont(size: 15))
                .foregroundStyle(IronroadStyle.muted)
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.forecast.sets.reset")
            } else {
                XPForecastStateView(title: "NOT ESTIMATED", message: current.whatIfEmptyMessage)
            }
        }
        .onAppear {
            if edit == nil, let exercise, let opening {
                owner = store.connection
                edit = XPForecastSetEdit(exercise, sets: opening.sets, routine: opening.routine)
                // A set with no weight yet opens its empty weight field first; nothing is pre-filled.
                if !exercise.usesBodyMass, let empty = opening.sets.firstIndex(where: { $0.weightKilograms <= 0 }) {
                    selected = empty
                    editingWeight = true
                }
            }
        }
        // The last visit's change is saved by now, or the plan has been read again.
        .onChange(of: opening?.sets) { readAgain() }
        .onChange(of: exercise) { readAgain() }
        // The phone may be put away with the page open, and the app ended there.
        .onChange(of: scenePhase) { if scenePhase == .background { save() } }
        .onDisappear { save() }
    }

    private func readAgain() {
        edit = edit?.readAgain(exercise, sets: opening?.sets ?? [], routine: opening?.routine)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text("SET").frame(width: 34, alignment: .leading)
            Text("PREVIOUS").frame(maxWidth: .infinity, alignment: .leading)
            Text("KG").frame(width: 54)
            Text("REPS").frame(width: 44)
            Text("XP").frame(width: 70, alignment: .trailing)
        }
        .font(IronroadStyle.font(.label, size: 13)).tracking(1.2).foregroundStyle(IronroadStyle.muted)
    }

    private func row(_ index: Int, _ set: XPForecastScoringContextPayload.SetInput, xp: Double, plannedXP: Double,
                     previous: String) -> some View {
        HStack(spacing: 6) {
            Text(badge(index)).font(IronroadStyle.gameFont(size: 14)).foregroundStyle(badgeInk(set.kind))
                .frame(width: 28, height: 24).background(badgeFill(set.kind), in: RoundedRectangle(cornerRadius: 4))
                .frame(width: 34, alignment: .leading)
            Text(previous).font(IronroadStyle.font(.body, size: 16)).foregroundStyle(IronroadStyle.muted)
                .frame(maxWidth: .infinity, alignment: .leading).lineLimit(1)
            field(exercise?.usesBodyMass == true ? "BW" : (set.weightKilograms > 0 ? XPForecastText.number(set.weightKilograms) : "— kg"),
                  active: selected == index && editsWeight) {
                selected = index
                editingWeight = true
            }
            .frame(width: 54)
            .accessibilityIdentifier("phone.forecast.sets.kg.\(index)")
            field(XPForecastText.number(set.repetitions), active: selected == index && !editsWeight) {
                selected = index
                editingWeight = false
            }
            .frame(width: 44)
            .accessibilityIdentifier("phone.forecast.sets.reps.\(index)")
            VStack(alignment: .trailing, spacing: 0) {
                IronroadStyle.numberText(XPForecastText.whole(xp), size: 15).foregroundStyle(IronroadStyle.levelUp)
                if abs(xp - plannedXP) >= 0.5 {
                    IronroadStyle.numberText("(\(signed(xp - plannedXP)))", size: 13).foregroundStyle(ink(xp - plannedXP))
                }
            }
            .frame(width: 70, alignment: .trailing)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 4)
        .background(selected == index ? IronroadStyle.phoneRail : Color.clear, in: RoundedRectangle(cornerRadius: 6))
    }

    private func field(_ text: String, active: Bool, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(text).font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.cream)
                .frame(maxWidth: .infinity, minHeight: 34).contentShape(Rectangle())
                .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(active ? IronroadStyle.figure : IronroadStyle.frame, lineWidth: 1) }
        }
        .buttonStyle(.plain)
    }

    private func editor(_ index: Int) -> some View {
        let step = editsWeight ? 2.5 : 1
        let less = change(index) { set in
            editsWeight ? .init(weightKilograms: max(0, set.weightKilograms - step), repetitions: set.repetitions, kind: set.kind)
                          : .init(weightKilograms: set.weightKilograms, repetitions: max(1, set.repetitions - step), kind: set.kind)
        }
        let more = change(index) { set in
            editsWeight ? .init(weightKilograms: set.weightKilograms + step, repetitions: set.repetitions, kind: set.kind)
                          : .init(weightKilograms: set.weightKilograms, repetitions: set.repetitions + step, kind: set.kind)
        }
        let current = score(sets).exercise
        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                stepButton(editsWeight ? "−2.5 kg" : "−1 rep", delta: score(less).exercise - current) { edit?.sets = less }
                    .accessibilityIdentifier("phone.forecast.sets.less")
                VStack(spacing: 0) {
                    Text(editsWeight && sets[index].weightKilograms <= 0
                         ? "—" : XPForecastText.number(editsWeight ? sets[index].weightKilograms : sets[index].repetitions))
                        .font(IronroadStyle.gameFont(size: 24)).foregroundStyle(IronroadStyle.figure)
                    Text(editsWeight ? "KG" : "REPS").font(IronroadStyle.font(.label, size: 13)).foregroundStyle(IronroadStyle.muted)
                }
                .frame(maxWidth: .infinity)
                stepButton(editsWeight ? "+2.5 kg" : "+1 rep", delta: score(more).exercise - current) { edit?.sets = more }
                    .accessibilityIdentifier("phone.forecast.sets.more")
            }
            HStack(spacing: 6) {
                ForEach([("warmup", "Warm-up"), ("normal", "Normal"), ("failure", "Failure"), ("dropset", "Drop")], id: \.0) { kind, label in
                    let changed = change(index) { .init(weightKilograms: $0.weightKilograms, repetitions: $0.repetitions, kind: kind) }
                    let on = sets[index].kind == kind
                    Button { edit?.sets = changed } label: {
                        VStack(spacing: 1) {
                            IronroadStyle.numberText(label, size: 16)
                            IronroadStyle.numberText(on ? "now" : "(\(signed(score(changed).exercise - current)))", size: 13)
                                .foregroundStyle(on ? IronroadStyle.figure : ink(score(changed).exercise - current))
                        }
                        .foregroundStyle(on ? IronroadStyle.figure : IronroadStyle.cream)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(on ? Color(hex: 0x4B3A1C) : IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 6))
                        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(on ? IronroadStyle.figure : IronroadStyle.frame, lineWidth: 1) }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("phone.forecast.sets.kind.\(kind)")
                }
            }
        }
        .padding(10)
        .background(IronroadStyle.phoneRail, in: RoundedRectangle(cornerRadius: 8))
    }

    private func stepButton(_ title: String, delta: Double, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Text(title).font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.cream)
                IronroadStyle.numberText("(\(signed(delta)) XP)", size: 13).foregroundStyle(ink(delta))
            }
            .stepButtonPlate()
        }
        .buttonStyle(.plain)
    }

    // MARK: Scoring

    private func change(_ index: Int, _ transform: (XPForecastScoringContextPayload.SetInput) -> XPForecastScoringContextPayload.SetInput)
        -> [XPForecastScoringContextPayload.SetInput] {
        var copy = sets
        guard copy.indices.contains(index) else { return copy }
        copy[index] = transform(copy[index])
        return copy
    }

    /// This exercise's XP and its sets' XP with `candidate` in place of the
    /// planned sets, everything else in the session unchanged.
    private func score(_ candidate: [XPForecastScoringContextPayload.SetInput]) -> (exercise: Double, sets: [Double]) {
        guard let context else { return (0, []) }
        let exercises = context.exercises.map { exercise in
            exercise.id == exerciseID
                ? XPForecastScoringContextPayload.Exercise(id: exercise.id, attribution: exercise.attribution, sets: candidate)
                : exercise
        }
        guard let result = try? context.creditedXP(exercises: exercises) else { return (0, []) }
        let rows = result.bySet[exerciseID] ?? []
        return (rows.reduce(0, +), rows)
    }

    private var nextSet: XPForecastScoringContextPayload.SetInput {
        sets.last ?? .init(weightKilograms: 20, repetitions: 8, kind: "normal")
    }

    private func addSetDelta(current: Double) -> String {
        let withSet: [XPForecastScoringContextPayload.SetInput] = sets + [nextSet]
        return signed(score(withSet).exercise - current)
    }

    private func addSet() {
        edit?.sets.append(nextSet)
        selected = sets.count - 1
    }

    /// Writes the changes to the plan; the routine is untouched. What could
    /// not be saved is sent again the next time.
    private func save() {
        guard let sent = edit?.sending() else { return }
        let time = BackgroundTime("Saving a set change")
        Task {
            await store.save(sent, planID: session.planID, for: owner) { isSaved in
                if isSaved { edit?.wasSaved(sent) } else { edit?.wasRefused(sent) }
            }
            time.end()
        }
    }

    // MARK: Copy and colours

    private func previous(_ index: Int) -> String {
        guard let sets = exercise?.previous?.sets else { return "new" }
        let working = sets.indices.contains(index) ? sets[index] : nil
        guard let working else { return "–" }
        return working.weightKilograms > 0
            ? "\(XPForecastText.number(working.weightKilograms)) × \(XPForecastText.number(working.repetitions))"
            : "× \(XPForecastText.number(working.repetitions))"
    }

    private func badge(_ index: Int) -> String {
        switch sets[index].kind {
        case "warmup": "W"
        case "failure": "F"
        case "dropset": "D"
        default: "\(sets.prefix(index + 1).filter { $0.kind != "warmup" }.count)"
        }
    }

    private func badgeFill(_ kind: String) -> Color {
        switch kind {
        case "warmup": Color(hex: 0x6E5426)
        case "failure": Color(hex: 0x5C3128)
        case "dropset": Color(hex: 0x2A4A66)
        default: IronroadStyle.frame
        }
    }

    private func badgeInk(_ kind: String) -> Color {
        switch kind {
        case "warmup": IronroadStyle.figure
        case "failure": IronroadStyle.decayText
        case "dropset": Color(hex: 0x9CC8F0)
        default: IronroadStyle.cream
        }
    }

    private func signed(_ value: Double) -> String {
        let rounded = value.rounded()
        if rounded == 0 { return "±0" }
        return (rounded > 0 ? "+" : "−") + XPForecastText.whole(abs(rounded))
    }

    private func ink(_ value: Double) -> Color {
        let rounded = value.rounded()
        return rounded > 0 ? IronroadStyle.progress : (rounded < 0 ? IronroadStyle.decayText : IronroadStyle.muted)
    }

    private func delta(_ value: Double) -> some View {
        IronroadStyle.numberText(abs(value) < 0.5 ? "" : "(\(signed(value)))", size: 16).foregroundStyle(ink(value))
    }
}

/// Keeps the app going for a moment after it was left, until `end`.
@MainActor
private final class BackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    init(_ name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in self?.end() }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

/// The Month view: a calendar month, paging month by month, Done, Planned,
/// Free and Power-up days, the selected day, and the end-of-month card.
struct XPForecastMonthScreen: View {
    @Bindable var store: XPForecastPhoneStore
    @State private var selected: Date?

    var body: some View {
        XPForecastScreen(title: "XP Forecast", identifier: "phone.forecast.month") {
            let model = store.monthModel
            let failure = store.month == nil ? store.monthLoad.failureMessage : nil
            XPForecastPeriodNavigator(
                label: model.label, isCurrent: store.monthOffset == 0, canGoBack: store.monthOffset > 0,
                back: { Task { await store.showMonth(offset: store.monthOffset - 1) } },
                forward: { Task { await store.showMonth(offset: store.monthOffset + 1) } },
                home: { Task { await store.showMonth(offset: 0) } },
                identifier: "phone.forecast.month.period")
            // Above or over the grid: below it a short screen would not show it.
            if let failure {
                XPForecastStateView(title: "FORECAST UNAVAILABLE", message: failure,
                                    retry: { Task { await store.refreshMonth() } })
            }
            grid(model)
                .overlay(alignment: .top) {
                    if store.month == nil, failure == nil {
                        XPForecastStateView(title: "WORKING IT OUT...", message: "Reading your month.", showsProgress: true)
                            .padding(.horizontal, 24)
                            .padding(.top, 64)
                    }
                }
            legend
            if store.month != nil {
                endCard(model)
                if let selected, let cell = model.cells.first(where: { $0.inMonth && $0.day.start == selected }) { detail(cell) }
            }
        }
        .task { await store.refreshMonth() }
    }

    private func grid(_ model: XPForecastMonthModel) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                ForEach(["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"], id: \.self) { day in
                    Text(day).font(IronroadStyle.font(.label, size: 12)).foregroundStyle(IronroadStyle.muted).frame(maxWidth: .infinity)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(model.cells) { cell in
                    Button {
                        if cell.inMonth && (cell.state != .past || cell.actual != nil) { selected = cell.day.start }
                    } label: {
                        cellView(cell)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("phone.forecast.month.day.\(cell.day.month)-\(cell.day.day)")
                }
            }
        }
    }

    private func cellView(_ cell: XPForecastMonthModel.Cell) -> some View {
        let isSelected = selected == cell.day.start
        let top = cell.topSkill
        return VStack(spacing: 1) {
            Text("\(cell.day.day)").font(IronroadStyle.gameFont(size: 13))
                .foregroundStyle(cell.inMonth ? IronroadStyle.cream : IronroadStyle.subdued)
            if let top { SkillIcon(skill: top).frame(width: 20, height: 20) } else { Color.clear.frame(height: 20) }
            Text(tag(cell)).font(IronroadStyle.font(.label, size: 12))
                .foregroundStyle(cell.isToday && top == nil ? IronroadStyle.figure : IronroadStyle.progress)
        }
        .frame(maxWidth: .infinity, minHeight: 50)
        .background(fill(cell, selected: isSelected), in: RoundedRectangle(cornerRadius: 5))
        .overlay {
            RoundedRectangle(cornerRadius: 5).strokeBorder(edge(cell, selected: isSelected),
                                                           style: StrokeStyle(lineWidth: 1, dash: cell.isFree && !isSelected && !cell.isToday ? [3, 2] : []))
        }
        .opacity(cell.inMonth ? 1 : 0.5)
    }

    private func tag(_ cell: XPForecastMonthModel.Cell) -> String {
        if cell.state == .done { return "done" }
        if cell.levels > 0 { return "+\(cell.levels)" }
        return cell.isToday ? "today" : ""
    }

    private func fill(_ cell: XPForecastMonthModel.Cell, selected: Bool) -> Color {
        if selected { return Color(hex: 0x4B3A1C) }
        if cell.state == .done { return Color(hex: 0x1E3A27) }
        return cell.sessions.isEmpty ? IronroadStyle.well : IronroadStyle.frame
    }

    private func edge(_ cell: XPForecastMonthModel.Cell, selected: Bool) -> Color {
        if selected { return IronroadStyle.figure }
        if cell.raisesPower { return Color(hex: 0xC8A060) }
        if cell.state == .done { return Color(hex: 0x2F7A4D) }
        if !cell.sessions.isEmpty { return Color(hex: 0x55524A) }
        if cell.isToday { return IronroadStyle.figure }
        return cell.isFree ? Color(hex: 0x4A3D2A) : IronroadStyle.darkLabel
    }

    private var legend: some View {
        HStack(spacing: 12) {
            swatch(Color(hex: 0x1E3A27), Color(hex: 0x2F7A4D), "Done")
            swatch(IronroadStyle.frame, Color(hex: 0x55524A), "Planned")
            swatch(IronroadStyle.well, Color(hex: 0x4A3D2A), "Free", dashed: true)
            swatch(IronroadStyle.frame, Color(hex: 0xC8A060), "Power up")
        }
        .font(IronroadStyle.font(.body, size: 15)).foregroundStyle(IronroadStyle.muted)
    }

    private func swatch(_ fill: Color, _ edge: Color, _ label: String, dashed: Bool = false) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(fill).frame(width: 12, height: 12)
                .overlay { RoundedRectangle(cornerRadius: 2).strokeBorder(edge, style: StrokeStyle(lineWidth: 1, dash: dashed ? [2, 2] : [])) }
            Text(label)
        }
    }

    private func endCard(_ model: XPForecastMonthModel) -> some View {
        HStack(spacing: 14) {
            if model.showsEndFigures {
                VStack(alignment: .leading, spacing: 2) {
                    Text("END OF MONTH").font(IronroadStyle.font(.label, size: 12)).tracking(1.2).foregroundStyle(IronroadStyle.muted)
                    HStack(spacing: 6) {
                        Image("EquipmentWeapon").resizable().interpolation(.none).scaledToFit().frame(width: 18, height: 22)
                        Text("\(model.endPower)").font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.figure)
                        Text("Total \(model.endTotalLevel)").font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.cream)
                    }
                }
            }
            Spacer(minLength: 4)
            if let milestone = model.milestone {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("NEXT MILESTONE").font(IronroadStyle.font(.label, size: 12)).tracking(1.2).foregroundStyle(IronroadStyle.muted)
                    Text(milestone).font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.levelUp)
                }
            }
        }
        .padding(12)
        .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(IronroadStyle.phoneBronze, lineWidth: 2) }
    }

    @ViewBuilder
    private func detail(_ cell: XPForecastMonthModel.Cell) -> some View {
        let title = store.calendar.dayTitle(cell.day)
        if let actual = cell.actual {
            VStack(alignment: .leading, spacing: 6) {
                if cell.state == .done {
                    Text("DONE").font(IronroadStyle.font(.label, size: 13)).tracking(1.6).foregroundStyle(IronroadStyle.progress)
                }
                HStack {
                    Text(actual.titles.joined(separator: " · ")).font(IronroadStyle.gameFont(size: 19)).foregroundStyle(IronroadStyle.cream)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    XPForecastEarnedBadge(xp: actual.xp)
                }
                Text(title).font(IronroadStyle.font(.body, size: 16)).foregroundStyle(IronroadStyle.muted)
            }
            .padding(10)
            .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
        }
        if cell.actual == nil && cell.sessions.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("NOTHING PLANNED").font(IronroadStyle.font(.label, size: 13)).tracking(1.6).foregroundStyle(IronroadStyle.muted)
                Text("Rest day · \(title)").font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.cream)
                NavigationLink {
                    XPForecastPlanScreen(store: store, initialDay: cell.day.start)
                        .phoneShellNavigationDepth(PhoneShellNavigationDepth.secondPush)
                } label: {
                    Label("Add to day", systemImage: "plus").font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.figure)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .phoneLinkIndicatorHidden()
                .accessibilityIdentifier("phone.forecast.month.add")
            }
            .padding(10)
            .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
        } else {
            ForEach(cell.sessions, id: \.planID) { session in
                NavigationLink {
                    XPForecastSessionScreen(store: store, session: session)
                        .phoneShellNavigationDepth(PhoneShellNavigationDepth.secondPush)
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("PLANNED").font(IronroadStyle.font(.label, size: 13)).tracking(1.6).foregroundStyle(IronroadStyle.figure)
                        HStack {
                            Text(session.title).font(IronroadStyle.gameFont(size: 19)).foregroundStyle(IronroadStyle.cream).lineLimit(1)
                            Spacer(minLength: 4)
                            XPForecastSessionEstimate(session: session)
                        }
                        Text(title).font(IronroadStyle.font(.body, size: 16)).foregroundStyle(IronroadStyle.muted)
                        if session.raisesPower {
                            Text("This session takes Power to \(session.powerAfter)")
                                .font(IronroadStyle.gameFont(size: 14)).foregroundStyle(IronroadStyle.figure)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .phoneLinkIndicatorHidden()
                .accessibilityIdentifier("phone.forecast.month.session")
            }
        }
    }
}

extension View {
    /// The plate behind a button that moves a number one step: here, and on a
    /// diary task's sheet.
    func stepButtonPlate() -> some View {
        frame(width: 92, height: 50)
            .background(IronroadStyle.darkLabel, in: RoundedRectangle(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(IronroadStyle.frame, lineWidth: 1) }
    }
}
