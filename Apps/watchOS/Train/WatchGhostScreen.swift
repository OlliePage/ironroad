import IronroadCore
import SwiftUI

/// The winner's page on the wrist, before the XP: the ghost cheers over your road,
/// and under it stand who won, by how much, the score and the next race. It is
/// felt and not heard, and stays until it is answered.
struct WatchGhostScreen: View {
    let page: RaceFinish.Page
    /// A board's photograph is of one moment.
    let heldAt: Double?
    let felt: (GhostParty.Cue) -> Void
    let again: () -> Void
    let goOn: () -> Void
    @State private var hasArrived = false

    private var isUp: Bool { hasArrived || heldAt != nil }

    var body: some View {
        WatchTrainPage { scale in
            GhostPartyStage(page: page, scale: max(scale(1), 0.5), heldAt: heldAt, clock: CGSize(width: scale(64), height: scale(32)), pace: 1.0 / 30, felt: { cue, _ in felt(cue) }, hasArrived: $hasArrived)
                .frame(width: scale.size.width, height: scale(94))
            Group {
                WatchTrainLine(words: page.words.title, sizes: [30, 27, 24, 21, 18, 16], scale: scale)
                    .foregroundStyle(colour)
                    // Clear of the grass over it, and no wider than the buttons.
                    .placed(scale, 12, 95, 184, 26)
                    .accessibilityIdentifier("watch.run.party.title")
                WatchTrainLine(words: page.words.by, sizes: [21, 18, 16, 14], scale: scale)
                    .foregroundStyle(WatchTrainColour.cream)
                    .placed(scale, 6, 118, 196, 18)
                    .accessibilityIdentifier("watch.run.party.by")
                WatchTrainLine(words: page.words.briefGap, sizes: [15, 14, 13], scale: scale)
                    .foregroundStyle(WatchTrainColour.cream)
                    .placed(scale, 6, 135, 196, 14)
                // Its name is in the title when a medal has won. What is left to say is who else was quicker.
                WatchTrainLine(words: page.words.briefAlso ?? page.words.whose, sizes: [14, 13], scale: scale)
                    .foregroundStyle(page.words.briefAlso == nil ? WatchTrainColour.quiet : WatchTrainColour.amber)
                    .placed(scale, 6, 149, 196, 14)
                WatchTrainLine(words: page.words.score, sizes: [18, 16, 14], scale: scale)
                    .foregroundStyle(WatchTrainColour.figure)
                    .placed(scale, 6, 163, 196, 17)
                    .accessibilityIdentifier("watch.run.party.score")
                Button(GhostWords.raceAgain, action: again)
                    .buttonStyle(WatchTrainButtonStyle(look: .gold, scale: scale, width: 184, height: 34, text: 19))
                    .placed(scale, 12, 182, 184, 34)
                    .accessibilityIdentifier("watch.run.party.again")
                Button(GhostWords.goOn, action: goOn)
                    .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 112, height: 25, corner: 10, text: 15))
                    .placed(scale, 48, 219, 112, 25)
                    .accessibilityIdentifier("watch.run.party.go-on")
            }
            .opacity(isUp ? 1 : 0)
            .allowsHitTesting(isUp)
        }
        .animation(heldAt == nil ? .easeOut(duration: 0.18) : nil, value: isUp)
        .containerIdentifier("watch.run.party.page")
    }

    private var colour: Color {
        switch page.end.moment {
        case .ghostWins: page.end.result.ghost.medal?.colour ?? JourneyScene.ghostName
        case .noWin: WatchTrainColour.amber
        case .youWin, nil: WatchTrainColour.figure
        }
    }
}
