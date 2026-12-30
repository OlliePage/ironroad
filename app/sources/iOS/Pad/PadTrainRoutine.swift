import IronroadCore
import SwiftUI

/// A routine on an iPad with room for two columns: its exercises, what it pays
/// and START at the left, and the sets of the chosen one at the right.
struct PadTrainRoutine: View {
    let store: RoutineStore
    let own: TrainExerciseListStore
    let place: TrainPlace
    let page: RoutineStore.Page
    let shelf: RoutineShelf
    let exercises: [TrainExerciseListing]
    let layout: TrainPageLayout
    let button: RoutineButton
    let close: () -> Void

    private var sizes: RoutineSizes { .pad(work: layout.work.size) }
    /// The one a row was tapped for. Without one the right side has every
    /// exercise, or the first one's sets where there is no list to show.
    private var chosen: RoutineDocument.Exercise? {
        page.document.exercises.first { $0.id == place.routineExercise } ?? (exercises.isEmpty ? page.document.exercises.first : nil)
    }

    var body: some View {
        HStack(alignment: .top, spacing: layout.work.minX - (layout.exercises?.maxX ?? 0)) {
            left.frame(width: layout.exercises?.width)
            ZStack {
                if case .swap = place.panel, let list = RoutineList.presentation(page, place, exercises) {
                    RoutineList(store: store, own: own, place: place, page: page, list: list, isPad: true, close: close)
                } else if let over = RoutineOver(store: store, place: place, page: page, shelf: shelf, margin: 0) {
                    over
                } else if let chosen {
                    sets(chosen).id(chosen.id)
                } else if !exercises.isEmpty {
                    ExerciseListScreen(list: .init(choice: .add, workout: page.plan.workout, exercises: exercises, isRoutine: true),
                                       store: own, place: place, isPad: true,
                                       cancel: {}, remove: {}, choose: { _ in }, toggle: toggle, corrected: { store.call(exercise: $0.id, $0.title) })
                        // Its own margin is the page's here.
                        .padding(.horizontal, -16)
                }
            }
            .modifier(RoutinePanels(store: store, place: place, page: page))
        }
        .containerIdentifier("train.routine-page")
    }

    /// In at the end, or the last of it out again with its Undo.
    private func toggle(_ listing: TrainExerciseListing) {
        if let here = page.document.exercises.last(where: { $0.templateID == listing.id }) {
            store.remove(exercise: here.id)
        } else {
            store.add([listing])
        }
    }

    private var left: some View {
        VStack(spacing: 12) {
            if shelf.isNewerInHevy, store.answeredID != page.document.id {
                NewerInHevyBand { place.showOver(.hevysVersion) }
            }
            ScrollView {
                VStack(spacing: 4) {
                    RoutineCards(page: page, gap: sizes.gap, move: { store.move(exercise: $0, to: $1) }) { exercise, isLifted, grip in
                        row(exercise, isLifted, grip)
                    }
                    if chosen != nil, !exercises.isEmpty {
                        AddExercisesButton(height: 50) { place.closeExercise() }.padding(.top, 4)
                    } else if !page.document.exercises.isEmpty {
                        RoutineFoot(store: store, place: place, page: page, shelf: shelf, isPad: true, close: close)
                    }
                }
            }
            .scrollIndicators(.hidden)
            if !page.document.exercises.isEmpty {
                #if DEBUG
                if AppraisalReview.enabled && TrainFixture.board == .padPlan { AppraisalWatchLink() }
                #endif
                summary
                Button(button.title, action: button.press)
                    .buttonStyle(TrainStartButtonStyle(height: 60, text: 24))
                    .accessibilityIdentifier("train.start")
            }
        }
    }

    private func row(_ exercise: RoutineDocument.Exercise, _ isLifted: Bool, _ grip: AnyGesture<Void>) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9), isChosen = exercise.id == chosen?.id
        let hasGrip = page.document.exercises.count > 1 && (chosen == nil || exercises.isEmpty)
        return HStack(spacing: 0) {
            RoutineExerciseRow(facts: .init(exercise: exercise, page: page), sizes: sizes, isChosen: isChosen, isLast: !hasGrip) {
                place.panel = nil
                place.routineSet = nil
                place.routineExercise = exercise.id
            }
            if hasGrip { RoutineGrip(sizes: sizes).highPriorityGesture(grip) }
        }
        .background(isLifted ? TrainPalette.lifted : TrainPalette.card, in: shape)
        .overlay { shape.strokeBorder(isChosen ? IronroadStyle.figure : TrainPalette.edge, lineWidth: isChosen ? 2 : 1) }
    }

    private var summary: some View {
        let plan = page.plan, skills = Array(plan.skills.prefix(3)), most = skills.first?.xp ?? 0
        return VStack(spacing: 9) {
            HStack(spacing: 8) {
                RoutineSize(page: page, size: 20)
                Spacer(minLength: 0)
                if plan.total >= 0.5 {
                    CountingXP(xp: plan.total, isPartial: plan.isPartial, size: 30)
                        .animation(.easeOut(duration: 0.4), value: plan.total)
                        .accessibilityIdentifier("train.routine.total")
                }
            }
            ForEach(skills, id: \.skill) { skill, xp in
                HStack(spacing: 10) {
                    SkillIcon(skill: skill).frame(width: 38, height: 38)
                    VStack(spacing: 4) {
                        HStack {
                            Text(skill.displayName)
                                .font(IronroadStyle.gameFont(size: 20))
                                .foregroundStyle(IronroadStyle.cream)
                            Spacer(minLength: 8)
                            if xp > 0 { CountingXP(xp: xp, isPartial: false, size: 20).animation(.easeOut(duration: 0.4), value: xp) }
                        }
                        if most > 0 { RoutineBar(share: xp / most, height: 8) }
                    }
                }
            }
        }
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14))
        .background {
            let shape = RoundedRectangle(cornerRadius: 8)
            shape.fill(TrainPalette.card.opacity(0.93)).overlay { shape.strokeBorder(TrainPalette.edge) }
        }
    }

    private func sets(_ exercise: RoutineDocument.Exercise) -> some View {
        let facts = RoutineExerciseFacts(exercise: exercise, page: page)
        return ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: 0) {
                    HStack(spacing: 16) {
                        TrainExerciseArt(templateID: exercise.templateID).frame(width: sizes.isLow ? 90 : 100, height: sizes.isLow ? 90 : 100)
                        VStack(alignment: .leading, spacing: 0) {
                            IronroadStyle.wordsText(facts.name, size: 34).foregroundStyle(IronroadStyle.cream)
                            IronroadStyle.wordsText(facts.words, size: 26).foregroundStyle(IronroadStyle.muted)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        if let xp = facts.xpWords {
                            IronroadStyle.numberText(xp, size: 40)
                                .font(IronroadStyle.gameFont(size: 40))
                                .foregroundStyle(IronroadStyle.figure)
                                .fixedSize()
                        }
                    }
                    .frame(minHeight: sizes.isLow ? 92 : 104)
                    RoutineSets(store: store, place: place, page: page, exercise: exercise, sizes: sizes,
                                swap: exercises.isEmpty ? nil : { place.panel = .swap(exercise.id) })
                }
                .padding(.bottom, sizes.isLow ? 6 : 20)
            }
            .scrollIndicators(.hidden)
            .onChange(of: place.panel) { _, panel in
                if let row = panel?.row { withAnimation(.easeOut(duration: 0.26)) { reader.scrollTo(row.row, anchor: UnitPoint(x: 0.5, y: 0.3)) } }
            }
        }
    }
}
