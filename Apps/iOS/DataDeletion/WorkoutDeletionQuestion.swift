import IronroadCore
import SwiftUI

/// What the Log's Delete opens, on an iPhone and on an iPad: all that the workout
/// takes with it, and one button that does it.
struct WorkoutDeletionQuestion: ViewModifier {
    @ObservedObject var store: WorkoutDeletionStore
    /// The server has it no more.
    let deleted: (String) -> Void

    /// The workout that is asked about. Closing its page keeps the workout.
    private var subject: Binding<WorkoutDeletionStore.Subject?> {
        Binding(get: { store.isAskingAboutOne ? store.subject : nil }, set: { if $0 == nil { store.keep() } })
    }

    func body(content: Content) -> some View {
        content
            .inFrameDetail(item: subject, identifier: "phone.workout.deletion", title: { _ in "" }, hasOwnBack: true) { _ in
                WorkoutDeletionPage(store: store)
            }
            .onChange(of: store.stage) { _, stage in
                guard stage == .done, case .one(let id)? = store.subject else { return }
                store.keep()
                deleted(id)
            }
    }
}

private struct WorkoutDeletionPage: View {
    @ObservedObject var store: WorkoutDeletionStore

    var body: some View {
        VStack(spacing: 0) {
            // While it is being deleted, `keep` leaves the page open.
            PhonePanelBackRow { store.keep() }
            // The buttons follow the losses, so a long list is read on the way to them.
            // The shell gives every scrolling page its room at the foot.
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let problem = store.problem {
                        PadSettingsWords(problem, colour: IronroadStyle.decayText).accessibilityIdentifier("phone.workout.deletion.problem")
                    }
                    words
                    VStack(spacing: 10) { buttons }.padding(.top, 10)
                }
                .padding(EdgeInsets(top: 8, leading: 20, bottom: 16, trailing: 20))
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    @ViewBuilder
    private var words: some View {
        switch store.stage {
        case .closed, .done: EmptyView()
        case .asking: PadSettingsWords(WorkoutDeletionCopy.workingItOut, colour: IronroadStyle.muted)
        case .deleting: PadSettingsWords(DataDeletionCopy.deleting, colour: IronroadStyle.muted)
        case .question(.one(let answer)): losses(WorkoutDeletionCopy.question(answer))
        case .question(.hidden): EmptyView()
        }
    }

    @ViewBuilder
    private func losses(_ question: WorkoutDeletionCopy.Question) -> some View {
        IronroadStyle.wordsText(question.title, size: 24)
            .foregroundStyle(IronroadStyle.figure)
            .fixedSize(horizontal: false, vertical: true)
        IronroadStyle.numberText(question.xp, size: 26)
            .foregroundStyle(IronroadStyle.decayText)
            .accessibilityIdentifier("phone.workout.deletion.xp")
        ForEach(question.lines, id: \.self) { PadSettingsWords($0) }
    }

    @ViewBuilder
    private var buttons: some View {
        switch store.stage {
        case .question:
            Button(WorkoutDeletionCopy.deleteIt) { Task { await store.delete() } }
                .buttonStyle(SettingsButtonStyle())
                .accessibilityIdentifier("phone.workout.deletion.confirm")
            Button(WorkoutDeletionCopy.keepIt) { store.keep() }
                .buttonStyle(SettingsButtonStyle(weight: .quiet))
                .accessibilityIdentifier("phone.workout.deletion.keep")
        case .closed:
            Button(WorkoutDeletionCopy.askAgain) { if let subject = store.subject { Task { await store.ask(subject) } } }
                .buttonStyle(SettingsButtonStyle())
                .accessibilityIdentifier("phone.workout.deletion.again")
            Button(WorkoutDeletionCopy.close) { store.keep() }
                .buttonStyle(SettingsButtonStyle(weight: .quiet))
                .accessibilityIdentifier("phone.workout.deletion.close")
        case .asking, .deleting, .done: EmptyView()
        }
    }
}

/// In Settings, and only where the server still keeps workouts that the Log hid
/// when they were deleted. It says how many. Nothing goes unless the player asks
/// for it here and then says yes.
struct HiddenWorkoutsDeletion: View {
    @StateObject private var store: WorkoutDeletionStore

    init(settings: ConnectionSettings) { _store = StateObject(wrappedValue: WorkoutDeletionStore(settings: settings)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let hidden = store.hidden {
                if let problem = store.problem {
                    PadSettingsWords(problem, colour: IronroadStyle.decayText).accessibilityIdentifier("settings.data.hidden-workouts.problem")
                }
                switch store.stage {
                case .closed:
                    PadSettingsWords(WorkoutDeletionCopy.hiddenBefore, colour: IronroadStyle.muted)
                    PadSettingsWords(WorkoutDeletionCopy.hidden(hidden))
                    PadSettingsLink(words: WorkoutDeletionCopy.openHidden(hidden)) { Task { await store.ask(.hidden) } }
                        .accessibilityIdentifier("settings.data.hidden-workouts.open")
                case .asking: PadSettingsWords(DataDeletionCopy.workingItOut, colour: IronroadStyle.muted)
                case .question: question(hidden)
                case .deleting: PadSettingsWords(DataDeletionCopy.deleting, colour: IronroadStyle.muted)
                case .done:
                    PadSettingsWords(WorkoutDeletionCopy.doneHidden(hidden)).accessibilityIdentifier("settings.data.hidden-workouts.done")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task { await store.countHidden() }
    }

    @ViewBuilder
    private func question(_ hidden: HiddenWorkoutsPayload) -> some View {
        ForEach(WorkoutDeletionCopy.questionHidden(hidden), id: \.self) { PadSettingsWords($0) }
        Button(WorkoutDeletionCopy.confirmHidden(hidden)) { Task { await store.delete() } }
            .buttonStyle(SettingsButtonStyle())
            .accessibilityIdentifier("settings.data.hidden-workouts.confirm")
        Button(WorkoutDeletionCopy.keepHidden(hidden)) { store.keep() }
            .buttonStyle(SettingsButtonStyle(weight: .quiet))
            .accessibilityIdentifier("settings.data.hidden-workouts.keep")
    }
}
