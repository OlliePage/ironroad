import IronroadCore
import SwiftUI

/// A figure that counts to its new value.
struct CountingXP: View, Animatable {
    var xp: Double
    let isPartial: Bool
    var unit = ""
    let size: CGFloat

    nonisolated var animatableData: Double {
        get { xp }
        set { xp = newValue }
    }

    var body: some View {
        IronroadStyle.numberText(XPFormat.whole(xp) + (isPartial ? "+" : "") + unit, size: size)
            .font(IronroadStyle.gameFont(size: size))
            .foregroundStyle(IronroadStyle.figure)
            .fixedSize()
    }
}

/// The routine's name, typed where it stands, between the way back and a pencil.
struct RoutineName: View {
    let store: RoutineStore
    let title: String
    /// The page's own size for a short name. A long one is smaller, on two lines.
    let size: CGFloat
    /// On iPad the pencil follows the name. On iPhone it stands at the page's edge.
    var isPad = false
    let back: () -> Void

    @State private var typed: String?
    @FocusState private var isTyping: Bool

    /// A name of sixty letters, the most there may be, is whole on two lines.
    static func fitted(_ title: String, size: CGFloat, isPad: Bool) -> CGFloat {
        title.count > 48 && !isPad ? 20 : title.count > 24 ? 22 : title.count > 16 ? min(28, size) : size
    }

    var body: some View {
        let shown = typed ?? title, fitted = Self.fitted(title, size: size, isPad: isPad)
        HStack(spacing: 8) {
            RoutineBackButton(action: back)
            // A field takes all the room there is, so on iPad the name itself says how much.
            IronroadStyle.wordsText(shown.isEmpty ? " " : shown, size: fitted)
                .lineLimit(2)
                .padding(.trailing, isPad ? 24 : 0)
                .frame(maxWidth: isPad && !isTyping ? nil : .infinity, alignment: .leading)
                .hidden()
                .overlay(alignment: .leading) {
                    TextField("", text: Binding(get: { typed ?? title }, set: keep), axis: .vertical)
                        .lineLimit(1...2)
                        .foregroundStyle(IronroadStyle.figure)
                        .tint(IronroadStyle.figure)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .focused($isTyping)
                        .accessibilityIdentifier("train.routine.name")
                }
                .font(IronroadStyle.gameFont(size: fitted))
            Button { isTyping = true } label: {
                RoutinePencil().fill(TrainPalette.heads).frame(width: 18, height: 18)
                    .frame(width: 36, height: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("train.routine.rename")
            if isPad {
                if store.page?.isFromHevy == true { HevyMark() }
                Spacer(minLength: 0)
            }
        }
        .frame(minHeight: 50)
        .onChange(of: isTyping) { _, isTyping in typed = isTyping ? title : nil }
    }

    /// A field of two lines gives Return as a new line, and here it means done.
    private func keep(_ text: String) {
        guard isTyping else { return }
        guard !text.contains("\n") else {
            isTyping = false
            return
        }
        typed = String(text.prefix(RoutineDocument.titleLength.upperBound))
        store.rename(text)
    }
}

struct RoutineBackButton: View {
    let action: () -> Void
    var identifier = "train.routine.back"

    var body: some View {
        Button(action: action) {
            RoutineBack().stroke(IronroadStyle.cream, lineWidth: 2.5)
                .frame(width: 9, height: 18)
                .frame(width: 36, height: 48, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}

private struct RoutineBack: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        }
    }
}

/// The boards' pencil, one step to a point.
struct RoutinePencil: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            func bar(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat) { path.addRect(CGRect(x: x, y: y, width: width, height: 1)) }
            bar(12, 1, 3); bar(11, 2, 5); bar(10, 3, 7)
            for step in 0..<8 { bar(CGFloat(9 - step), CGFloat(4 + step), 7) }
            bar(1, 12, 7); bar(1, 13, 6)
            for step in 0..<3 { bar(1, CGFloat(14 + step), 5 - CGFloat(step) * 0.5) }
        }
    }
}

/// How long it is, what it pays, what it paid last time, and the skills it raises.
private struct RoutineSummary: View {
    let page: RoutineStore.Page
    /// Off where it stands beside the name.
    let showsBadge: Bool

    var body: some View {
        let plan = page.plan, skills = Array(plan.skills.prefix(4)), most = skills.first?.xp ?? 0
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                RoutineSize(page: page, size: 20)
                if showsBadge, page.isFromHevy { HevyMark() }
                Spacer(minLength: 0)
                if plan.total >= 0.5 {
                    CountingXP(xp: plan.total, isPartial: plan.isPartial, unit: " XP", size: 32)
                        .animation(.easeOut(duration: 0.4), value: plan.total)
                        .accessibilityIdentifier("train.routine.total")
                }
            }
            .frame(minHeight: 36)
            if let xp = page.start.lastXP {
                IronroadStyle.numberText(WorkoutLogCopy.lastTime(XPFormat.whole(xp)), size: 18)
                    .font(IronroadStyle.gameFont(size: 18))
                    .foregroundStyle(IronroadStyle.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("train.routine.last")
            }
            HStack(spacing: 14) {
                ForEach(skills, id: \.skill) { skill, xp in
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 5) {
                            SkillIcon(skill: skill).frame(width: 30, height: 30)
                            if xp > 0 {
                                IronroadStyle.numberText(XPFormat.whole(xp), size: 20)
                                    .font(IronroadStyle.gameFont(size: 20))
                                    .foregroundStyle(IronroadStyle.cream)
                                    .fixedSize()
                            }
                        }
                        .frame(height: 34)
                        if most > 0 { RoutineBar(share: xp / most, height: 5) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

struct RoutineSize: View {
    let page: RoutineStore.Page
    let size: CGFloat

    var body: some View {
        let isEmpty = page.document.exercises.isEmpty
        IronroadStyle.wordsText(isEmpty ? WorkoutLogCopy.noExercisesYet
                                    : WorkoutLogCopy.size(sets: page.document.workingSetCount, minutes: page.minutes), size: size)
            .foregroundStyle(IronroadStyle.muted)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("train.routine.size")
    }
}

struct RoutineBar: View {
    let share: Double
    let height: CGFloat

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(TrainPalette.roadGround)
                Capsule().fill(IronroadStyle.figure).frame(width: proxy.size.width * min(1, max(0, share)))
            }
        }
        .frame(height: height)
        .animation(.easeOut(duration: 0.4), value: share)
    }
}

/// Its exercises one under another, each to be dragged by its grip. `content`
/// is what one looks like, open or not.
struct RoutineCards<Card: View>: View {
    let page: RoutineStore.Page
    let gap: CGFloat
    let move: (UUID, Int) -> Void
    /// The exercise, whether it is the one lifted, and what its grip answers to.
    @ViewBuilder let card: (RoutineDocument.Exercise, Bool, AnyGesture<Void>) -> Card

    @State private var drag: RoutineDrag?
    @State private var heights: [UUID: CGFloat] = [:]
    /// A drag the system ends without a word, as a call does, puts the card back.
    @GestureState private var isHeld = false

    var body: some View {
        let exercises = page.document.exercises
        let from = drag.flatMap { drag in exercises.firstIndex { $0.id == drag.exercise } }
        let tall = exercises.map { heights[$0.id] ?? 0 }
        let to = from.map { RoutineDrag.target(from: $0, offset: drag?.offset ?? 0, heights: tall, gap: gap) }
        VStack(spacing: gap) {
            ForEach(Array(exercises.enumerated()), id: \.element.id) { index, exercise in
                let isLifted = index == from
                let shift = if let from, let to, !isLifted { RoutineDrag.shift(of: index, from: from, to: to, by: tall[from] + gap) } else { CGFloat(0) }
                card(exercise, isLifted, grip(exercise.id))
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { heights[exercise.id] = $0 }
                    .shadow(color: .black.opacity(isLifted ? 0.8 : 0), radius: isLifted ? 13 : 0, y: isLifted ? 10 : 0)
                    .offset(y: isLifted ? drag?.offset ?? 0 : shift)
                    .animation(drag == nil || isLifted ? nil : .easeInOut(duration: 0.18), value: shift)
                    .zIndex(isLifted ? 1 : 0)
                    .id(exercise.id)
            }
        }
        .onChange(of: isHeld) { _, isHeld in if !isHeld { drag = nil } }
    }

    private func grip(_ id: UUID) -> AnyGesture<Void> {
        AnyGesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($isHeld) { _, isHeld, _ in isHeld = true }
            .onChanged { drag = RoutineDrag(exercise: id, offset: $0.translation.height) }
            .onEnded { value in
                let exercises = page.document.exercises
                drag = nil
                guard let from = exercises.firstIndex(where: { $0.id == id }) else { return }
                let to = RoutineDrag.target(from: from, offset: value.translation.height, heights: exercises.map { heights[$0.id] ?? 0 }, gap: gap)
                if to != from { move(id, to) }
            }
            .map { _ in })
    }
}

/// What a routine's page is for: START, or a day of the week to add it to.
struct RoutineButton {
    let title: String
    /// It was pressed, and the week has not answered yet.
    var isBusy = false
    let press: () -> Void
}

struct WaitingButton: ViewModifier {
    let isBusy: Bool

    func body(content: Content) -> some View { content.opacity(isBusy ? 0.45 : 1).disabled(isBusy) }
}

/// One routine, to start from and to change, in one column. Every change is
/// kept as it is made.
struct RoutinePage: View {
    let store: RoutineStore
    let own: TrainExerciseListStore
    let place: TrainPlace
    let page: RoutineStore.Page
    let shelf: RoutineShelf
    let exercises: [TrainExerciseListing]
    /// Off where the shell's own title says the name.
    let showsName: Bool
    let margin: CGFloat
    let button: RoutineButton
    let close: () -> Void

    private let sizes = RoutineSizes.phone
    private var isOpen: Bool { page.document.exercises.contains { $0.id == place.routineExercise } }

    var body: some View {
        if let list = RoutineList.presentation(page, place, exercises) {
            RoutineList(store: store, own: own, place: place, page: page, list: list, isPad: !showsName, close: close)
        } else if let over = RoutineOver(store: store, place: place, page: page, shelf: shelf, margin: margin) {
            over
        } else {
            sheet
        }
    }

    private var sheet: some View {
        VStack(spacing: 6) {
            VStack(spacing: 2) {
                if showsName {
                    RoutineName(store: store, title: page.document.title, size: 36, back: close)
                }
                RoutineSummary(page: page, showsBadge: showsName)
                if shelf.isNewerInHevy, store.answeredID != page.document.id {
                    NewerInHevyBand { place.showOver(.hevysVersion) }.padding(.top, 6)
                }
            }
            .padding(.horizontal, margin)
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 0) {
                        RoutineCards(page: page, gap: sizes.gap, move: { store.move(exercise: $0, to: $1) }) { exercise, isLifted, grip in
                            card(exercise, isLifted, grip)
                        }
                        if !exercises.isEmpty { AddExercisesButton { place.addToRoutine() }.padding(.top, page.document.exercises.isEmpty ? 0 : 8) }
                        RoutineFoot(store: store, place: place, page: page, shelf: shelf, close: close).padding(.top, 14)
                    }
                    .padding(EdgeInsets(top: 4, leading: margin, bottom: 150, trailing: margin))
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: place.routineExercise) { _, open in
                    if let open { withAnimation(.easeOut(duration: 0.32)) { reader.scrollTo(open, anchor: .top) } }
                }
                .onChange(of: place.panel) { _, panel in
                    // The sheet is at the foot, and the set it changes stays in sight above it.
                    if let row = panel?.row { withAnimation(.easeOut(duration: 0.26)) { reader.scrollTo(row.row, anchor: UnitPoint(x: 0.5, y: 0.3)) } }
                }
            }
        }
        .overlay(alignment: .bottom) {
            if !isOpen, !page.document.exercises.isEmpty {
                Button(button.title, action: button.press)
                    .buttonStyle(TrainStartButtonStyle(height: 60, text: 24))
                    .modifier(WaitingButton(isBusy: button.isBusy))
                    .accessibilityIdentifier("train.start")
                    .padding(EdgeInsets(top: 20, leading: margin, bottom: 8, trailing: margin))
                    .background {
                        LinearGradient(stops: [.init(color: IronroadStyle.background.opacity(0), location: 0),
                                               .init(color: IronroadStyle.background, location: 0.26)], startPoint: .top, endPoint: .bottom)
                            .ignoresSafeArea(edges: .bottom)
                    }
            }
        }
        .modifier(RoutinePanels(store: store, place: place, page: page))
        .containerIdentifier("train.routine-page")
    }

    private func card(_ exercise: RoutineDocument.Exercise, _ isLifted: Bool, _ grip: AnyGesture<Void>) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10), isThis = place.routineExercise == exercise.id
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                RoutineExerciseRow(facts: .init(exercise: exercise, page: page), sizes: sizes) { place.openExercise(exercise.id) }
                if isThis {
                    Button { place.closeExercise() } label: {
                        TrainChevron().stroke(IronroadStyle.muted, lineWidth: 2.5)
                            .frame(width: 14, height: 7)
                            .rotationEffect(.degrees(180))
                            .frame(width: 44, height: sizes.row)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("train.routine.shut")
                } else if !isOpen, page.document.exercises.count > 1 {
                    RoutineGrip(sizes: sizes).highPriorityGesture(grip)
                }
            }
            if isThis {
                RoutineSets(store: store, place: place, page: page, exercise: exercise, sizes: sizes,
                            swap: exercises.isEmpty ? nil : { place.panel = .swap(exercise.id) })
                    .padding(EdgeInsets(top: 0, leading: 10, bottom: 10, trailing: 10))
            }
        }
        .background(isLifted ? TrainPalette.lifted : isThis ? TrainPalette.openCard : TrainPalette.card, in: shape)
        .overlay { shape.strokeBorder(isThis ? IronroadStyle.phoneBronze : TrainPalette.edge, lineWidth: isThis ? 2 : 1) }
    }
}

/// The app's one list of exercises, for a routine: to add from, or for another
/// in the place of one.
struct RoutineList: View {
    let store: RoutineStore
    let own: TrainExerciseListStore
    let place: TrainPlace
    let page: RoutineStore.Page
    let list: ExerciseListPresentation
    let isPad: Bool
    let close: () -> Void

    @MainActor
    static func presentation(_ page: RoutineStore.Page, _ place: TrainPlace, _ exercises: [TrainExerciseListing]) -> ExerciseListPresentation? {
        let choice: ExerciseListPresentation.Choice? = switch place.panel {
        case .swap(let id) where page.document.exercises.contains { $0.id == id }: .swap(id)
        case .addExercises: .add
        default: nil
        }
        guard let choice, !exercises.isEmpty else { return nil }
        return ExerciseListPresentation(choice: choice, workout: page.plan.workout, exercises: exercises, isRoutine: true)
    }

    var body: some View {
        ExerciseListScreen(list: list, store: own, place: place, isPad: isPad, cancel: {
            place.panel = nil
            // Nothing was put in it, so there is no routine to show.
            if page.document.exercises.isEmpty, page.document.revision == 0 { close() }
        }, remove: {
            guard let leaving = list.leaving else { return }
            place.closeExercise()
            store.remove(exercise: leaving.id)
        }, choose: { chosen in
            place.panel = nil
            guard let leaving = list.leaving else { return store.add(chosen) }
            if let new = chosen.first.flatMap({ store.swap(exercise: leaving.id, for: $0) }) {
                place.routineSet = nil
                place.routineExercise = new
            }
        }, corrected: { store.call(exercise: $0.id, $0.title) })
        .id(list.leaving?.id)
    }
}

/// What stands over a routine's page, if anything does: the folders it can go
/// into, or Hevy's newer version of it.
struct RoutineOver: View {
    let store: RoutineStore
    let place: TrainPlace
    let page: RoutineStore.Page
    let shelf: RoutineShelf
    let margin: CGFloat
    private let isHevys: Bool

    init?(store: RoutineStore, place: TrainPlace, page: RoutineStore.Page, shelf: RoutineShelf, margin: CGFloat) {
        switch place.panel {
        case .folders: isHevys = false
        case .hevysVersion: isHevys = true
        default: return nil
        }
        (self.store, self.place, self.page, self.shelf, self.margin) = (store, place, page, shelf, margin)
    }

    var body: some View {
        if isHevys {
            HevyVersionPage(store: store, page: page, margin: margin) { place.panel = nil }
        } else {
            RoutineFolderPicker(store: store, title: page.document.title, shelf: shelf, margin: margin) { place.panel = nil }
        }
    }
}

/// Below a routine's exercises: where it is kept, and its end. A ready-made one
/// is kept nowhere until it is the player's own.
struct RoutineFoot: View {
    let store: RoutineStore
    let place: TrainPlace
    let page: RoutineStore.Page
    let shelf: RoutineShelf
    var isPad = false
    let close: () -> Void

    var body: some View {
        // Side by side on iPad, unless its column is too narrow for both.
        if isPad {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) { actions }
                VStack(spacing: 0) { actions }
            }
        } else {
            VStack(spacing: 0) { actions }
        }
    }

    @ViewBuilder private var actions: some View {
        if shelf.folders != nil, !StarterRoutines.isStarter(page.document.id), !page.document.exercises.isEmpty {
            Button { place.showOver(.folders) } label: {
                Text(WorkoutLogCopy.moveToFolder)
                    .font(IronroadStyle.gameFont(size: 20))
                    .foregroundStyle(IronroadStyle.cream)
                    .fixedSize()
                    .padding(.horizontal, 16)
                    .frame(height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("train.routine.move")
        }
        RoutineDelete(store: store, close: close)
    }
}

/// It asks nothing first: Undo stands on the list it goes back to.
struct RoutineDelete: View {
    let store: RoutineStore
    let close: () -> Void
    @State private var isAsking = false

    var body: some View {
        Button {
            guard !isAsking else { return }
            isAsking = true
            Task {
                if await store.delete() { close() }
                isAsking = false
            }
        } label: {
            Text(WorkoutLogCopy.deleteRoutine)
                .font(IronroadStyle.gameFont(size: 20))
                .foregroundStyle(TrainPalette.failure)
                .fixedSize()
                .padding(.horizontal, 16)
                .frame(height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.routine.delete")
    }
}

/// The weight of a set, its type, or a distance and a time, on a sheet that
/// comes up from the foot of the sets. A tap anywhere above closes it.
struct RoutinePanels: ViewModifier {
    let store: RoutineStore
    let place: TrainPlace
    let page: RoutineStore.Page
    @State private var keyboardRoom: CGFloat = 0
    @Environment(\.shellLayout) private var shellLayout

    func body(content: Content) -> some View {
        let sheet = sheet
        content
            .overlay {
                ZStack(alignment: .bottom) {
                    if let sheet {
                        Color.black.opacity(sheet.isKind ? 0.72 : 0.001)
                            .ignoresSafeArea()
                            .contentShape(Rectangle())
                            .onTapGesture { place.panel = nil }
                            .accessibilityIdentifier("train.panel.scrim")
                            .transition(.opacity)
                        VStack(spacing: 0) {
                            if !sheet.isKind { Capsule().fill(TrainPalette.quietEdge).frame(width: 44, height: 5).padding(.top, 10) }
                            sheet.content
                        }
                        .padding(.bottom, sheet.isKind ? 0 : 14)
                        .frame(maxWidth: 402)
                        .background {
                            let shape = UnevenRoundedRectangle(topLeadingRadius: sheet.isKind ? 22 : 0, topTrailingRadius: sheet.isKind ? 22 : 0)
                            shape.fill(sheet.isKind ? IronroadStyle.phoneBronze : TrainPalette.quietEdge)
                                .overlay { shape.fill(TrainPalette.foot).padding(.top, sheet.isKind ? 2 : 1) }
                                .ignoresSafeArea(edges: .bottom)
                        }
                        // The iPad's shell stands still under a keyboard.
                        .padding(.bottom, shellLayout.style == .pad ? keyboardRoom : 0)
                        .transition(.move(edge: .bottom))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .animation(.easeOut(duration: 0.26), value: sheet == nil)
            }
            .padKeyboardRoom($keyboardRoom)
    }

    private struct Sheet {
        let isKind: Bool
        let content: AnyView
    }

    private var sheet: Sheet? {
        guard let panel = place.panel, let row = panel.row, let exercise = page.document.exercises.first(where: { $0.id == row.block }),
              let index = exercise.sets.firstIndex(where: { $0.id == row.row }) else { return nil }
        let figures = page.figures(exercise), set = exercise.sets[index].set
        func change(_ field: RoutineEdits.Field) { store.change(field, set: row.row, of: row.block) }
        switch panel {
        case .weight:
            let load = PlateRule.load(set.weightKilograms, templateID: exercise.templateID, title: exercise.title, mark: figures?.mark,
                                      entryKind: figures?.entryKind ?? .weighted)
            return Sheet(isKind: false, content: AnyView(
                // The number keys take the bar's room, as in a workout.
                WeightPanel(kilograms: set.weightKilograms, kind: figures?.entryKind ?? .weighted, mark: figures?.mark, place: place, isCard: false,
                            load: load, barScale: load.map { !$0.isLighterThanBar } == true && place.typed == nil ? 2 : nil) {
                    change(.weight($0))
                }))
        case .kind:
            return Sheet(isKind: true, content: AnyView(
                SetKindPanel(kinds: exercise.sets.map(\.set.kind), index: index, isCard: false, choose: { kind in
                    place.panel = nil
                    change(.kind(kind))
                }, remove: {
                    place.panel = nil
                    store.removeSet(row.row, of: row.block)
                })))
        case .entry(_, let field):
            return Sheet(isKind: false, content: AnyView(
                TypedEntryPanel(field: field, set: set, place: place, isCard: false, keepDistance: { change(.metres($0)) },
                                keepTime: { change(.seconds($0)) })))
        case .typedHold, .discard, .swap, .addExercises, .folders, .hevysVersion:
            return nil
        }
    }
}

/// iPhone: a routine has the whole screen, as a workout has, and stands under it.
/// It is the same page from the week and from TRAIN.
struct RoutineHost: ViewModifier {
    let store: LiveWorkoutStore
    let place: TrainPlace
    let forecast: XPForecastPhoneStore
    let plan: PlanPlace
    let isPhone: Bool

    func body(content: Content) -> some View {
        content
            .onChange(of: plan.isOpen) { _, isOpen in
                if !isOpen, !isPhone, place.isPageOpenInPlan { place.closeRoutine(store, forecast) }
            }
            .overlay {
                ZStack {
                    if isPhone, place.isPageOpen {
                        page
                            .padding(.top, 2)
                            .overlay(alignment: .bottom) { UndoStrip(store: store.routines).padding(.horizontal, 16).padding(.bottom, 96) }
                            .background { IronroadStyle.background.ignoresSafeArea() }
                            .transition(.move(edge: .trailing))
                    }
                }
                .animation(.easeOut(duration: 0.26), value: place.isPageOpen)
            }
            // Deleted here, or on another device while it was open.
            .onChange(of: store.routines.page == nil) { _, isGone in
                if isGone, place.isRoutineOpen { place.closeRoutine(store) }
            }
    }

    @ViewBuilder
    private var page: some View {
        let close = { place.closeRoutine(store, forecast) }
        if let past = place.pastPage {
            PastWorkoutPage(store: store, page: past, button: place.button(store, forecast, plan), margin: 16,
                            press: { place.pressPast($0, store, forecast, plan) }, close: close)
        } else if let page = store.routines.page {
            RoutinePage(store: store.routines, own: store.exerciseList, place: place, page: page, shelf: RoutineShelf(store.home, page.document),
                        exercises: store.exerciseList.exercises, showsName: true, margin: 16, button: place.button(store, forecast, plan), close: close)
        } else {
            // Never read here, and no signal yet.
            VStack(spacing: 20) {
                RoutineName(store: store.routines, title: place.routineTitle(store), size: 36, back: close)
                TrainProblemNotice(store: store)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}

extension TrainPlace {
    /// Over a routine's page, whose open exercise is shut first.
    func showOver(_ panel: Panel) {
        closeExercise()
        self.panel = panel
    }

    func addToRoutine() {
        closeExercise()
        panel = .addExercises
    }

    /// A row of the list, in full: from TRAIN, or for `day` of the week.
    func open(_ row: ChooserModel.Row, _ store: LiveWorkoutStore, for day: Date? = nil) {
        if isRoutineOpen { closeRoutine(store) }
        leaveLook(store)
        closeExercise()
        planningDay = day
        if case .routine(let id) = row.id {
            openRoutine(id, store)
        } else {
            pastPage = PastPage(start: .init(row.id), title: row.title)
        }
    }

    func openRoutine(_ id: String, _ store: LiveWorkoutStore) {
        openedRoutineID = id
        isRoutineOpen = true
        store.openRoutine(id)
    }

    /// By its card until it has been read.
    func routineTitle(_ store: LiveWorkoutStore) -> String {
        store.routines.page?.document.title ?? store.home?.routines.first { $0.routineID == openedRoutineID }?.title ?? ""
    }

    /// Straight to the exercises: it is named by what is put in it.
    func makeRoutine(_ store: LiveWorkoutStore, for day: Date? = nil) {
        Task {
            guard await store.newRoutine() else { return }
            lookedAtID = nil
            closeExercise()
            pastPage = nil
            openedRoutineID = nil
            planningDay = day
            panel = .addExercises
            isRoutineOpen = true
        }
    }

    /// What the page's button says and does: START, or for a day of the week that is planned.
    func button(_ store: LiveWorkoutStore, _ forecast: XPForecastPhoneStore? = nil, _ plan: PlanPlace? = nil) -> RoutineButton {
        guard let planningDay, let forecast, let plan else {
            return RoutineButton(title: WorkoutLogCopy.start) { self.startRoutine(store) }
        }
        // What is ticked in the list goes too, and it says how many that makes.
        var going = othersTicked(forecast)
        if let opened = row(store) { going.insert(opened) }
        return RoutineButton(title: ChooserCopy.add(going.count, to: planningDay, in: forecast.calendar), isBusy: isAddingToWeek || forecast.isSaving) {
            Task { await self.addToWeek(store, forecast, plan) }
        }
    }

    func pressPast(_ payload: TrainStartPayload, _ store: LiveWorkoutStore, _ forecast: XPForecastPhoneStore? = nil, _ plan: PlanPlace? = nil) {
        if planningDay != nil, let forecast, let plan {
            Task { await addToWeek(store, forecast, plan) }
        } else if (try? store.start(payload)) != nil {
            isWorkoutOpen = true
            closeRoutine(store)
        }
    }

    /// "Add to Monday": the page's own, as it is now, goes into the week with
    /// whatever is ticked in the list, and the week is what it goes back to.
    func addToWeek(_ store: LiveWorkoutStore, _ forecast: XPForecastPhoneStore, _ plan: PlanPlace) async {
        guard let day = planningDay, let opened = row(store), !isAddingToWeek, !forecast.isSaving else { return }
        isAddingToWeek = true
        defer { isAddingToWeek = false }
        await store.routines.settle()
        // It may have been left, or be gone from the library, while its last change was on its way.
        guard row(store) == opened, !forecast.isSaving else { return }
        forecast.ticked = othersTicked(forecast)
        await plan.add(opened, to: day, in: forecast)
        if row(store) == opened { closeRoutine(store, forecast) }
    }

    /// The page that is open, by its row in the week's list.
    private func row(_ store: LiveWorkoutStore) -> ChooserPick? {
        if case .pastSession(let id)? = pastPage?.start { return .pastSession(id) }
        return store.routines.page.map { .routine($0.document.id) }
    }

    /// What is ticked besides the page that is open, which may have been ticked
    /// by the name it had before it was changed.
    private func othersTicked(_ forecast: XPForecastPhoneStore) -> Set<ChooserPick> {
        var ticked = forecast.ticked
        if let openedRoutineID { ticked.remove(.routine(openedRoutineID)) }
        return ticked
    }

    /// The list has one name or the other, by whether it has been read since.
    private func keepTick(on old: String, as new: String) {
        if ticked?.contains(.routine(old)) == true { ticked = [.routine(new), .routine(old)] }
    }

    /// LOOK on the card: Hevy's newer version in its place, and the list and START where they are.
    func look(at id: String, _ store: LiveWorkoutStore) {
        lookedAtID = id
        store.openRoutine(id)
    }

    /// Back to the card, which has Hevy's name for it once Hevy's was taken.
    func leaveLook(_ store: LiveWorkoutStore) {
        guard let old = lookedAtID else { return }
        lookedAtID = nil
        if let new = store.routines.page?.document.id, new != old { keepTick(on: old, as: new) }
        store.routines.close()
    }

    func closeRoutine(_ store: LiveWorkoutStore, _ forecast: XPForecastPhoneStore? = nil) {
        // Its own version has another name than the one it was opened by, and a
        // new one is what the player means to do next.
        if isRoutineOpen, let id = store.routines.page?.document.id, id != openedRoutineID {
            if planningDay != nil {
                if let opened = openedRoutineID, let forecast, forecast.pickedRoutineIDs.remove(opened) != nil { forecast.pickedRoutineIDs.insert(id) }
            } else if let opened = openedRoutineID {
                keepTick(on: opened, as: id)
            } else {
                ticked = [.routine(id)]
            }
        }
        isRoutineOpen = false
        openedRoutineID = nil
        planningDay = nil
        pastPage = nil
        closeExercise()
        store.routines.close()
    }

    /// START on a routine's page: with the newest change, whether or not the
    /// server has it. A workout already going is opened instead.
    func startRoutine(_ store: LiveWorkoutStore) {
        guard let start = store.routines.page?.start, (try? store.start(start)) != nil else { return }
        closeRoutine(store)
        isWorkoutOpen = true
    }
}
