import IronroadCore
import SwiftUI

/// The workout in hand: what it has earned, its exercises, and past the last
/// of them the ways to end it.
struct WatchOverviewScreen: View {
    let train: WatchTrain

    var body: some View {
        if train.isAskingToDiscard, let workout = train.workout {
            WatchDiscardScreen(sets: workout.setsDone, xp: train.store.reading?.total,
                               discard: { Task { await train.discard() } }, keep: { train.isAskingToDiscard = false })
        } else if let page = train.presentation() {
            WatchTrainPage { scale in
                ScrollViewReader { reader in ScrollView {
                    VStack(spacing: scale(6)) {
                        head(page, scale)
                        // The one in hand is first, and the others keep the routine's order.
                        ForEach(ordered(page.workout)) { block in
                            Button { train.open(block) } label: { card(block, page, scale) }
                                .buttonStyle(WatchCardButtonStyle())
                                .accessibilityIdentifier("watch.train.exercise.\(block.templateID)")
                                .id(block.id)
                        }
                        WatchTrainActions(title: page.workout.title, scale: scale, add: { train.openList(.add) },
                                          swap: train.swappable.map { block in { train.openList(.swap(block)) } },
                                          finish: { Task { await train.beginFinish() } }, discard: { train.askToDiscard() })
                    }
                    .frame(maxWidth: .infinity)
                }
                .onAppear { if let added = train.added { reader.scrollTo(added, anchor: .center) } }
                .scrollIndicators(.hidden)
                .defaultScrollAnchor(train.opensAtActions ? .bottom : .top)
                .id(train.opensAtActions) }
            }
            .containerIdentifier("watch.train.overview")
        }
    }

    private func ordered(_ workout: LiveWorkout) -> [LiveWorkout.Block] {
        let first = workout.current?.block ?? workout.inHand
        return workout.blocks.filter { $0.id == first } + workout.blocks.filter { $0.id != first }
    }

    private func head(_ page: LiveWorkoutPresentation, _ scale: WatchBoardScale) -> some View {
        VStack(alignment: .leading, spacing: scale(3)) {
            Text(page.workout.title)
                .font(IronroadStyle.gameFont(size: scale(20)))
                .foregroundStyle(WatchTrainColour.heading)
                .lineLimit(2).minimumScaleFactor(0.6)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .firstTextBaseline) {
                IronroadStyle.numberText(page.reading == nil ? WorkoutLogCopy.xpWaiting : "\(XPFormat.whole(page.workout.shownXP)) XP",
                                         size: scale(page.reading == nil ? 20 : 27))
                    .foregroundStyle(WatchTrainColour.figure)
                Spacer(minLength: 0)
                TimelineView(.periodic(from: page.workout.startedAt, by: 1)) { moment in
                    Text(WorkoutLogCopy.clock(train.time(moment.date).timeIntervalSince(page.workout.startedAt)))
                        .font(IronroadStyle.gameFont(size: scale(16)))
                        .foregroundStyle(WatchTrainColour.quiet)
                }
            }
        }
        .padding(.leading, scale(16)).padding(.trailing, scale(16)).padding(.top, scale(28))
    }

    private func card(_ block: LiveWorkout.Block, _ page: LiveWorkoutPresentation, _ scale: WatchBoardScale) -> some View {
        let isInHand = block.id == (page.workout.current?.block ?? page.workout.inHand)
        let name = page.name(block)
        return HStack(spacing: scale(9)) {
            WatchTrainFrame(scale: scale) { WatchExerciseArt(templateID: block.templateID) }
            VStack(alignment: .leading, spacing: scale(3)) {
                Text(name)
                    .font(IronroadStyle.gameFont(size: scale(name.count > 14 ? 16 : 18)))
                    .foregroundStyle(WatchTrainColour.cream)
                    .fixedSize(horizontal: false, vertical: true)
                if isInHand || block.loggedCount > 0 {
                    WatchSetBlocks(block: block, shown: isInHand ? page.workout.current?.row : nil, scale: scale, width: 20, height: 6, room: 118)
                } else {
                    IronroadStyle.wordsText(page.facts(block), size: scale(14)).foregroundStyle(WatchTrainColour.quiet)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, scale(5))
        }
        .modifier(WatchTrainCard(scale: scale, isFirst: isInHand))
    }
}

/// Beneath the last exercise, a screen of its own.
struct WatchTrainActions: View {
    let title: String
    let scale: WatchBoardScale
    let add: () -> Void
    /// Nil when every set is done, and then there is nothing to swap.
    let swap: (() -> Void)?
    let finish: () -> Void
    let discard: () -> Void

    var body: some View {
        VStack(spacing: scale(6)) {
            Text(title)
                .font(IronroadStyle.gameFont(size: scale(18)))
                .foregroundStyle(WatchTrainColour.heading)
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, scale(24)).padding(.trailing, scale(70))
                .frame(height: scale(20))
            Button(WorkoutLogCopy.addExercise, action: add)
                .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 184, height: 43))
                .accessibilityIdentifier("watch.train.add")
            Button(WorkoutLogCopy.swapExercise) { swap?() }
                .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 184, height: 43))
                .disabled(swap == nil).opacity(swap == nil ? 0.5 : 1)
                .accessibilityIdentifier("watch.train.swap")
            Button(WorkoutLogCopy.finish, action: finish)
                .buttonStyle(WatchTrainButtonStyle(look: .gold, scale: scale, width: 184, height: 44))
                .accessibilityIdentifier("watch.train.finish")
            Button(WorkoutLogCopy.discard, action: discard)
                .buttonStyle(WatchTrainButtonStyle(look: .red, scale: scale, width: 184, height: 42))
                .accessibilityIdentifier("watch.train.discard")
        }
        .padding(.top, scale(12))
        .frame(height: scale.size.height, alignment: .top)
    }
}

struct WatchDiscardScreen: View {
    let sets: Int
    let xp: Double?
    var title = WorkoutLogCopy.discardThis
    /// What will go, for a run, which has no sets.
    var detail: String?
    let discard: () -> Void
    let keep: () -> Void

    var body: some View {
        WatchTrainPage { scale in
            Text(title)
                .font(IronroadStyle.gameFont(size: scale(22)))
                .foregroundStyle(WatchTrainColour.cream)
                .placed(scale, 4, 58, 200, 26)
            IronroadStyle.wordsText(detail ?? WorkoutLogCopy.willGo(sets: sets, xp: xp.map(XPFormat.whole)), size: scale(16))
                .foregroundStyle(WatchTrainColour.quiet)
                .placed(scale, 4, 88, 200, 20)
            Button(WorkoutLogCopy.discard, action: discard)
                .buttonStyle(WatchTrainButtonStyle(look: .red, scale: scale, width: 184, height: 44))
                .placed(scale, 12, 134, 184, 44)
                .accessibilityIdentifier("watch.train.discard.yes")
            Button(WorkoutLogCopy.keep(1), action: keep)
                .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 184, height: 44))
                .placed(scale, 12, 184, 184, 44)
                .accessibilityIdentifier("watch.train.discard.no")
        }
        .containerIdentifier("watch.train.discard.question")
    }
}
