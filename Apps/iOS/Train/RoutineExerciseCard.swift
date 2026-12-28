import IronroadCore
import SwiftUI

extension TrainPalette {
    /// A routine's own page.
    static let openCard = Color(hex: 0x1F1911)
    static let plainSet = Color(hex: 0x1A150E)
    static let currentSet = Color(hex: 0x2B2115)
    static let currentEdge = Color(hex: 0xC89A4A)
    static let lifted = Color(hex: 0x33291A)
    static let notice = Color(hex: 0x3A2C16)
}

/// The sizes of a routine's page: `RoutinePage` on one column, `PadRoutine` and
/// `PadRoutineSets` on two.
struct RoutineSizes {
    let row: CGFloat, picture: CGFloat, name: CGFloat, longName: CGFloat, facts: CGFloat, xp: CGFloat, grip: CGFloat, gap: CGFloat
    let set: CGFloat, figure: CGFloat, setXP: CGFloat, load: CGFloat, count: CGFloat, blockGap: CGFloat
    /// What the strip of counts and the blocks are drawn with.
    let table: SetTableSizes
    /// A page too low for five exercises, or a whole one's sets, at the size they are drawn.
    var isLow = false

    static let phone = RoutineSizes(row: 74, picture: 58, name: 26, longName: 21, facts: 20, xp: 26, grip: 44, gap: 8,
                                    set: 44, figure: 25, setXP: 24, load: 96, count: 92, blockGap: 14, table: .phone)

    static func pad(work: CGSize) -> RoutineSizes {
        let isLow = work.height < 740, isNarrow = work.width < 520
        return RoutineSizes(row: isLow ? 65 : 70, picture: 56, name: 21, longName: 19, facts: 17, xp: 20, grip: 36, gap: 5,
                            set: isLow ? 52 : 58, figure: 32, setXP: 31, load: isNarrow ? 110 : 150, count: isNarrow ? 110 : 150, blockGap: 28,
                            table: .make(isPad: true, columns: 2, work: work.width), isLow: isLow)
    }
}

/// An exercise of a routine as its page tells it, worked out from the document
/// and nothing else.
struct RoutineExerciseFacts {
    let exercise: RoutineDocument.Exercise
    let page: RoutineStore.Page

    var figures: TrainExerciseFigures? { page.figures(exercise) }
    var kind: LiftEntryKind { figures?.entryKind ?? .weighted }

    /// As in a workout: the mark only where two versions of a movement are in one routine.
    var name: String {
        guard let own = figures, let name = own.shortName else { return exercise.title }
        let hasTwin = page.document.exercises.contains { $0.templateID != exercise.templateID && page.figures($0)?.shortName == name }
        return hasTwin ? own.mark.map { "\(name) \($0)" } ?? exercise.title : name
    }

    /// "4 sets, 80 kg × 8", or "3 sets, no weight yet".
    var words: String {
        let sets = exercise.sets.map(\.set)
        let needsWeight = switch kind {
        case .weighted: true
        case .bodyweight, .weightedBodyweight, .assisted, .timed, .distance: false
        }
        guard needsWeight, !sets.contains(where: { !$0.isWarmUp && ($0.weightKilograms ?? 0) > 0 }) else { return WorkoutLogCopy.plan(sets, kind: kind) }
        return WorkoutLogCopy.noWeightYet(sets: max(1, sets.count { !$0.isWarmUp }))
    }

    var xpWords: String? { page.plan.xp(exercise: exercise.id).map(XPFormat.whole) }

    func rows() -> [LiveWorkoutPresentation.Row] {
        zip(exercise.sets, SetComparison.marks(exercise.sets.map(\.set.kind))).map { planned, mark in
            LiveWorkoutPresentation.Row(
                id: .init(block: exercise.id, row: planned.id), mark: mark, kind: planned.set.kind, state: .current, last: nil, beatsLast: false,
                load: load(planned.set), count: count(planned.set),
                xp: page.plan.xp(set: planned.id).map { .figure(XPFormat.whole(max(0, $0))) } ?? .blank)
        }
    }

    /// The count the strip stands at, in fives of seconds for a hold.
    func aim(_ set: LoggedSet) -> Int {
        let count = kind == .timed ? set.durationSeconds.map { Int(($0 / Double(LiveWorkoutScorer.holdStep)).rounded()) } : set.repetitions
        return max(1, count ?? LiveWorkoutPresentation.usualAim)
    }

    private func load(_ set: LoggedSet) -> String? {
        switch kind {
        case .weighted, .weightedBodyweight, .assisted: WorkoutLogCopy.weight(set.weightKilograms, kind: kind)
        case .distance: set.distanceMetres.map(WorkoutLogCopy.number)
        case .bodyweight, .timed: nil
        }
    }

    private func count(_ set: LoggedSet) -> String? {
        switch kind {
        case .distance: set.durationSeconds.map(WorkoutLogCopy.clock)
        case .timed: set.durationSeconds.map(WorkoutLogCopy.number)
        case .weighted, .weightedBodyweight, .assisted, .bodyweight: set.repetitions.map(String.init)
        }
    }

    var hasLoad: Bool { kind != .bodyweight && kind != .timed }
    var loadHead: String { kind == .distance ? WorkoutLogCopy.metresHead : WorkoutLogCopy.kilogramsHead }
    var countHead: String {
        switch kind {
        case .distance: WorkoutLogCopy.timeHead
        case .timed: WorkoutLogCopy.secondsHead
        case .weighted, .weightedBodyweight, .assisted, .bodyweight: WorkoutLogCopy.repsHead
        }
    }
}

/// An exercise's line in a routine: its picture, its name, its sets and what
/// they would pay. A tap opens its sets.
struct RoutineExerciseRow: View {
    let facts: RoutineExerciseFacts
    let sizes: RoutineSizes
    /// Its name in yellow, where its sets stand beside the list.
    var isChosen = false
    /// Clear of the row's edge, where no grip stands after it.
    var isLast = false
    let open: () -> Void

    var body: some View {
        let name = facts.name
        Button(action: open) {
            HStack(spacing: 10) {
                TrainExerciseArt(templateID: facts.exercise.templateID).frame(width: sizes.picture, height: sizes.picture)
                VStack(alignment: .leading, spacing: 0) {
                    IronroadStyle.wordsText(name, size: name.count > 19 ? sizes.longName : sizes.name)
                        .foregroundStyle(isChosen ? IronroadStyle.figure : IronroadStyle.cream)
                    IronroadStyle.wordsText(facts.words, size: sizes.facts)
                        .font(IronroadStyle.gameFont(size: sizes.facts))
                        .foregroundStyle(IronroadStyle.muted)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let xp = facts.xpWords {
                    IronroadStyle.numberText(xp, size: sizes.xp)
                        .font(IronroadStyle.gameFont(size: sizes.xp))
                        .foregroundStyle(IronroadStyle.figure)
                        .fixedSize()
                        .padding(.trailing, isLast ? 12 : 4)
                }
            }
            .padding(.leading, 8)
            .frame(minHeight: sizes.row)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.routine.exercise")
    }
}

/// Three lines to hold and drag an exercise by.
struct RoutineGrip: View {
    let sizes: RoutineSizes

    var body: some View {
        VStack(spacing: 3.5) {
            ForEach(0..<3, id: \.self) { _ in TrainPalette.quietEdge.frame(width: 18, height: 2.5) }
        }
        .frame(width: sizes.grip, height: sizes.row)
        .contentShape(Rectangle())
        .accessibilityIdentifier("train.routine.grip")
    }
}

/// The sets of one exercise, each to be set as it should be next time. Nothing
/// here is logged, so nothing is green or ticked.
struct RoutineSets: View {
    let store: RoutineStore
    let place: TrainPlace
    let page: RoutineStore.Page
    let exercise: RoutineDocument.Exercise
    let sizes: RoutineSizes
    /// Nil where there is no list to choose from.
    let swap: (() -> Void)?

    private var facts: RoutineExerciseFacts { RoutineExerciseFacts(exercise: exercise, page: page) }
    /// The set that is open, else the first that is no warm-up.
    static func current(_ exercise: RoutineDocument.Exercise, place: TrainPlace) -> UUID? {
        if let id = place.routineSet, exercise.sets.contains(where: { $0.id == id }) { return id }
        return (exercise.sets.first { !$0.set.isWarmUp } ?? exercise.sets.first)?.id
    }

    var body: some View {
        let facts = facts, current = Self.current(exercise, place: place)
        VStack(spacing: 0) {
            heads(facts)
            ForEach(facts.rows()) { row in
                if row.id.row == current { open(row, facts) } else { plain(row, facts) }
            }
            Button {
                place.panel = nil
                if let made = store.addSet(to: exercise.id) { place.routineSet = made }
            } label: {
                Text(WorkoutLogCopy.addSet)
                    .font(IronroadStyle.gameFont(size: 20))
                    .foregroundStyle(IronroadStyle.muted)
                    .padding(.leading, 10 + sizes.table.block + sizes.blockGap)
                    .frame(maxWidth: .infinity, minHeight: sizes.isLow ? 42 : 46, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("train.add-set")
            foot
        }
    }

    private func heads(_ facts: RoutineExerciseFacts) -> some View {
        HStack(spacing: 0) {
            Text(WorkoutLogCopy.setHead).frame(width: sizes.table.block + sizes.blockGap, alignment: .leading)
            if facts.hasLoad { Text(facts.loadHead).frame(width: sizes.load) }
            Text(facts.countHead).frame(width: sizes.count)
            Spacer(minLength: 0)
            Text(WorkoutLogCopy.xpHead)
        }
        .font(IronroadStyle.gameFont(size: 17))
        .foregroundStyle(TrainPalette.heads)
        .frame(height: 26)
        .padding(.horizontal, 10)
    }

    private func plain(_ row: LiveWorkoutPresentation.Row, _ facts: RoutineExerciseFacts) -> some View {
        HStack(spacing: 0) {
            SetBlock(row: row, sizes: sizes.table, place: place).padding(.trailing, sizes.blockGap)
            Button {
                place.panel = nil
                place.routineSet = row.id.row
            } label: {
                HStack(spacing: 0) {
                    if facts.hasLoad { Text(row.load ?? "–").frame(width: sizes.load) }
                    Text(row.count ?? "–").frame(width: sizes.count)
                    Spacer(minLength: 0)
                    xp(row, size: sizes.setXP)
                }
                .font(IronroadStyle.gameFont(size: sizes.figure))
                .foregroundStyle(IronroadStyle.cream)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("train.routine.set")
        }
        .padding(.horizontal, 10)
        .frame(height: sizes.set)
        .background(TrainPalette.plainSet, in: RoundedRectangle(cornerRadius: 7))
        .padding(.bottom, 3)
    }

    @ViewBuilder
    private func xp(_ row: LiveWorkoutPresentation.Row, size: CGFloat) -> some View {
        if case .figure(let figure) = row.xp {
            IronroadStyle.numberText(figure, size: size)
                .font(IronroadStyle.gameFont(size: size))
                .foregroundStyle(row.kind == "warmup" ? IronroadStyle.muted : IronroadStyle.figure)
                .fixedSize()
        }
    }

    private func open(_ row: LiveWorkoutPresentation.Row, _ facts: RoutineExerciseFacts) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        let set = exercise.sets.first { $0.id == row.id.row }?.set ?? LoggedSet(kind: "normal")
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                SetBlock(row: row, sizes: sizes.table, place: place).padding(.trailing, 4)
                if facts.kind == .distance {
                    button(row.load.map { "\($0) \(WorkoutLogCopy.metresHead)" } ?? WorkoutLogCopy.metresHead, .entry(row.id, .distance), "train.distance")
                    button(row.count ?? WorkoutLogCopy.timeHead, .entry(row.id, .time), "train.time")
                } else if facts.hasLoad {
                    button(row.load.map { "\($0) \(WorkoutLogCopy.kilogramsHead)" } ?? WorkoutLogCopy.addWeight, .weight(row.id), "train.weight",
                           isBare: row.load == nil)
                }
                Spacer(minLength: 0)
                xp(row, size: 27)
            }
            .frame(height: 38)
            .padding(.horizontal, 10)
            if facts.kind != .distance {
                RepStrip(xp: store.strip(set: row.id.row, of: exercise.id), step: facts.kind == .timed ? LiveWorkoutScorer.holdStep : 1,
                         aim: facts.aim(set), sizes: sizes.table) { count in
                    place.panel = nil
                    store.change(facts.kind == .timed ? .seconds(Double(count * LiveWorkoutScorer.holdStep)) : .repetitions(count),
                                 set: row.id.row, of: exercise.id)
                }
                // It stands where it is. In a workout it rolls in, because a set has just been logged.
                .environment(\.workoutMoment, 60)
                .id(row.id)
                .padding(.top, -6)
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(TrainPalette.currentSet, in: shape)
        .overlay { shape.strokeBorder(TrainPalette.currentEdge, lineWidth: 2) }
        .padding(.top, 3)
        .padding(.bottom, 6)
        .id(row.id.row)
        .containerIdentifier("train.set")
    }

    private func button(_ words: String, _ panel: TrainPlace.Panel, _ name: String, isBare: Bool = false) -> some View {
        let isOpen = place.panel == panel
        return Button { place.panel = isOpen ? nil : panel } label: {
            HStack(spacing: 8) {
                Text(words)
                    .font(IronroadStyle.gameFont(size: 25))
                    .foregroundStyle(isBare ? IronroadStyle.figure : IronroadStyle.cream)
                    .fixedSize()
                TrainChevron().stroke(IronroadStyle.muted, lineWidth: 2).frame(width: 10, height: 6)
            }
            .padding(.horizontal, 13)
            .frame(height: 38)
            .background {
                let shape = RoundedRectangle(cornerRadius: 7)
                shape.fill(TrainPalette.well).overlay { shape.strokeBorder(TrainPalette.quietEdge) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(name)
    }

    /// The rest after each set, and the way to take the exercise out.
    private var foot: some View {
        HStack(spacing: 6) {
            rest("−15", -15, "train.rest.less")
            VStack(spacing: -4) {
                Text(WorkoutLogCopy.clock(Double(exercise.restSeconds)))
                    .font(IronroadStyle.gameFont(size: 26))
                    .foregroundStyle(IronroadStyle.cream)
                    .accessibilityIdentifier("train.routine.rest")
                Text(WorkoutLogCopy.restLabel)
                    .font(IronroadStyle.gameFont(size: 17))
                    .foregroundStyle(IronroadStyle.muted)
            }
            .frame(width: 78)
            rest("+15", 15, "train.rest.more")
            Spacer(minLength: 0)
            if let swap {
                Button(WorkoutLogCopy.swap, action: swap)
                    .buttonStyle(TrainQuietButtonStyle(width: 70, height: 44, text: 20))
                    .frame(width: 70)
                    .accessibilityIdentifier("train.swap")
            }
            Button {
                place.closeExercise()
                store.remove(exercise: exercise.id)
            } label: {
                TrainCross().stroke(TrainPalette.failure, lineWidth: 3).frame(width: 13, height: 13)
            }
            .buttonStyle(TrainQuietButtonStyle(width: 46, height: 44, text: 20))
            .frame(width: 46)
            .accessibilityIdentifier("train.routine.remove")
        }
        .padding(.top, 8)
        .overlay(alignment: .top) { Color(hex: 0x3A3020).frame(height: 1) }
    }

    private func rest(_ words: String, _ seconds: Int, _ name: String) -> some View {
        Button(words) { store.moveRest(of: exercise.id, by: seconds) }
            .buttonStyle(TrainQuietButtonStyle(width: 58, height: 44, text: 20))
            .frame(width: 58)
            .accessibilityIdentifier(name)
    }
}

struct TrainCross: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        }
    }
}

/// Where a card held by its grip would come to stand.
struct RoutineDrag: Equatable {
    let exercise: UUID
    var offset: CGFloat = 0

    /// The place it has been carried to: it changes with a neighbour once it is
    /// past the neighbour's middle.
    static func target(from: Int, offset: CGFloat, heights: [CGFloat], gap: CGFloat) -> Int {
        guard heights.indices.contains(from) else { return from }
        var place = from, passed: CGFloat = 0
        while offset > 0, place + 1 < heights.count, offset > passed + (heights[place + 1] + gap) / 2 {
            place += 1
            passed += heights[place] + gap
        }
        while offset < 0, place > 0, -offset > passed + (heights[place - 1] + gap) / 2 {
            place -= 1
            passed += heights[place] + gap
        }
        return place
    }

    /// How far another card makes way.
    static func shift(of index: Int, from: Int, to: Int, by height: CGFloat) -> CGFloat {
        if from < index, index <= to { return -height }
        if to <= index, index < from { return height }
        return 0
    }
}

struct TrainPlus: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

/// Beside a search field.
struct TrainGlass: Shape {
    func path(in rect: CGRect) -> Path {
        let glass = CGRect(x: rect.minX, y: rect.minY, width: rect.width * 0.7, height: rect.height * 0.7)
        return Path { path in
            path.addEllipse(in: glass)
            path.move(to: CGPoint(x: glass.midX + glass.width * 0.36, y: glass.midY + glass.height * 0.36))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        }
    }
}
