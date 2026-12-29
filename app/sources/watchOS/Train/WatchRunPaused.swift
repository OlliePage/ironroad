import IronroadCore
import SwiftUI

/// Dusk on the road, and the ghost's pace under the crown.
struct WatchRunPaused: View {
    let run: WatchRun
    let art: JourneyArt?
    @Environment(\.isLuminanceReduced) private var isWristDown

    var body: some View {
        WatchTrainPage { scale in
            if isWristDown {
                WatchRunWristDown(run: run, scale: scale)
            } else {
                WatchRunScene(run: run, art: art, scale: scale)
                WatchRunBar(scale: scale)
                TimelineView(.periodic(from: run.live.body?.clock.startedAt ?? .now, by: 1)) { moment in
                    if let held = run.live.body?.clock.pausedFor(at: run.time(moment.date)) {
                        Text(RunCopy.paused(WorkoutLogCopy.clock(held)))
                            .font(IronroadStyle.gameFont(size: scale(20))).foregroundStyle(WatchTrainColour.figure)
                            .shadow(color: .black, radius: 0, x: scale(2), y: scale(2))
                            .accessibilityIdentifier("watch.run.paused-for")
                            .placed(scale, 18, 26, 120, 24, alignment: .leading)
                    }
                }
                if let pace = run.ghostPace { drum(pace, scale) }
                Button(RunCopy.resume) { run.resume() }
                    .buttonStyle(WatchTrainButtonStyle(look: .gold, scale: scale, width: 90, height: 34, corner: 17, text: 17))
                    .placed(scale, 12, 200, 90, 34)
                    .accessibilityIdentifier("watch.run.resume")
                Button(RunCopy.finish) { Task { await run.finish() } }
                    .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 90, height: 34, corner: 17, text: 17))
                    .placed(scale, 106, 200, 90, 34)
                    .accessibilityIdentifier("watch.run.finish")
            }
        }
        .modifier(WatchCrown(isOn: run.ghostPace != nil) { run.turnGhost(by: $0) })
        .containerIdentifier("watch.run.paused")
    }

    private func drum(_ pace: Double, _ scale: WatchBoardScale) -> some View {
        let shape = RoundedRectangle(cornerRadius: scale(12)), race = run.live.body?.race?.race
        // Quicker than whoever you were running with, or the same.
        let isFaster = race?.used.map { pace.rounded() < $0.secondsPerKilometre.rounded() } ?? (race?.ghost != nil)
        let limits = PaceUnit.limits, place = (pace - limits.lowerBound) / (limits.upperBound - limits.lowerBound)
        return ZStack(alignment: .topLeading) {
            Color.clear
            shape.fill(LinearGradient(stops: [
                .init(color: Color(hex: 0x070503), location: 0), .init(color: Color(hex: 0x241C11), location: 0.32),
                .init(color: Color(hex: 0x33291A), location: 0.5), .init(color: Color(hex: 0x241C11), location: 0.68),
                .init(color: Color(hex: 0x070503), location: 1)], startPoint: .top, endPoint: .bottom))
                .overlay { shape.strokeBorder(WatchTrainColour.figure, lineWidth: 2) }
                .placed(scale, 12, 139, 166, 52)
            Text(race?.ghost == nil ? RaceWords.nobody : RunCopy.ghost)
                .font(IronroadStyle.gameFont(size: scale(15))).foregroundStyle(JourneyScene.ghostName)
                .placed(scale, 22, 142, 90, 16, alignment: .leading)
            HStack(alignment: .firstTextBaseline, spacing: scale(3)) {
                Text(PaceUnit.perKilometre.figure(pace)).font(IronroadStyle.gameFont(size: scale(32)))
                    .accessibilityIdentifier("watch.run.ghost-pace")
                Text(RunCopy.eachKilometre).font(IronroadStyle.gameFont(size: scale(15)))
            }
            .foregroundStyle(JourneyScene.ghostName)
            .lineLimit(1)
            .placed(scale, 22, 157, 104, 32, alignment: .leading)
            if isFaster {
                Text(RunCopy.towardsFaster).font(IronroadStyle.gameFont(size: scale(17))).foregroundStyle(WatchTrainColour.done)
                    .placed(scale, 120, 163, 52, 20, alignment: .trailing)
            }
            // Where the crown stands: the quickest at the top.
            Capsule().fill(WatchTrainColour.well).overlay { Capsule().strokeBorder(Color(hex: 0x6D5A38), lineWidth: 1) }
                .placed(scale, 186, 141, 10, 48)
            Capsule().fill(WatchTrainColour.figure).placed(scale, 188, 143 + 30 * min(max(place, 0), 1), 6, 14)
        }
        .allowsHitTesting(false)
    }
}
