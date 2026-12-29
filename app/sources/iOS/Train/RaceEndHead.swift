import IronroadCore
import SwiftUI

/// You and your ghost where the race left you, whoever was in front at its end: the further, the more of the time it was won by. Boards `LevelsSaved` and `LevelsSavedWin`.
struct RaceEndScene: View {
    let end: RaceEnd
    let activity: ActivityType
    let metres: Double
    @State private var art: JourneyArt?
    @Environment(\.workoutInstant) private var still

    var body: some View {
        let kit = JourneyKit.kit(for: activity)
        GeometryReader { proxy in
            if let art {
                let page = proxy.size.width, isAhead = end.result.gapMetres < 0, apart = page * Self.apart(end.result)
                // The road has you in its middle, so more of it is drawn than there is page, and the two are brought to the middle of that.
                let whole = page + 2 * apart, gap = GhostScale.gap(points: apart, width: whole) * kit.metresToOne
                let left = JourneyFrame.middle(whole) + (isAhead ? apart : -apart) / 2 - page / 2
                TimelineView(.animation(minimumInterval: 0.2, paused: still != nil)) { timeline in
                    JourneyScene(instant: instant(isAhead ? metres + gap : metres - gap), kit: kit, art: art,
                                 second: (still ?? timeline.date).timeIntervalSinceReferenceDate, isBare: true)
                        .frame(width: whole, height: proxy.size.height)
                        .offset(x: -left)
                }
                .frame(width: page, height: proxy.size.height, alignment: .leading)
                .clipped()
            }
        }
        .loads($art, for: kit)
    }

    private func instant(_ ghost: Double) -> RaceInstant {
        var instant = RaceInstant(you: metres)
        instant.isStanding = true
        let medal = end.result.ghost.medal
        // Whoever has a medal is drawn in its metal.
        instant.ghosts = [JourneyGhost(metres: ghost, isMain: medal == nil, medal: medal, isStanding: true)]
        return instant
    }

    /// Of the page's width. A tenth of the time is as far apart as they get.
    private static func apart(_ result: RaceResult) -> Double { 0.11 + 0.36 * min(result.share / 0.1, 1) }
}

/// Who won, by how much and the score, in the place of the run's figures once it is saved.
struct RaceEndWords: View {
    let page: RaceFinish.Page
    let sizes: RunFinishSizes

    var body: some View {
        VStack(spacing: sizes.figureGap + 2) {
            // Set smaller where it is too wide, never scaled: a drawn comma would stay as large as it was.
            ViewThatFits(in: .horizontal) {
                ForEach([1, 0.8, 0.6] as [CGFloat], id: \.self) { part in
                    IronroadStyle.wordsText(page.words.title, size: (sizes.head * part).rounded()).lineLimit(1)
                }
            }
            .foregroundStyle(hasWon ? IronroadStyle.figure : IronroadStyle.cream)
            .shadow(color: .black, radius: 0, x: 3, y: 3)
            .frame(height: (sizes.head * 0.9).rounded())
            .accessibilityIdentifier("train.run.race.title")
            line(page.words.line, sizes.under).foregroundStyle(IronroadStyle.cream).accessibilityIdentifier("train.run.race.line")
            if let also = page.words.also { line(also, sizes.score).foregroundStyle(TrainPalette.rest) }
            line(page.words.score, sizes.score).foregroundStyle(IronroadStyle.muted).accessibilityIdentifier("train.run.race.score")
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .containerIdentifier("train.run.race.end")
    }

    private var hasWon: Bool { !page.end.result.ghostWon && page.end.moment != .noWin }

    private func line(_ words: String, _ size: CGFloat) -> some View {
        IronroadStyle.wordsText(words, size: size).font(IronroadStyle.gameFont(size: size)).fixedSize(horizontal: false, vertical: true)
    }
}
