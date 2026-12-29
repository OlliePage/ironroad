import IronroadCore
import SwiftUI

/// The open workout, with what was opened in it beside it. A workout with
/// nothing to open takes the inspector's room as well.
struct PadLogWorkout: View {
    let summary: WorkoutSummaryPayload
    @ObservedObject var settings: ConnectionSettings
    let place: LogPlace
    @ObservedObject var model: PhoneWorkoutDetailViewModel
    let xpFinalizationRevision: Int
    let outcomeInbox: PhoneOutcomeInbox?
    let layout: LogPageLayout
    let height: CGFloat
    @Environment(\.logLook) private var look

    private var whole: CGFloat { layout.workout(hasInspector: false) }

    /// What the inspector will hold, guessed from the list until the workout
    /// has been read so that nothing moves when it has.
    private var listsExercises: Bool {
        if let detail = model.detail { return detail.listsExercises }
        return model.errorMessage == nil && summary.detailsAvailable && summary.exerciseCount > 0
    }

    private var firstExercise: Int? {
        listsExercises ? model.detail?.exercises.map(\.index).min() : nil
    }

    private var hasInspector: Bool {
        layout.columns == .three && (listsExercises || place.selection.part != nil)
    }

    private var inspected: LogRoute? {
        if case .skill(let skill) = place.selection.part { return .skill(workout: summary.id, skill) }
        return place.selection.exercise(first: firstExercise).map { .exercise(workout: summary.id, $0, under: nil) }
    }

    var body: some View {
        let width = layout.workout(hasInspector: hasInspector)
        ZStack(alignment: .topLeading) {
            pane(width: width)
            workout(width: width)
            if hasInspector {
                pane(width: layout.inspector).offset(x: width + layout.gap)
                inspector.offset(x: width + layout.gap)
            }
        }
        // A drop opened here takes the workout's place, and gives it back as
        // it was.
        .opacity(place.drop == nil ? 1 : 0)
        .allowsHitTesting(place.drop == nil)
        .background(alignment: .leading) { if place.drop != nil { pane(width: whole) } }
        .frame(width: whole, height: height, alignment: .topLeading)
        // It stands beside its row, so what changes the one changes the other.
        .onChange(of: summary) { Task { await model.refresh() } }
    }

    /// The pane is drawn apart from what stands in it: the page reaches over
    /// the gap for a chosen row's neck, and the outline must not follow.
    private func pane(width: CGFloat) -> some View {
        Color.clear.padWorkPane(padding: 0).frame(width: width, height: height)
    }

    private func workout(width: CGFloat) -> some View {
        let sides = PadLogColumn.sides(isCompact: layout.isCompact)
        let opensBeside = layout.columns == .three
        let look = look
            .with(\.width, width - 2 * sides)
            .with(\.picture, picture)
            .with(\.neck, hasInspector ? sides + layout.gap : nil)
            .with(\.firstExercise, opensBeside ? firstExercise : nil)
        return PadDetailStack(
            path: opensBeside ? .constant([]) : Bindable(place).partRoutes,
            depth: layout.columns == .one ? PhoneShellNavigationDepth.root : PhoneShellNavigationDepth.firstPush
        ) {
            VStack(spacing: 0) {
                if layout.columns == .one { PhonePanelBackRow { place.closeWorkout() } }
                PhoneWorkoutDetailScreen(summary: summary, settings: settings,
                                         xpFinalizationRevision: xpFinalizationRevision,
                                         outcomeInbox: outcomeInbox, viewModel: model)
            }
            .preference(key: PhoneShellNavigationDepthPreferenceKey.self, value: layout.columns == .one
                ? PhoneShellNavigationDepth.firstPush : PhoneShellNavigationDepth.root)
        } destination: { route in
            LogInnerPage(route: route, model: model)
        }
        .contentMargins(.bottom, 0, for: .scrollContent)
        .environment(\.logLook, look)
        .frame(width: hasInspector ? width + layout.reach : width, height: height - 2 * PadPanes.outlineWidth)
        .offset(y: PadPanes.outlineWidth)
        .zIndex(hasInspector ? 2 : 0)
    }

    private var picture: CGFloat {
        if layout.columns != .three { return whole >= 440 ? 96 : 64 }
        return (model.detail?.presentableNewBests.isEmpty ?? true) && FinishRecordGroup.shortfalls(model.detail).isEmpty ? 64 : 48
    }

    private var inspector: some View {
        let sides = PadLogColumn.sides(isCompact: layout.isCompact)
        return PadDetailStack(
            path: Binding(
                get: { Array(place.partRoutes.dropFirst()) },
                set: { if $0.isEmpty, place.selection.sourceExercise != nil { place.closeSource() } }
            ),
            depth: PhoneShellNavigationDepth.secondPush
        ) {
            VStack(spacing: 0) {
                // Beside a workout that lists nothing, it can be put away again.
                if !listsExercises, model.detail != nil { PhonePanelBackRow { place.closePart() } }
                if let inspected {
                    LogInnerPage(route: inspected, model: model).id(inspected)
                } else {
                    ProgressView().tint(IronroadStyle.figure).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        } destination: { route in
            LogInnerPage(route: route, model: model)
        }
        .contentMargins(.bottom, 0, for: .scrollContent)
        .environment(\.logLook, look
            .with(\.width, layout.inspector - 2 * sides)
            .with(\.picture, layout.isCompact ? 64 : 96)
            .with(\.neck, nil))
        .frame(width: layout.inspector, height: height - 2 * PadPanes.outlineWidth)
        .offset(y: PadPanes.outlineWidth)
        .containerIdentifier("pad.log.inspector")
    }
}
