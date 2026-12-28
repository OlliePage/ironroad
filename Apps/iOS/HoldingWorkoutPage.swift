import IronroadCore
import SwiftUI

/// TRAIN as Home needs it, for a workout that can be started there now.
struct HomeTraining {
    var card: (_ routineID: String) -> TrainRoutineCard? = { _ in nil }
    /// A workout is going already, and there is only ever one.
    var isGoing: () -> Bool = { true }
    var start: (_ routineID: String) async -> Void = { _ in }
}

/// One of the player's own workouts, opened from what it would save: the day
/// to do it on, what it levels up, saves and leaves in atrophy on that day,
/// and the way to put it in the plan. A page of Home's on iPhone, and beside
/// Home on iPad.
struct HoldingWorkoutPage: View {
    let id: String
    let store: XPForecastPhoneStore
    @ObservedObject var grid: SkillGridViewModel
    let training: HomeTraining
    /// iPad's work area, less its edges.
    var pane: CGSize?
    /// iPad: back to Home, where this covers it.
    var back: (() -> Void)?
    /// iPhone: it is in the plan, so Home comes back and shows it there.
    var added: () -> Void = {}

    @State private var chosenDay: Date?
    /// As it was last known, for when the server's list moves on without it.
    @State private var kept: HoldingWorkout?
    /// What the server worked out, by the start of the day it was for.
    @State private var details: [Date: XPForecastRoutineDetailPayload] = [:]
    @State private var failure: String?
    @State private var isWorking = false

    private struct ReadKey: Equatable {
        let day: Date
        let plans: [String]
        let energy: RecoveryEnergyXPTier?
        var attempt = 0
    }
    @State private var attempt = 0

    // MARK: What is known

    private var workout: HoldingWorkout? { store.holdingWorkout(id: id) ?? kept }
    private var plans: [HoldingPlan] { store.holdingAnswer?.planned ?? [] }
    private var mine: [HoldingPlan] { plans.filter { $0.workout.id == id } }
    private var today: Date { start(of: store.today) }
    private var days: [Date] {
        (0..<7).compactMap { store.calendar.calendar.date(byAdding: .day, value: $0, to: today) }.map(start)
    }
    /// The day it is planned for, until the player picks another.
    private var day: Date {
        if let chosenDay, days.contains(chosenDay) { return chosenDay }
        return mine.first.map { start(of: $0.plannedAt) }.flatMap { days.contains($0) ? $0 : nil } ?? today
    }
    private var detail: XPForecastRoutineDetailPayload? { details[day] }
    /// Any day's says what the workout is made of.
    private var anyDetail: XPForecastRoutineDetailPayload? { detail ?? details[today] ?? details.values.first }
    private var routineID: String? { id.hasPrefix("routine:") ? String(id.dropFirst("routine:".count)) : nil }
    private var trainCard: TrainRoutineCard? { routineID.flatMap(training.card) }
    private func start(of date: Date) -> Date { store.calendar.day(containing: date).start }

    private var levelUps: [XPForecastLevelUpPayload] {
        // Today's came with the list. Another day's are not guessed at.
        detail?.session?.levelUps ?? (day == today || mine.contains { start(of: $0.plannedAt) == day } ? workout?.levelUps : nil) ?? []
    }

    private var visit: AtrophyVisit {
        AtrophyVisit(paid: workout?.skills ?? [], levelUps: levelUps,
                     levels: Dictionary(grid.snapshots.map { ($0.skill, $0.level) }, uniquingKeysWith: { first, _ in first }),
                     fading: grid.fading, on: day, now: store.today, calendar: store.calendar.calendar)
    }

    var body: some View {
        Group {
            if let pane, pane.width >= 520 { wide(pane) } else { narrow }
        }
        .containerIdentifier("phone.home.holding.page")
        .onAppear { kept = workout }
        // Another of the player's devices may have planned it since Home read the plan.
        .task { await store.readHolding() }
        .onChange(of: workout) { if let workout { kept = workout } }
        // A change to the plan changes what every day is worth.
        .onChange(of: plans) { details = [:] }
        .task(id: ReadKey(day: day, plans: plans.map { "\($0.id) \($0.plannedAt.timeIntervalSince1970)" }, energy: store.energy, attempt: attempt)) {
            await read()
        }
    }

    private func read() async {
        let day = day
        failure = nil
        do {
            let answer = try await store.routineDetail(routineID: routineID, planID: mine.first?.id, pastSessionID: routineID == nil ? id : nil, day: day)
            guard !Task.isCancelled else { return }
            details[day] = answer
        } catch {
            guard !Task.isCancelled else { return }
            failure = XPForecastPhoneStore.message(error)
        }
    }

    // MARK: iPhone

    private var narrow: some View {
        VStack(spacing: 0) {
            if let back { HStack { PadHomeBack(action: back); Spacer() } }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    head
                    dayStrip(height: 62, icon: 28, text: 13).padding(.top, 8).padding(.bottom, 12)
                    results(.narrow)
                    heading("EXERCISES", 18) { estimate(size: 16) }.padding(.top, 9)
                    exercises
                }
                .padding(.bottom, 14)
            }
            .scrollIndicators(.hidden)
            buttons(height: 52, text: 23, startWidth: 120, startText: 20).padding(.top, 4)
        }
        .padding(.horizontal, pane == nil ? 12 : 0)
        // Clear of the stats bar, which lies over the foot of every page.
        .padding(.bottom, pane == nil ? 36 : 0)
    }

    private var head: some View {
        HStack(spacing: 11) {
            if let workout {
                HoldingWorkoutArt(workout: workout).padding(2).frame(width: 56, height: 56)
                    .background(TrainPalette.picture, in: RoundedRectangle(cornerRadius: 6))
                    .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(TrainPalette.edge, lineWidth: 1) }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(workout?.title ?? "").font(IronroadStyle.gameFont(size: 30)).foregroundStyle(IronroadStyle.figure)
                    .lineLimit(1).minimumScaleFactor(0.6)
                IronroadStyle.wordsText(facts, size: 16).foregroundStyle(IronroadStyle.muted).lineLimit(1)
            }
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                ForEach(topSkills, id: \.self) { SkillIcon(skill: $0).frame(width: 30, height: 30) }
            }
        }
        .padding(.leading, 7).padding(.trailing, 12)
        .frame(maxWidth: .infinity, minHeight: 72)
        .background { Color.clear.stoneSurface(TrainPalette.card, border: TrainPalette.edge, cornerRadius: 8, seed: 4_120) }
    }

    /// What it is most for: the levels it brings, then what it saves.
    private var topSkills: [Skill] {
        let visit = visit
        var skills = visit.levelUps.map(\.skill) + visit.saved.map(\.skill)
        skills += (workout?.skills ?? []).filter { !skills.contains($0) }
        return Array(skills.prefix(3))
    }

    private var facts: String {
        if let card = trainCard { return WorkoutLogCopy.size(sets: card.setCount, minutes: card.minutes) }
        guard let sets = anyDetail?.exercises.flatMap(\.sets), !sets.isEmpty else { return " " }
        let metres = sets.compactMap(\.distanceMetres).reduce(0, +), seconds = sets.compactMap(\.durationSeconds).reduce(0, +)
        guard sets.allSatisfy({ $0.repetitions == nil && $0.repRangeStart == nil }), metres > 0 || seconds >= 300 else {
            return WorkoutLogCopy.size(sets: XPForecastText.setCount(sets), minutes: nil)
        }
        return [metres > 0 ? Self.kilometres(metres) : nil, seconds > 0 ? "about \(Int((seconds / 60).rounded())) min" : nil]
            .compactMap(\.self).joined(separator: ", ")
    }

    private static func kilometres(_ metres: Double) -> String {
        "\((metres / 1_000).formatted(.number.precision(.fractionLength(0...1)))) km"
    }

    // MARK: The days

    private func dayStrip(height: CGFloat, icon: CGFloat, text: CGFloat) -> some View {
        HStack(spacing: 4) {
            ForEach(days, id: \.self) { date in
                let plan = plans.first { start(of: $0.plannedAt) == date }
                let isOn = date == day
                Button { chosenDay = date } label: {
                    VStack(spacing: 0) {
                        Text(HoldingDay.tag(date, now: store.today, calendar: store.calendar.calendar)).font(IronroadStyle.gameFont(size: text))
                            .tracking(0.3).lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 0)
                        if isOn, let skill = shownSkill {
                            SkillIcon(skill: skill).frame(width: icon, height: icon)
                        } else if let plan, let skill = plan.topSkill.flatMap(Skill.init(rawValue:)) ?? plan.workout.skills.first {
                            SkillIcon(skill: skill).frame(width: icon, height: icon)
                        } else {
                            Text("+").font(IronroadStyle.gameFont(size: icon * 0.86)).foregroundStyle(Color(hex: 0x6D654E)).frame(height: icon)
                        }
                    }
                    .foregroundStyle(isOn ? IronroadStyle.figure : date == today ? IronroadStyle.cream : plan != nil ? Color(hex: 0xD8CFB4) : IronroadStyle.muted)
                    .padding(.top, 7).padding(.bottom, 6)
                    .frame(maxWidth: .infinity).frame(height: height)
                    .background {
                        RoundedRectangle(cornerRadius: 5).fill(
                            isOn ? LinearGradient(colors: [Color(hex: 0x5A4A2A), Color(hex: 0x3A2F1A)], startPoint: .top, endPoint: .bottom)
                                : plan != nil ? LinearGradient(colors: [Color(hex: 0x565654), Color(hex: 0x434341)], startPoint: .top, endPoint: .bottom)
                                : LinearGradient(colors: [Color(hex: 0x17140E)], startPoint: .top, endPoint: .bottom))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 5)
                            .strokeBorder(isOn ? IronroadStyle.figure : date == today ? IronroadStyle.phoneBronze : Color(hex: 0x3B3A31), lineWidth: isOn ? 2 : 1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padHover(cornerRadius: 5)
                .accessibilityIdentifier("phone.home.holding.day.\(days.firstIndex(of: date) ?? 0)")
            }
        }
    }

    private var shownSkill: Skill? {
        anyDetail?.session?.topSkill.flatMap(Skill.init(rawValue:)) ?? workout?.levelUps?.first.flatMap { Skill(rawValue: $0.skill) } ?? workout?.skills.first
    }

    // MARK: What it does

    private struct Look {
        let heading: CGFloat, level: CGFloat, levelIcon: CGFloat, levelText: CGFloat, levelName: CGFloat, levelGap: CGFloat
        let saved: CGFloat, savedIcon: CGFloat, savedText: CGFloat
        static let narrow = Look(heading: 18, level: 66, levelIcon: 32, levelText: 26, levelName: 15, levelGap: 6,
                                 saved: 44, savedIcon: 26, savedText: 19)
        static let wide = Look(heading: 20, level: 82, levelIcon: 46, levelText: 34, levelName: 18, levelGap: 8,
                               saved: 54, savedIcon: 32, savedText: 23)
    }

    @ViewBuilder
    private func results(_ look: Look) -> some View {
        let visit = visit
        let isWide = look.level > 70
        if !visit.dropsFirst.isEmpty {
            heading("DROPS BEFORE \(HoldingDay.name(day, now: store.today, calendar: store.calendar.calendar).uppercased())", look.heading,
                    colour: IronroadStyle.fadedLevel) { EmptyView() }
            cells(isWide ? 5 : 3, 4) { ForEach(visit.dropsFirst) { drop($0) } }.padding(.bottom, 12)
        }
        if !visit.levelUps.isEmpty {
            heading("LEVEL UPS", look.heading) { count(visit.levelUps.count, IronroadStyle.progress, look) }
            cells(3, look.levelGap) { ForEach(visit.levelUps) { levelTile($0, look) } }.padding(.bottom, 12)
        }
        if isWide {
            HStack(alignment: .top, spacing: 18) {
                if !visit.saved.isEmpty {
                    VStack(spacing: 0) { saved(visit, look, columns: visit.still.isEmpty ? 6 : 4) }.layoutPriority(1)
                }
                if !visit.still.isEmpty {
                    let share: CGFloat? = visit.saved.isEmpty ? nil : 198
                    VStack(spacing: 0) { still(visit, look, columns: visit.saved.isEmpty ? 6 : 2) }.frame(width: share)
                }
            }
        } else {
            if !visit.saved.isEmpty { saved(visit, look, columns: 5).padding(.bottom, 12) }
            if !visit.still.isEmpty { still(visit, look, columns: 5) }
        }
    }

    private func saved(_ visit: AtrophyVisit, _ look: Look, columns: Int) -> some View {
        VStack(spacing: 0) {
            heading("SAVED FROM ATROPHY", look.heading) { count(visit.saved.count, IronroadStyle.progress, look) }
            cells(columns, look.level > 70 ? 5 : 4) {
                ForEach(visit.saved) { row in
                    HStack(spacing: 5) {
                        SkillIcon(skill: row.skill).frame(width: look.savedIcon, height: look.savedIcon)
                        Text("\(row.level)").font(IronroadStyle.gameFont(size: look.savedText)).foregroundStyle(IronroadStyle.progress)
                            .shadow(color: .black, radius: 0, x: 1, y: 1).lineLimit(1).fixedSize()
                    }
                    .padding(.bottom, 5)
                    .frame(maxWidth: .infinity).frame(height: look.saved)
                    .skillTileSurface(seed: row.skill.designSeed &+ 9_200, cornerCut: 4)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(IronroadStyle.progress).frame(height: 3).padding(.horizontal, 6).padding(.bottom, 5)
                    }
                }
            }
        }
    }

    private func still(_ visit: AtrophyVisit, _ look: Look, columns: Int) -> some View {
        VStack(spacing: 0) {
            heading("STILL IN ATROPHY", look.heading) { count(visit.still.count, IronroadStyle.fadedLevel, look) }
            cells(columns, look.level > 70 ? 5 : 4) {
                ForEach(visit.still) { row in
                    let snapshot = grid.snapshots.first { $0.skill == row.skill }
                    let hasDropped = snapshot.map { $0.level > row.level } ?? false
                    AtrophyTile(skill: row.skill, level: row.level, wear: snapshot?.fading?.wear ?? .plain, dropsAt: row.dropsAt,
                                progress: hasDropped ? 1 : snapshot?.progress ?? 0)
                }
            }
        }
    }

    private func levelTile(_ up: AtrophyVisit.LevelUp, _ look: Look) -> some View {
        VStack(spacing: 0) {
            Text(up.skill.displayName).font(IronroadStyle.gameFont(size: look.levelName)).foregroundStyle(IronroadStyle.figure)
                .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .trailing)
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 5) {
                SkillIcon(skill: up.skill).frame(width: look.levelIcon, height: look.levelIcon)
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("\(up.level)").font(IronroadStyle.gameFont(size: look.levelText)).foregroundStyle(IronroadStyle.progress)
                    Text("+\(up.gained)").font(IronroadStyle.gameFont(size: look.levelName + 1)).foregroundStyle(IronroadStyle.figure)
                }
                .lineLimit(1).fixedSize()
            }
        }
        .shadow(color: .black, radius: 0, x: 1, y: 1)
        .padding(.horizontal, 9).padding(.top, 5).padding(.bottom, 6)
        .frame(height: look.level)
        .skillTileSurface(seed: up.skill.designSeed &+ 9_100, cornerCut: 6)
    }

    private func drop(_ drop: AtrophyVisit.Drop) -> some View {
        HStack(spacing: 6) {
            SkillIcon(skill: drop.skill).frame(width: 28, height: 28)
            Text("\(drop.from)").foregroundStyle(IronroadStyle.cream)
            FadingArrow(size: 11)
            Text("\(drop.to)").foregroundStyle(Color(hex: 0xFF6B5B))
        }
        .font(IronroadStyle.gameFont(size: 20)).lineLimit(1)
        .shadow(color: .black, radius: 0, x: 1, y: 1)
        .frame(maxWidth: .infinity).frame(height: 44)
        .background { FadingStone(skill: drop.skill, wear: grid.fading[drop.skill]?.wear ?? .plain) }
        .clipShape(RoundedRectangle(cornerRadius: 3))
    }

    private func heading<Detail: View>(_ title: String, _ size: CGFloat, colour: Color = IronroadStyle.cream,
                                       @ViewBuilder detail: () -> Detail) -> some View {
        HStack(spacing: 8) {
            Text(title).font(IronroadStyle.gameFont(size: size)).foregroundStyle(colour).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            detail()
        }
        .padding(.bottom, 6)
    }

    private func count(_ number: Int, _ colour: Color, _ look: Look) -> some View {
        Text("\(number)").font(IronroadStyle.gameFont(size: look.heading)).foregroundStyle(colour)
    }

    private func cells<Content: View>(_ columns: Int, _ gap: CGFloat, @ViewBuilder _ content: () -> Content) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: columns), spacing: gap, content: content)
    }

    // MARK: What it is made of

    @ViewBuilder
    private func estimate(size: CGFloat) -> some View {
        if let session = detail?.session {
            HStack(spacing: 8) {
                XPForecastSessionEstimate(session: session, size: size)
                if session.kineticsForged > 0 { XPForecastKinetics(text: "+\(session.kineticsForged)", size: size) }
            }
        } else if failure == nil {
            ProgressView().controlSize(.small).tint(IronroadStyle.figure)
        }
    }

    @ViewBuilder
    private var exercises: some View {
        if let anyDetail {
            VStack(spacing: 6) {
                ForEach(anyDetail.exercises, id: \.index) { exercise in
                    HStack(spacing: 10) {
                        Group {
                            if exercise.templateID == nil, let workout { HoldingWorkoutArt(workout: workout) } else { TrainExerciseArt(templateID: exercise.templateID) }
                        }
                        .frame(width: 46, height: 46)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(exercise.title).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.cream)
                            Text(Self.amount(exercise)).font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.muted)
                        }
                        .lineLimit(1)
                        Spacer(minLength: 4)
                        if let xp = detail?.exercises.first(where: { $0.index == exercise.index })?.xp {
                            IronroadStyle.numberText(XPForecastText.estimate(xp), size: 16).foregroundStyle(IronroadStyle.levelUp).fixedSize()
                        }
                    }
                    .padding(.leading, 8).padding(.trailing, 11).padding(.vertical, 4)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(TrainPalette.row, in: RoundedRectangle(cornerRadius: 8))
                    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(TrainPalette.edge, lineWidth: 1) }
                }
            }
        }
        if let failure {
            HStack(spacing: 10) {
                Text(failure).font(IronroadStyle.font(.body, size: 16)).foregroundStyle(IronroadStyle.lagging)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Try again") { attempt += 1 }.font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure).buttonStyle(.plain)
            }
            .padding(.vertical, 8)
        }
    }

    private static func amount(_ exercise: XPForecastRoutineExercisePayload) -> String {
        let sets = exercise.sets
        if sets.count == 1, let only = sets.first {
            if let metres = only.distanceMetres, metres > 0 { return kilometres(metres) }
            if only.repetitions == nil, let seconds = only.durationSeconds, seconds >= 300 { return "\(Int((seconds / 60).rounded())) min" }
        }
        return WorkoutLogCopy.size(sets: XPForecastText.setCount(sets), minutes: nil)
    }

    // MARK: The buttons

    private var planOnThisDay: HoldingPlan? { mine.first { start(of: $0.plannedAt) == day } }

    private func buttons(height: CGFloat, text: CGFloat, startWidth: CGFloat, startText: CGFloat) -> some View {
        let name = HoldingDay.name(day, now: store.today, calendar: store.calendar.calendar)
        return HStack(spacing: pane == nil ? 8 : 12) {
            if planOnThisDay != nil {
                HStack(spacing: 8) {
                    XPForecastTick(size: text * 0.8)
                    Text("Planned for \(name)").font(IronroadStyle.gameFont(size: text)).lineLimit(1).minimumScaleFactor(0.7)
                }
                .foregroundStyle(IronroadStyle.progress)
                .frame(maxWidth: .infinity).frame(height: height)
                .background(Color(hex: 0x1E3A27), in: RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: 0x2F7A4D), lineWidth: 2) }
                .containerIdentifier("phone.home.holding.planned")
            } else {
                Button(isWorking ? "Adding..." : "\(mine.isEmpty ? "Add" : "Move") to \(name)") { Task { await plan() } }
                    .buttonStyle(TrainStartButtonStyle(height: height, text: text))
                    .disabled(isWorking)
                    .accessibilityIdentifier("phone.home.holding.add")
            }
            if day == today, let routineID, trainCard != nil, !training.isGoing() {
                Button { Task { isWorking = true; await training.start(routineID); isWorking = false } } label: {
                    Text("Start now").font(IronroadStyle.gameFont(size: startText)).foregroundStyle(IronroadStyle.figure)
                        .frame(width: startWidth, height: height)
                        .background {
                            Color.clear.stoneSurface(TrainPalette.chosenRow, border: IronroadStyle.phoneBronze, cornerRadius: 8, seed: 4_130)
                        }
                        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(IronroadStyle.phoneBronze, lineWidth: 2).allowsHitTesting(false) }
                        .contentShape(Rectangle())
                }
                    .buttonStyle(.plain)
                    .padHover(cornerRadius: 8)
                    .disabled(isWorking)
                    .accessibilityIdentifier("phone.home.holding.start")
            }
        }
    }

    private func plan() async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        store.actionMessage = nil
        if let plan = mine.first {
            await store.move(planID: plan.id, to: day)
        } else {
            store.actionMessage = await store.add(routineIDs: routineID.map { [$0] } ?? [], pastSessionIDs: routineID == nil ? [id] : [], to: day)
        }
        if store.actionMessage == nil { added() }
    }

    // MARK: iPad

    private func wide(_ size: CGSize) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let back { PadHomeBack(action: back) }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(workout?.title ?? "").font(IronroadStyle.gameFont(size: 44)).foregroundStyle(IronroadStyle.figure)
                                .lineLimit(1).minimumScaleFactor(0.6)
                            IronroadStyle.wordsText(facts, size: 20).foregroundStyle(IronroadStyle.muted).lineLimit(1)
                        }
                        Spacer(minLength: 12)
                        VStack(alignment: .trailing, spacing: 8) {
                            HStack(spacing: 6) { ForEach(topSkills, id: \.self) { SkillIcon(skill: $0).frame(width: 46, height: 46) } }
                            estimate(size: 18)
                        }
                    }
                    pictures(width: size.width).padding(.top, 14).padding(.bottom, 16)
                    dayStrip(height: 80, icon: 38, text: 16).padding(.bottom, 16)
                    results(.wide)
                    if let failure {
                        Text(failure).font(IronroadStyle.font(.body, size: 16)).foregroundStyle(IronroadStyle.lagging).padding(.top, 12)
                    }
                }
                .padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)
            buttons(height: 58, text: 28, startWidth: 190, startText: 24).padding(.top, 8)
        }
    }

    @ViewBuilder
    private func pictures(width: CGFloat) -> some View {
        let side: CGFloat = 104, room = max(1, Int((width + 8) / (side + 8)))
        let templates = anyDetail?.exercises.map(\.templateID) ?? trainCard?.templateIDs.map(Optional.some) ?? []
        let shown = Array(templates.prefix(min(6, room)).enumerated())
        HStack(spacing: 0) {
            ForEach(shown, id: \.offset) { index, template in
                if index > 0 { Spacer(minLength: 8) }
                Group {
                    if template == nil, let workout { HoldingWorkoutArt(workout: workout) } else { TrainExerciseArt(templateID: template, staysInside: true) }
                }
                .padding(4).frame(width: side, height: side)
                .background(TrainPalette.picture, in: RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(TrainPalette.edge, lineWidth: 1) }
            }
            if shown.count < 4 { Spacer(minLength: 0) }
        }
        .frame(maxWidth: .infinity, minHeight: side, alignment: .leading)
    }
}
