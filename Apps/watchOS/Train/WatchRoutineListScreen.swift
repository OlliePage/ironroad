import IronroadCore
import SwiftUI

/// The routines: one card each, and a tap begins it.
struct WatchRoutineListScreen: View {
    let train: WatchTrain
    @State private var turn = 0.0
    @State private var presses = 0

    var body: some View {
        WatchTrainPage { scale in
            ScrollView {
                VStack(spacing: scale(5)) {
                    if train.offersRuns, let run = train.run { WatchRunButtons(run: run, scale: scale).padding(.top, scale(34)) }
                    Text(train.offersLifts ? WorkoutLogCopy.routines : "")
                        .font(IronroadStyle.gameFont(size: scale(23)))
                        .foregroundStyle(WatchTrainColour.heading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, scale(16)).padding(.top, scale(train.offersRuns ? 4 : 30)).padding(.bottom, scale(1))
                    if let words = train.startProblem ?? train.store.problem.map(problem) { line(words, scale) }
                    if train.offersLifts, train.listed.isEmpty { line(train.store.homeProblem == nil ? WorkoutLogCopy.noRoutines : train.homeWords, scale) }
                    ForEach(Array((train.offersLifts ? train.listed : []).enumerated()), id: \.element.routineID) { index, card in
                        Button { Task { await train.start(card.routineID) } } label: { row(card, isFirst: index == 0, scale) }
                            .buttonStyle(WatchCardButtonStyle())
                            .disabled(train.isStarting)
                            .accessibilityIdentifier("watch.train.routine.\(card.routineID)")
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    switch train.refresh {
                    case .done(let words), .failed(let words): line(words, scale).accessibilityIdentifier("watch.train.refreshed")
                    case .still, .turning: EmptyView()
                    }
                }
                .padding(.bottom, scale(64))
                .frame(maxWidth: .infinity)
                .animation(.spring(duration: 0.45, bounce: 0), value: train.listed.map(\.routineID))
            }
            .scrollIndicators(.hidden)
            LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                .frame(height: scale(62)).frame(maxHeight: .infinity, alignment: .bottom)
                .allowsHitTesting(false)
            refreshButton(scale)
        }
        .containerIdentifier("watch.train.routines")
        .task { await train.openedList() }
    }

    private func line(_ words: String, _ scale: WatchBoardScale) -> some View {
        Text(words)
            .font(IronroadStyle.gameFont(size: scale(16)))
            .foregroundStyle(WatchTrainColour.quiet)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, scale(16)).padding(.vertical, scale(6))
    }

    private func problem(_ problem: LiveWorkoutStore.DraftProblem) -> String {
        switch problem {
        case .fromANewerApp: WorkoutLogCopy.updateToFinish(on: "Watch")
        case .damagedAndKept: WorkoutLogCopy.damagedAndKept(on: "Watch")
        case .couldNotOpen: WorkoutLogCopy.couldNotOpen(on: "Watch")
        case .couldNotWrite: WorkoutLogCopy.couldNotKeep(on: "Watch")
        }
    }

    private func row(_ card: TrainRoutineCard, isFirst: Bool, _ scale: WatchBoardScale) -> some View {
        // The longest that stays on one line at the board's own size.
        let isLong = card.title.count > 13
        return HStack(spacing: scale(9)) {
            WatchTrainFrame(scale: scale) { WatchExerciseArt(templateID: card.templateIDs.first) }
            VStack(alignment: .leading, spacing: 0) {
                Text(card.title)
                    .font(IronroadStyle.gameFont(size: scale(isLong ? 17 : 20)))
                    .foregroundStyle(WatchTrainColour.cream)
                    .fixedSize(horizontal: false, vertical: true)
                Text(WorkoutLogCopy.exercises(card.exerciseCount))
                    .font(IronroadStyle.gameFont(size: scale(14)))
                    .foregroundStyle(WatchTrainColour.quiet)
                if train.isPlannedToday(card.routineID) {
                    Text(WorkoutLogCopy.plannedForToday).font(IronroadStyle.gameFont(size: scale(14))).foregroundStyle(WatchTrainColour.figure)
                        .fixedSize(horizontal: false, vertical: true)
                } else if train.newRoutines.contains(card.routineID) {
                    Text(WorkoutLogCopy.newOnWatch).font(IronroadStyle.gameFont(size: scale(16))).foregroundStyle(WatchTrainColour.figure)
                } else if let xp = card.lastXP {
                    IronroadStyle.numberText("\(XPFormat.whole(xp)) XP", size: scale(16)).foregroundStyle(WatchTrainColour.figure)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, scale(5))
        }
        .modifier(WatchTrainCard(scale: scale, isFirst: isFirst))
    }

    private func refreshButton(_ scale: WatchBoardScale) -> some View {
        Button {
            presses += 1
            Task { await train.refreshFromHevy() }
        } label: {
            WatchTrainTurning().stroke(Color(hex: 0xFFE7B0), style: .init(lineWidth: scale(2.4), lineJoin: .miter))
                .frame(width: scale(17), height: scale(17))
                .rotationEffect(.degrees(turn))
        }
        .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 38, height: 38, corner: 19, pressed: 1))
        // The whole of the dip is seen, however short the touch was.
        .keyframeAnimator(initialValue: 1.0, trigger: presses) { $0.scaleEffect($1) } keyframes: { _ in
            CubicKeyframe(0.86, duration: 0.15)
            CubicKeyframe(1, duration: 0.3)
        }
        .placed(scale, 157, 200, 38, 38)
        .accessibilityIdentifier("watch.train.refresh")
        .task(id: train.refresh) {
            guard train.refresh == .turning else {
                // On to the top, where they stop upright.
                withAnimation(.easeOut(duration: 0.2)) { turn = (turn / 360).rounded(.up) * 360 }
                return
            }
            while !Task.isCancelled {
                withAnimation(.linear(duration: 1)) { turn += 360 }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}
