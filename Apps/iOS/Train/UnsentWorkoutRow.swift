import IronroadCore
import SwiftUI

/// The finished workouts that have not reached the server, over the Log's own
/// rows. Once one is paid its ordinary row takes its place.
struct UnsentWorkoutRows: View {
    /// The Log's rows. One that is among them is not shown a second time.
    let logged: [WorkoutSummaryPayload]
    var insets = EdgeInsets()
    @Environment(LiveWorkoutStore.self) private var store: LiveWorkoutStore?

    static func shown(_ unsent: [UnsentWorkout], logged: [String]) -> [UnsentWorkout] {
        // The newest first, as the Log is.
        unsent.filter { !logged.contains(LoggedWorkouts.workoutID(for: $0.id)) }.sorted { $0.endedAt > $1.endedAt }
    }

    var body: some View {
        UnsentRunRows(insets: insets)
        if let store {
            ForEach(Self.shown(store.unsent, logged: logged.map(\.id))) { unsent in
                UnsentWorkoutRow(unsent: unsent, store: store).listRowInsets(insets)
            }
            ForEach(store.unreadable) { UnreadableWorkoutNotice(unreadable: $0, store: store).listRowInsets(insets) }
        }
    }
}

/// At the head of Settings while a finished workout waits, because from there
/// somebody goes to delete the app, and no app can stop that.
struct NotSentYetNotice: View {
    let isPad: Bool
    @Environment(LiveWorkoutStore.self) private var store: LiveWorkoutStore?
    @Environment(LiveRun.self) private var run: LiveRun?

    /// One the server will never take is not among them.
    static func count(_ store: LiveWorkoutStore?, _ run: LiveRun?) -> Int {
        (store?.unsent.count { $0.setAsideReason == nil } ?? 0) + (run?.unsent.count { $0.setAsideReason == nil } ?? 0)
    }

    var body: some View {
        let count = Self.count(store, run)
        if count > 0 {
            let words = SettingsPreferenceLabel(title: WorkoutLogCopy.notSentYet(count), detail: WorkoutLogCopy.keepIronroad(count),
                                                icon: "arrow.up.circle")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.vertical, 15)
                .containerIdentifier("settings.not-sent-yet")
            if isPad { words.padSettingsStone().padding(.bottom, 14) } else { words.settingsSurface() }
        }
    }
}

/// One finished workout that has not been paid: that it waits, what is asked
/// about it, or why the server will not take it.
struct UnsentWorkoutRow: View {
    let unsent: UnsentWorkout
    let store: LiveWorkoutStore
    /// Asks once more, in the row itself, because no other copy of it exists.
    @State private var isRemoving = false

    var body: some View {
        UnpaidWorkoutCard(name: "train.unsent", id: unsent.id, title: unsent.title, startedAt: unsent.startedAt, endedAt: unsent.endedAt,
                          setCount: unsent.setCount, words: words) {
            if unsent.question != nil {
                HStack(spacing: 10) {
                    Button(WorkoutLogCopy.keepBoth) { answer(saveBoth: true) }
                        .buttonStyle(TrainQuietButtonStyle(height: 44, text: 20))
                        .accessibilityIdentifier("train.unsent.keep-both")
                    Button(WorkoutLogCopy.keepOne) { answer(saveBoth: false) }
                        .buttonStyle(TrainStartButtonStyle(height: 44, text: 20))
                        .accessibilityIdentifier("train.unsent.keep-one")
                }
            } else if unsent.setAsideReason != nil {
                RemoveUnsentButtons(name: "train.unsent", isRemoving: $isRemoving) { store.removeUnsent(unsent.id) }
            }
        }
    }

    private var words: String {
        if isRemoving { return WorkoutLogCopy.cannotBeBroughtBack(1) }
        if unsent.question != nil { return WorkoutLogCopy.alreadyInLog }
        return unsent.setAsideReason.map(FinishPresentation.reason) ?? WorkoutLogCopy.waitingToBeSent
    }

    private func answer(saveBoth: Bool) { Task { _ = await store.answer(unsent.id, saveBoth: saveBoth) } }
}

/// The lifts the server has and cannot pay, over the Log's own rows, with the
/// way to what is missing.
struct WaitingWorkoutRows: View {
    let waiting: [WaitingWorkoutPayload]
    var insets = EdgeInsets()
    @Environment(\.openBodyWeight) private var openBodyWeight

    var body: some View {
        ForEach(waiting) { workout in
            UnpaidWorkoutCard(name: "train.waiting", id: workout.id, title: workout.title, startedAt: workout.startedAt, endedAt: workout.endedAt,
                              setCount: workout.setCount, words: WorkoutLogCopy.waitingForWeight) {
                Button(WorkoutLogCopy.giveYourWeight) { openBodyWeight() }
                    .buttonStyle(TrainStartButtonStyle(height: 44, text: 20))
                    .accessibilityIdentifier("train.waiting.give-weight")
            }
            .listRowInsets(insets)
        }
    }
}

/// A finished workout in the Log that has no XP yet, why, and what can be done about it.
private struct UnpaidWorkoutCard<Buttons: View>: View {
    /// What its identifiers begin with.
    let name: String
    let id: String
    let title: String
    let startedAt: Date
    let endedAt: Date
    let setCount: Int
    let words: String
    @ViewBuilder let buttons: Buttons
    @Environment(\.logLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: look.isPad ? .center : .top, spacing: 10) {
                PhoneLogIcon.journal.frame(width: look.isPad ? 40 : 42, height: look.isPad ? 40 : 42)
                VStack(alignment: .leading, spacing: 3) {
                    IronroadStyle.wordsText(title, size: look.isPad ? 21 : 20)
                        .font(IronroadStyle.gameFont(size: look.isPad ? 21 : 20))
                        .foregroundStyle(IronroadStyle.figure)
                        .shadow(color: .black, radius: 0, x: 1, y: 1)
                        .accessibilityIdentifier("\(name).title")
                    Text(PhoneLogFormat.workoutDate(endedAt))
                        .font(IronroadStyle.font(.label))
                        .tracking(0.3)
                        .foregroundStyle(IronroadStyle.header)
                    IronroadStyle.numberText(setsAndTime, size: look.isPad ? 16 : 15).foregroundStyle(IronroadStyle.muted)
                    IronroadStyle.wordsText(words, size: 17)
                        .font(IronroadStyle.gameFont(size: 17))
                        .foregroundStyle(TrainPalette.rest)
                        .padding(.top, 5)
                        .accessibilityIdentifier("\(name).words")
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                LogBadgeMark(badge: .ironroad)
                // Where the others' arrow is, so that the badges stand in one line.
                PhoneLinkChevron().padding(.top, look.isPad ? 0 : 15).padding(.leading, look.isPad ? 3 : 0).hidden()
            }
            buttons
        }
        .padding(look.isPad && !look.isCompact ? 14 : 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .phoneLogSurface(colour: IronroadStyle.phoneRail,
                         border: look.isPad ? IronroadStyle.phoneBevelDark : IronroadStyle.phoneBronze.opacity(0.82),
                         // As its row will have once it is paid.
                         seed: PhoneLogSeed.value(for: LoggedWorkouts.isLoggedHere(workoutID: id) ? id : LoggedWorkouts.workoutID(for: id), base: 3_100))
        .containerIdentifier("\(name).\(id)")
    }

    private var setsAndTime: String {
        [WorkoutLogCopy.sets(setCount), PhoneLogFormat.workoutDuration(startedAt: startedAt, endedAt: endedAt)]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

/// Remove, and then the question, in a row of the Log that the server will never take.
struct RemoveUnsentButtons: View {
    let name: String
    @Binding var isRemoving: Bool
    let remove: () -> Void

    var body: some View {
        if isRemoving {
            HStack(spacing: 10) {
                Button(WorkoutLogCopy.keep(1)) { isRemoving = false }
                    .buttonStyle(TrainQuietButtonStyle(height: 44, text: 20))
                    .accessibilityIdentifier("\(name).keep")
                Button(WorkoutLogCopy.remove, action: remove)
                    .buttonStyle(FinishDangerButtonStyle(height: 44, text: 20))
                    .accessibilityIdentifier("\(name).remove-now")
            }
            // It comes up under the finger that pressed Remove.
            .modifier(TapsOnceStill())
        } else {
            Button(WorkoutLogCopy.remove) { isRemoving = true }
                .buttonStyle(FinishDangerButtonStyle(height: 44, text: 20))
                .accessibilityIdentifier("\(name).remove")
        }
    }
}

/// A finished workout this app cannot open. It is said until the player has
/// read it, or for a newer app's until that app is here.
struct UnreadableWorkoutNotice: View {
    let unreadable: UnreadableWorkout
    let store: LiveWorkoutStore

    var body: some View {
        VStack(spacing: 10) {
            IronroadStyle.wordsText(unreadable.isFromANewerApp ? WorkoutLogCopy.updateToSend(on: DeviceWords.kind)
                                        : WorkoutLogCopy.unsentCouldNotBeRead(on: DeviceWords.kind), size: 20)
                .font(IronroadStyle.gameFont(size: 20))
                .foregroundStyle(IronroadStyle.cream)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("train.unreadable.words")
            if !unreadable.isFromANewerApp {
                Button(WorkoutLogCopy.understood) { store.removeUnreadable(unreadable) }
                    .buttonStyle(TrainQuietButtonStyle(width: 120, height: 44, text: 20))
                    .accessibilityIdentifier("train.unreadable.ok")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 8).fill(TrainPalette.quiet)
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(TrainPalette.quietEdge) }
        }
        .containerIdentifier("train.unreadable")
    }
}
