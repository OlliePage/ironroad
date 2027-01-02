import IronroadCore
import SwiftUI

/// You and your ghost where the race left you, whoever was in front at its end: the further, the more of the time it was won by. Boards `LevelsSaved` and `LevelsSavedWin`.
struct RaceEndScene: View {
    let end: RaceEnd
    let activity: ActivityType
    let metres: Double
    @State private var art: JourneyArt?

    var body: some View {
        let kit = JourneyKit.kit(for: activity)
        GeometryReader { proxy in
            if let art {
                let page = proxy.size.width, isAhead = end.result.gapMetres < 0, apart = page * Self.apart(end.result)
                // The road has you in its middle, so more of it is drawn than there is page, and the two are brought to the middle of that.
                let whole = page + 2 * apart, gap = GhostScale.gap(points: apart, width: whole) * kit.metresToOne
                let left = JourneyFrame.middle(whole) + (isAhead ? apart : -apart) / 2 - page / 2
                JourneyScene(instant: instant(isAhead ? metres + gap : metres - gap), kit: kit, art: art, isBare: true)
                    .frame(width: whole, height: proxy.size.height)
                    .offset(x: -left)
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
    var rival: RowRivalResult?
    var rivalName = RowRivalInstant.name
    var activity: ActivityType = .rowing

    // Rook and the ghost can finish on opposite sides of you. Name both.
    private var headline: String {
        guard let rival else { return page.words.title }
        return "You \(RaceWords.time(rival.yourSeconds))   \(rivalName) \(RaceWords.time(rival.rivalSeconds))"
    }

    var body: some View {
        VStack(spacing: sizes.figureGap + 2) {
            // Set smaller where it is too wide, never scaled: a drawn comma would stay as large as it was.
            ViewThatFits(in: .horizontal) {
                ForEach([1, 0.8, 0.6] as [CGFloat], id: \.self) { part in
                    IronroadStyle.wordsText(headline, size: (sizes.head * part).rounded()).lineLimit(1)
                }
            }
            .foregroundStyle((rival?.youWon ?? hasWon) ? IronroadStyle.figure : IronroadStyle.cream)
            .shadow(color: .black, radius: 0, x: 3, y: 3)
            .frame(height: (sizes.head * 0.9).rounded())
            .accessibilityIdentifier("train.run.race.title")
            line(rival == nil ? page.words.line : GhostWords.lines(page.end, activity).first ?? page.words.line, sizes.under)
                .foregroundStyle(IronroadStyle.cream).accessibilityIdentifier("train.run.race.line")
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

/// Both racers at rest. The ghost's own result, medal and rematch stay below the scene.
struct RivalFinishScene: View {
    let run: RunBody
    let result: RowRivalResult
    @State private var art: JourneyArt?

    var body: some View {
        let kit = JourneyKit.kit(for: run.activity)
        ZStack {
            IronroadStyle.background
            if let art { JourneyScene(instant: finish, kit: kit, art: art, isBare: true, isRivalFinish: true) }
        }
        .loads($art, for: kit)
    }

    var finish: RaceInstant {
        let line = run.plannedMetres ?? run.distance ?? 0
        let rival = run.race?.instant(atRaceSeconds: result.yourSeconds).rival
        let speed = rival?.metresPerSecond ?? line / result.rivalSeconds
        let gap = (result.youWon ? result.gapSeconds : -abs(result.gapSeconds)) * speed
        var instant = RaceInstant(you: line)
        instant.isStanding = true
        instant.rivalBody = run.race?.rivalBody
        instant.rival = RowRivalInstant(metres: line - gap, gap: gap, metresPerSecond: speed,
                                        joinedFor: rival?.joinedFor ?? result.yourSeconds, isStanding: true)
        return instant
    }
}

/// Only the verdict sits over the water. Leave the rowers and both hulls clear.
struct RowRivalFinishWords: View {
    var rivalName = RowRivalInstant.name
    let result: RowRivalResult
    let isPad: Bool

    var body: some View {
        let size: CGFloat = isPad ? 36 : 26
        ViewThatFits(in: .horizontal) {
            IronroadStyle.wordsText(title, size: size)
                .font(IronroadStyle.gameFont(size: size)).fixedSize()
            IronroadStyle.wordsText(title, size: size * 0.75)
                .font(IronroadStyle.gameFont(size: size * 0.75))
                .multilineTextAlignment(.center).lineLimit(2)
        }
            .foregroundStyle(result.youWon ? TrainPalette.good : IronroadStyle.cream)
            .padding(.horizontal, isPad ? 20 : 14).padding(.vertical, 6)
            .background(IronroadStyle.background.opacity(0.9), in: RoundedRectangle(cornerRadius: 9))
            .accessibilityIdentifier("train.run.rook.finish")
    }

    private var title: String {
        if abs(result.gapSeconds) < 0.05 { return "\(rivalName) wins the tie" }
        let lead = result.youWon ? "You beat \(rivalName)" : "\(rivalName) won"
        return lead + " by " + Self.margin(result.gapSeconds)
    }

    static func margin(_ gap: Double) -> String {
        let seconds = abs(gap)
        if seconds < 1 { return "under 1 s" }
        return seconds.rounded() < 60 ? DiaryFormat.count(seconds.rounded()) + " s" : RaceWords.time(seconds)
    }
}

/// The finish line and the end of the workout need not be the same place.
struct RowRivalBreakdown: View {
    let rivalName: String
    let result: RowRivalResult
    let metres: Double
    let page: RunFinish
    let bestBy: Double?
    let isPad: Bool

    private var response: String {
        if result.youWon { return "“Next time I’m starting early.”" }
        if bestBy != nil { return "“Your fastest ever. Still second.”" }
        return "“Nice view of my boat?”"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isPad ? 24 : 16) {
            HStack {
                Text(page.name).foregroundStyle(IronroadStyle.figure)
                    .accessibilityIdentifier("train.run.name")
                Spacer(minLength: 8)
                IronroadStyle.numberText(RaceWords.distance(metres, .rowing), size: isPad ? 32 : 26)
                    .foregroundStyle(IronroadStyle.cream)
            }
            .font(IronroadStyle.gameFont(size: isPad ? 32 : 26))
            .lineLimit(1).minimumScaleFactor(0.75)
            HStack(alignment: .top, spacing: 8) {
                figure(RaceWords.time(result.yourSeconds), "Your time", IronroadStyle.figure)
                figure(RaceWords.time(result.rivalSeconds), rivalName, IronroadStyle.cream)
                if isPad || bestBy == nil {
                    figure(RaceWords.time(result.yourSeconds * 500 / metres), "Pace /500 m", IronroadStyle.cream)
                }
                if let bestBy {
                    figure(RowRivalFinishWords.margin(bestBy), "PB by", TrainPalette.good)
                }
            }
            TrainPalette.edge.frame(height: 1)
            HStack(spacing: 12) {
                RiverPortrait(side: isPad ? 76 : 52, finish: !result.youWon)
                VStack(alignment: .leading, spacing: isPad ? 8 : 4) {
                    Text(verbatim: rivalName).lineLimit(1).minimumScaleFactor(0.65).foregroundStyle(Color(hex: 0xEAC0F6))
                        .font(IronroadStyle.gameFont(size: isPad ? 26 : 22))
                    Text(verbatim: response).foregroundStyle(IronroadStyle.cream)
                        .font(IronroadStyle.gameFont(size: isPad ? 30 : 24))
                    if !result.youWon {
                        Text("You keep all your gear.").foregroundStyle(IronroadStyle.muted)
                            .font(IronroadStyle.gameFont(size: isPad ? 23 : 18))
                    }
                }
            }
        }
        .padding(.top, isPad ? 24 : 18)
    }

    private func figure(_ value: String, _ label: String, _ colour: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: value).foregroundStyle(colour)
                .font(IronroadStyle.gameFont(size: isPad ? 50 : 42))
            Text(verbatim: label).foregroundStyle(IronroadStyle.muted)
                .font(IronroadStyle.gameFont(size: isPad ? 24 : 20))
        }
        .lineLimit(1).minimumScaleFactor(0.65)
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerIdentifier("train.run.fact")
    }
}

/// Compare the same points on both tracks. On iPad this makes use of the space
/// where the skill awards will appear once the workout has been saved.
struct RowGhostFinish: View {
    let row: RunBody
    let metres: Double
    let result: RowRivalResult
    let race: RaceFinish.Page
    let wide: Bool

    private var finish: RaceResult { race.end.result }
    private var colour: Color { finish.counts && !finish.ghostWon ? TrainPalette.good : IronroadStyle.cream }

    var body: some View {
        VStack(alignment: .leading, spacing: wide ? 18 : 6) {
            HStack {
                text("Your ghost", wide ? 34 : 23, IronroadStyle.figure)
                Spacer()
                text(RaceWords.time(finish.raceSeconds + finish.gapSeconds), wide ? 42 : 25, IronroadStyle.cream)
            }
            text(race.words.whose, wide ? 25 : 19, IronroadStyle.muted)
            if wide, finish.counts, !row.track.isEmpty {
                splits.padding(.vertical, 12)
            }
            if let line = GhostWords.lines(race.end, .rowing).first {
                text(line, wide ? 28 : 21, colour)
            }
            if wide { text(race.words.score, 24, IronroadStyle.muted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerIdentifier("train.run.rook.ghost")
    }

    private var splits: some View {
        let mine = Ghost(kind: .past(id: row.runID.uuidString), name: "You", track: row.track,
                         raceSeconds: result.yourSeconds, distanceMetres: metres, headStartMetres: 0)
        return VStack(spacing: 13) {
            HStack {
                text("Distance", 22, IronroadStyle.muted).frame(maxWidth: .infinity, alignment: .leading)
                text("You", 22, IronroadStyle.muted).frame(maxWidth: .infinity, alignment: .trailing)
                text("Ghost", 22, IronroadStyle.muted).frame(maxWidth: .infinity, alignment: .trailing)
            }
            ForEach(1...5, id: \.self) { step in
                let mark = metres * Double(step) / 5
                let you = mine.raceSeconds(atMetres: mark), ghost = finish.ghost.raceSeconds(atMetres: mark)
                TrainPalette.edge.frame(height: 1)
                HStack {
                    text(RaceWords.distance(mark, .rowing), 25, IronroadStyle.muted).frame(maxWidth: .infinity, alignment: .leading)
                    text(RaceWords.time(you), 28, ghost - you >= 0.05 ? TrainPalette.good : IronroadStyle.cream)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    text(RaceWords.time(ghost), 28, IronroadStyle.cream).frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
    }

    private func text(_ words: String, _ size: CGFloat, _ colour: Color) -> some View {
        IronroadStyle.wordsText(words, size: size).font(IronroadStyle.gameFont(size: size))
            .foregroundStyle(colour).fixedSize(horizontal: false, vertical: true)
    }
}
