import IronroadCore
import SwiftUI

/// A row or a ride that goes on the iPhone, on the wrist: the river or the road over the whole screen, and on it
/// what the wrist knows best. How far and how fast are the iPhone's to show
/// (`docs/superpowers/specs/2026-12-29-watch-second-screen-design.md`).
struct WatchBesideRiver: View {
    /// What there is to say, in the order in which it goes before the rest.
    enum Moment: Equatable {
        case level(Skill, Int)
        case rival(RowRivalInstant)
        case finish(RowRivalResult)
        case passed(Double), fell(Double)
        case finding, lost, paused, going

        @MainActor
        static func now(_ helper: WatchBesideSession, at now: Date) -> Moment {
            guard let state = helper.state else { return .finding }
            // The phone holds the clock while the player looks at the finish.
            if state.kind == .row || state.kind == .ride, let result = state.rivalResult { return .finish(result) }
            if state.pausedAt != nil { return .paused }
            if helper.lostAt != nil { return .lost }
            if let up = helper.road.levelUp(at: now) { return .level(up.mark.skill, up.mark.level) }
            let instant = helper.road.instant(at: now)
            if let rival = instant?.rival, rival.joinedFor < RowRivalInstant.momentSeconds || rival.passedFor != nil || rival.fellFor != nil {
                return .rival(rival)
            }
            if let instant, let seconds = instant.inFrontFor, seconds < WatchRunBadge.frontSeconds { return .passed(instant.gap) }
            if let instant, let seconds = instant.behindFor, seconds < WatchRunBadge.frontSeconds { return .fell(instant.gap) }
            if let rival = instant?.rival { return .rival(rival) }
            return .going
        }
    }

    let train: WatchTrain
    let helper: WatchBesideSession
    let activity: ActivityType
    let art: JourneyArt?
    let now: Date
    let pulse: Int?, zone: Int?
    /// The way back is up, where the heart would be.
    let showsBack: Bool
    let scale: WatchBoardScale

    var body: some View {
        let moment = Moment.now(helper, at: now)
        ZStack(alignment: .topLeading) {
            if case .level(let skill, let level) = moment {
                WatchBesideLevel(train: train, helper: helper, art: art, skill: skill, level: level, scale: scale)
            } else {
                WatchBesideScene(train: train, helper: helper, activity: activity, art: art, dusk: moment == .paused || moment == .lost ? 0.8 : 0, scale: scale)
                LinearGradient(stops: [.init(color: .black.opacity(0.62), location: 0), .init(color: .black.opacity(0.3), location: 0.36), .init(color: .clear, location: 0.54)],
                               startPoint: .top, endPoint: .bottom)
                switch moment {
                case .rival(let rival):
                    if rival.passedFor != nil, rival.gap.rounded() > 0 {
                        callout(RaceWords.distance(rival.gap, .rowing), "ahead of \(RowRivalInstant.name)", WatchTrainColour.done)
                    } else if rival.fellFor != nil, rival.gap.rounded() < 0 {
                        callout(RaceWords.distance(-rival.gap, .rowing), "behind \(RowRivalInstant.name)", WatchTrainColour.amber)
                    } else {
                        usual(moment)
                    }
                case .finish(let result):
                    let margin = abs(result.gapSeconds)
                    let time = margin < 1 ? "Under 1 s" : DiaryFormat.count(margin.rounded()) + " s"
                    callout(time, result.youWon ? "You beat \(RowRivalInstant.name)" : "\(RowRivalInstant.name) won",
                            result.youWon ? WatchTrainColour.done : WatchTrainColour.amber)
                case .passed(let gap): callout(RaceWords.gap(gap), RaceWords.inFront, WatchTrainColour.done)
                case .fell(let gap): callout(RaceWords.gap(gap), RaceWords.behind, WatchTrainColour.amber)
                default: usual(moment)
                }
            }
            if let share = helper.road.share(at: now) { WatchEdgeRing(share: share, colour: edge(moment), scale: scale) }
        }
        .containerIdentifier("watch.beside.river")
    }

    private func edge(_ moment: Moment) -> Color {
        switch moment {
        case .passed: WatchTrainColour.done
        case .fell: WatchTrainColour.amber
        case .rival(let rival): rival.gap >= 0 ? WatchTrainColour.done : WatchTrainColour.amber
        case .finish(let result): result.youWon ? WatchTrainColour.done : WatchTrainColour.amber
        case .paused, .lost: WatchTrainColour.figure.opacity(0.5)
        default: WatchTrainColour.figure
        }
    }

    private func callout(_ value: String, _ words: String, _ colour: Color) -> some View {
        VStack(spacing: scale(4)) {
            IronroadStyle.numberText(value, size: scale(46)).font(IronroadStyle.gameFont(size: scale(46))).foregroundStyle(colour)
                .lineLimit(1).minimumScaleFactor(0.65).accessibilityIdentifier("watch.beside.turn")
            WatchTrainLine(words: words, sizes: [24, 21, 18, 16], scale: scale).foregroundStyle(WatchTrainColour.cream)
        }
        .outlined(scale(2))
        .placed(scale, 14, 34, 180, 82)
    }

    @ViewBuilder
    private func usual(_ moment: Moment) -> some View {
        if let pulse {
            if !showsBack { WatchRunHeart(size: scale(42)).placed(scale, 28, 43, 42, 42) }
            WatchBesideFigure(words: String(pulse), size: 66, colour: WatchTrainColour.cream, scale: scale)
                .accessibilityIdentifier("watch.beside.heart")
                .placed(scale, 78, 37, 112, 56, alignment: .leading)
            if let zone { WatchZoneBars(zone: zone, scale: scale).placed(scale, 28, 97, 151, 16) }
        } else if let state = helper.state {
            // The time has the heart's place.
            WatchBesideFigure(words: WorkoutLogCopy.clock(state.activeSeconds(at: now)), size: 56, colour: WatchTrainColour.cream, scale: scale)
                .accessibilityIdentifier("watch.beside.clock")
                .placed(scale, 26, 34, 156, 50)
            if helper.heartIsMissing(at: now) { WatchBesideNoHeart(scale: scale).placed(scale, 29, 172, 150, 44) }
        }
        if activity == .cycling, case .rival(let rival) = moment,
           let line = RoadRook.forFigure(.bicycle)?.speech(rival, onWrist: true) {
            WatchRoadSpeech(line: line, ahead: rival.gap <= 0, scale: scale)
                .placed(scale, 25, 114, 158, 22)
        } else {
            plate(moment).placed(scale, 14, 116, 180, 24)
        }
    }

    /// Whoever is raced, or why there is no race just now.
    private func plate(_ moment: Moment) -> some View {
        words(moment).font(IronroadStyle.gameFont(size: scale(20))).lineLimit(1).minimumScaleFactor(0.6)
            .accessibilityIdentifier("watch.beside.plate")
            .padding(.horizontal, scale(8)).frame(height: scale(23))
            .background(RoundedRectangle(cornerRadius: scale(5)).fill(Color(hex: 0x141109).opacity(0.88)))
    }

    private func words(_ moment: Moment) -> Text {
        switch moment {
        case .finding: return Text(verbatim: RaceWords.finding).foregroundStyle(JourneyScene.ghostName)
        case .lost: return Text(verbatim: helper.helpsPad ? WorkoutLogCopy.waitingForPad : WorkoutLogCopy.waitingForPhone).foregroundStyle(WatchTrainColour.amber)
        case .paused: return Text(verbatim: RunCopy.pausedHead).foregroundStyle(WatchTrainColour.amber)
        case .rival(let rival):
            if rival.joinedFor < RowRivalInstant.momentSeconds {
                return Text(verbatim: "\(RowRivalInstant.name) joined!").foregroundStyle(WatchTrainColour.figure)
            }
            return WatchBesideGap.rivalWords(rival.gap, size: scale(20))
        default:
            guard let race = WatchBesideGap(helper.road.instant(at: now)) else {
                return Text(verbatim: WorkoutLogCopy.clock(helper.state?.activeSeconds(at: now) ?? 0)).foregroundStyle(WatchTrainColour.cream)
            }
            return race.words(size: scale(20))
        }
    }
}

/// "Last time +10 m". Nil with nobody to race.
struct WatchBesideGap {
    let name: String, gap: Double

    init?(_ instant: RaceInstant?) {
        guard let instant, let name = instant.name else { return nil }
        (self.name, gap) = (name, instant.gap)
    }

    func words(size: CGFloat) -> Text {
        let gap = IronroadStyle.numberText(RaceWords.gap(gap), size: size).foregroundStyle(gap.rounded() >= 0 ? WatchTrainColour.done : WatchTrainColour.amber)
        return Text("\(Text(verbatim: name).foregroundStyle(JourneyScene.ghostName)) \(gap)")
    }

    /// Make it clear who is ahead, even with no room for a second line.
    static func rivalWords(_ metres: Double, size: CGFloat, dimmed: Bool = false) -> Text {
        let gap = metres.rounded()
        let opacity = dimmed ? 0.65 : 1.0
        guard gap != 0 else { return Text(verbatim: "Level with \(RowRivalInstant.name)").foregroundStyle(WatchTrainColour.cream.opacity(opacity)) }
        let distance = IronroadStyle.numberText(RaceWords.distance(abs(gap), .rowing), size: size)
        let words = gap > 0 ? Text("\(distance) ahead of \(RowRivalInstant.name)") : Text("\(RowRivalInstant.name) \(distance) ahead")
        return words.foregroundStyle((gap > 0 ? WatchTrainColour.done : WatchTrainColour.amber).opacity(opacity))
    }
}

/// The five zones, with the one the heart is in lit and a little taller.
struct WatchZoneBars: View {
    static let colours: [UInt32] = [0x6F8FAE, 0x5FAE7A, 0xE8C33D, 0xE8853D, 0xD8432E]
    let zone: Int
    let scale: WatchBoardScale

    var body: some View {
        HStack(spacing: scale(4)) {
            ForEach(Self.colours.indices, id: \.self) { index in
                let isLit = index + 1 == zone
                RoundedRectangle(cornerRadius: scale(2)).fill(Color(hex: Self.colours[index]).opacity(isLit ? 1 : 0.42))
                    .background(RoundedRectangle(cornerRadius: scale(2)).fill(WatchTrainColour.shade.opacity(0.7)))
                    .overlay { RoundedRectangle(cornerRadius: scale(2)).strokeBorder(WatchTrainColour.shade, lineWidth: 1) }
                    .frame(width: scale(27), height: scale(isLit ? 16 : 10))
            }
        }
        .accessibilityIdentifier("watch.beside.zone")
    }
}

/// The river of a row or the road of a ride, drawn on between the iPhone's messages, fifteen pictures a second.
private struct WatchBesideScene: View {
    let train: WatchTrain
    let helper: WatchBesideSession
    let activity: ActivityType
    let art: JourneyArt?
    let dusk: Double
    /// One picture that stands still, for a wrist that is down.
    var still: Date?
    let scale: WatchBoardScale

    var body: some View {
        ZStack {
            Color(hex: 0x2B2B45)
            if let art {
                if let still { picture(still, art) } else {
                    TimelineView(.animation(minimumInterval: 1 / 15)) { moment in picture(train.time(moment.date), art) }
                }
            }
        }
        .frame(width: scale.size.width, height: scale.size.height)
        .allowsHitTesting(false)
    }

    private func picture(_ now: Date, _ art: JourneyArt) -> some View {
        let kit = JourneyKit.kit(for: activity)
        return JourneyScene(instant: instant(now, kit), kit: kit, art: art, turns: helper.road.turns(at: now), fillsWrist: true)
    }

    private func instant(_ now: Date, _ kit: JourneyKit) -> RaceInstant {
        // Until the iPhone has said how far, it goes by at a usual speed. No figure is made of that.
        var instant = helper.road.instant(at: now) ?? RaceInstant(you: kit.usualSpeed * max(0, now.timeIntervalSince(helper.beganAt)))
        if dusk > 0 { instant.isStanding = true }
        instant.dusk = dusk
        // A level has a page to itself.
        (instant.stones, instant.bursts) = ([], [])
        return instant
    }
}

/// A level reached on the way, for as long as its fireworks last.
private struct WatchBesideLevel: View {
    let train: WatchTrain
    let helper: WatchBesideSession
    let art: JourneyArt?
    let skill: Skill
    let level: Int
    let scale: WatchBoardScale

    var body: some View {
        ZStack(alignment: .topLeading) {
            WatchTrainGlow(scale: scale)
            if let art {
                TimelineView(.animation(minimumInterval: 1 / 15)) { moment in
                    let seconds = helper.road.levelUp(at: train.time(moment.date))?.seconds ?? 0
                    let drawing = min(art.fireworks.count - 1, Int(seconds / JourneyFrame.bursts.seconds))
                    if drawing >= 0 { Image(uiImage: art.fireworks[drawing]).resizable().interpolation(.none).placed(scale, 14, -4, 180, 180) }
                }
            }
            Image(skill.assetName).resizable().interpolation(.none).scaledToFit().placed(scale, 62, 44, 84, 84)
            WatchBesideFigure(words: String(level), size: 58, colour: WatchTrainColour.figure, scale: scale)
                .accessibilityIdentifier("watch.beside.level")
                .placed(scale, 14, 140, 180, 54)
            WatchTrainLine(words: skill.displayName, sizes: [26, 22, 18], scale: scale).foregroundStyle(WatchTrainColour.cream).outlined(scale(1))
                .placed(scale, 24, 198, 160, 28)
        }
    }
}

/// The same river at night, still and dim, with everything where it is by day.
struct WatchBesideNight: View {
    let train: WatchTrain
    let helper: WatchBesideSession
    let activity: ActivityType
    let art: JourneyArt?
    let now: Date
    let pulse: Int?
    /// watchOS draws it every second. Once a minute, the heart and the gap would be old by the next.
    let isEverySecond: Bool
    let scale: WatchBoardScale

    private static let quiet = Color(hex: 0xB9B09A), pale = Color(hex: 0x8593A8)

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black
            WatchBesideScene(train: train, helper: helper, activity: activity, art: art, dusk: 0, still: now, scale: scale)
                .saturation(0.42).colorMultiply(Color(hex: 0x8C98B0))
            LinearGradient(stops: [.init(color: .black.opacity(0.78), location: 0), .init(color: .black.opacity(0.62), location: 0.5),
                                   .init(color: .black.opacity(0.22), location: 0.64), .init(color: .black.opacity(0.6), location: 1)], startPoint: .top, endPoint: .bottom)
            WatchMoon().fill(Color(hex: 0xB9C8DC)).placed(scale, 30, 14, 20, 20)
            if isEverySecond, let pulse {
                WatchRunHeart(size: scale(38)).saturation(0.7).brightness(-0.12).opacity(0.75).placed(scale, 28, 45, 38, 38)
                WatchBesideFigure(words: String(pulse), size: 60, colour: Self.quiet, scale: scale)
                    .accessibilityIdentifier("watch.beside.heart")
                    .placed(scale, 76, 38, 112, 52, alignment: .leading)
            } else if let state = helper.state {
                WatchBesideFigure(words: RunCopy.minutes(state.activeSeconds(at: now)), size: 46, colour: Self.quiet, scale: scale)
                    .placed(scale, 28, 42, 156, 46, alignment: .leading)
            }
            foot.font(IronroadStyle.gameFont(size: scale(20))).lineLimit(1).minimumScaleFactor(0.6).outlined(scale(1))
                .accessibilityIdentifier("watch.beside.night")
                .placed(scale, 14, 102, 180, 24)
            if let share = helper.road.share(at: now) { WatchEdgeRing(share: share, colour: Color(hex: 0x7D7225), scale: scale) }
        }
    }

    private var foot: Text {
        guard let state = helper.state else { return Text(verbatim: RaceWords.finding).foregroundStyle(Self.pale) }
        if let result = state.rivalResult {
            return Text(verbatim: result.youWon ? "You beat \(RowRivalInstant.name)" : "\(RowRivalInstant.name) won").foregroundStyle(Self.pale)
        }
        if state.pausedAt != nil { return Text(verbatim: RunCopy.pausedHead).foregroundStyle(WatchTrainColour.amber.opacity(0.75)) }
        let instant = helper.road.instant(at: now)
        if isEverySecond, helper.lostAt == nil, let rival = instant?.rival {
            return WatchBesideGap.rivalWords(rival.gap, size: scale(20), dimmed: true)
        }
        if isEverySecond, let race = WatchBesideGap(instant) {
            let gap = IronroadStyle.numberText(RaceWords.gap(race.gap), size: scale(20))
                .foregroundStyle((race.gap.rounded() >= 0 ? WatchTrainColour.done : WatchTrainColour.amber).opacity(0.65))
            return Text("\(Text(verbatim: race.name).foregroundStyle(Self.pale)) \(gap)")
        }
        guard let metres = state.metres else { return Text(verbatim: "") }
        return IronroadStyle.numberText(RunCopy.distance(metres, activity) + " " + RunCopy.distanceHead(activity), size: scale(20)).foregroundStyle(Self.pale)
    }
}

/// A crescent of ten pixels by ten.
private struct WatchMoon: Shape {
    private static let rows = ["...####...", "..###.....", ".###......", "###.......", "###.......", "###.......", "###......#", ".###...##.", "..######..", "...####..."]

    func path(in rect: CGRect) -> Path {
        let side = rect.width / 10
        return Path { path in
            for (row, line) in Self.rows.enumerated() {
                for (column, mark) in line.enumerated() where mark == "#" {
                    path.addRect(CGRect(x: rect.minX + CGFloat(column) * side, y: rect.minY + CGFloat(row) * side, width: side, height: side))
                }
            }
        }
    }
}
