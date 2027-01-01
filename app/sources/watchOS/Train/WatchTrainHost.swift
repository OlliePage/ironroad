import IronroadCore
import SwiftUI

/// TRAIN on the Watch: whichever page the workout is on.
struct WatchTrainHost: View {
    let train: WatchTrain
    /// Off TRAIN, with the result of the workout just finished if there is one.
    let leave: (WorkoutOutcomePayload?) -> Void

    var body: some View {
        ZStack {
            if let helper {
                WatchBesideScreen(train: train, helper: helper)
            } else if let run = train.run, let page = run.page {
                WatchRunHost(run: run, page: page, leave: leave)
            } else if !train.isBusy, train.beside?.isHelping != true,
                      let returns = train.beside?.rowReturns, let drop = returns.drop {
                WatchRowDrop(item: drop.item) { returns.dismiss(drop) }
            } else { switch train.page {
            case .routines: WatchRoutineListScreen(train: train)
            case .overview: WatchOverviewScreen(train: train)
            case .set(let row):
                if let workout = train.workout, let offer = workout.rookInvitation(at: row),
                   let block = workout.block(row.block) {
                    invitation(offer, exercise: block.title)
                        .contentShape(Rectangle())
                        .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { drag in
                            if drag.translation.height > abs(drag.translation.width) { train.backToRest() }
                        })
                } else {
                    WatchSetScreen(train: train, row: row).transition(.move(edge: .bottom))
                }
            case .hold(let hold): WatchHoldScreen(train: train, hold: hold)
            case .strike(let strike): WatchStrikeScreen(strike: strike).transition(.opacity)
            case .record(let record): WatchRecordScreen(record: record, time: train.time).transition(.opacity)
            case .list(let choice): WatchExerciseListScreen(train: train).id(choice == .add)
            case .removed(let removed): WatchRemovedScreen(train: train, removed: removed)
            case .rest(let rest): WatchRestScreen(train: train, rest: rest).transition(.opacity)
            case .finish: if let finish = train.store.finish { WatchTrainFinishScreen(train: train, finish: finish, done: leave) }
            } }
        }
        .animation(.easeOut(duration: 0.4), value: isResting)
        .onAppear {
            train.isOnScreen = true
            train.besideFace.opened()
            train.settle()
        }
        .onDisappear { train.isOnScreen = false }
    }

    /// Wait to mount the crown-driven drums until the player has chosen.
    private func invitation(_ offer: RookInvitation, exercise: String) -> some View {
        WatchTrainPage { scale in
            HStack(spacing: scale(6)) {
                RookPortrait(size: scale(31))
                Text(train.workout?.rookName ?? RowRivalInstant.name).lineLimit(1).minimumScaleFactor(0.7)
                    .font(IronroadStyle.gameFont(size: scale(23)))
                    .foregroundStyle(Color(hex: 0xF1CBFA))
            }
            .placed(scale, 24, 6, 112, 31, alignment: .leading)
            Text(exercise)
                .font(IronroadStyle.gameFont(size: scale(21)))
                .foregroundStyle(WatchTrainColour.cream)
                .lineLimit(1).minimumScaleFactor(0.7)
                .placed(scale, 14, 37, 180, 24)
            let first = train.workout?.rivalMatch?.isFirstSession == true
            Text(first ? "First session together" : WorkoutLogCopy.rookChallenge(offer))
                .font(IronroadStyle.gameFont(size: scale(17)))
                .foregroundStyle(WatchTrainColour.cream)
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                .placed(scale, 14, 61, 180, 42)
            Text(first ? "No stakes or scores" : "\(WorkoutLogCopy.matchXP) · \(WorkoutLogCopy.sets(offer.count))")
                .font(IronroadStyle.gameFont(size: scale(17)))
                .foregroundStyle(WatchTrainColour.heading)
                .placed(scale, 14, 103, 180, 21)
            Button(first ? "Train together" : "Match \(train.workout?.rookName ?? RowRivalInstant.name)") { train.store.change(isNews: false) { $0.acceptRookMatch() } }
                .buttonStyle(WatchTrainButtonStyle(look: .gold, scale: scale, width: 164, height: 44))
                .placed(scale, 22, 130, 164, 44)
                .accessibilityIdentifier("watch.train.rook.accept")
            Button(WorkoutLogCopy.trainSolo) { train.store.change(isNews: false) { $0.trainSolo() } }
                .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 164, height: 44))
                .placed(scale, 22, 181, 164, 44)
                .accessibilityIdentifier("watch.train.rook.solo")
        }
    }

    /// While it helps the iPhone, unless the player has gone back to the routines or has begun a workout of their own here.
    var helper: WatchBesideSession? {
        train.isBusy || train.besideFace.isPutAway ? nil : train.beside.flatMap { $0.isHelping ? $0 : nil }
    }

    /// Only the road opens over a set, and only a set comes up from beneath the road.
    private var isResting: Bool { if case .rest = train.page { true } else { false } }
}

/// Finished lifts that only this Watch has, at the head of History.
struct WatchKeptLifts: View {
    let train: WatchTrain

    var body: some View {
        ForEach(train.store.unsent) { unsent in
            WatchMasterPanel {
                Text(unsent.title).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text(WorkoutLogCopy.sets(unsent.setCount)).foregroundStyle(WatchMasterStyle.muted)
                    Spacer(minLength: 0)
                    if let xp = unsent.previewXP {
                        IronroadStyle.numberText("\(XPFormat.whole(xp)) XP", size: 15).foregroundStyle(WatchMasterStyle.gold)
                    }
                }
                Text(train.waitingWords(unsent)).foregroundStyle(WatchMasterStyle.muted).fixedSize(horizontal: false, vertical: true)
                if unsent.question != nil {
                    Button(WorkoutLogCopy.keepOneOnWatch) { Task { _ = await train.store.answer(unsent.id, saveBoth: false) } }
                        .buttonStyle(WatchWorkoutButtonStyle(emphasized: true))
                    Button(WorkoutLogCopy.keepBoth) { Task { _ = await train.store.answer(unsent.id, saveBoth: true) } }
                        .buttonStyle(WatchWorkoutButtonStyle())
                } else if unsent.setAsideReason != nil {
                    Button(WorkoutLogCopy.remove) { train.store.removeUnsent(unsent.id) }.buttonStyle(WatchWorkoutButtonStyle())
                }
            }
            .accessibilityIdentifier("watch.train.kept.\(unsent.id)")
        }
        ForEach((train.run?.live.unsent ?? []).filter { $0.runID != train.run?.live.ending?.runID }.reversed(), id: \.runID) { run in
            WatchMasterPanel {
                Text(run.kind.name).fixedSize(horizontal: false, vertical: true)
                if let far = run.distance { Text("\(RunCopy.distance(far)) \(RunCopy.kilometresHead)").foregroundStyle(WatchMasterStyle.muted) }
                Text(train.waitingWords(run)).foregroundStyle(WatchMasterStyle.muted).fixedSize(horizontal: false, vertical: true)
                if run.setAsideReason != nil {
                    Button(WorkoutLogCopy.remove) { train.run?.live.removeUnsent(run.runID) }.buttonStyle(WatchWorkoutButtonStyle())
                }
            }
            .accessibilityIdentifier("watch.train.kept.\(run.runID.uuidString.lowercased())")
        }
        ForEach(train.store.unreadable) { unreadable in
            WatchMasterPanel {
                Text(unreadable.isFromANewerApp ? WorkoutLogCopy.updateToSend(on: "Watch") : WorkoutLogCopy.unsentCouldNotBeRead(on: "Watch"))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
