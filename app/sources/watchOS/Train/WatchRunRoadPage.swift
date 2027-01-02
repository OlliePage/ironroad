import IronroadCore
import SwiftUI

/// A run or a walk on the wrist, on whichever page it is.
struct WatchRunHost: View {
    let run: WatchRun
    let page: WatchRun.Page
    /// Off TRAIN, with the result of the run just saved if there is one.
    let leave: (WorkoutOutcomePayload?) -> Void
    @State private var art: JourneyArt?

    var body: some View {
        Group {
            switch page {
            case .setUp: WatchRunSetUp(run: run)
            case .going: WatchRunGoing(run: run, art: art)
            case .paused: WatchRunPaused(run: run, art: art)
            case .finish: WatchRunFinish(run: run, done: leave)
            }
        }
        .loads($art, for: run.live.body?.race?.kit ?? .running)
    }
}

/// Turns the crown into whole notches. Up is more.
struct WatchCrown: ViewModifier {
    var isOn = true
    let turned: (Int) -> Void
    @State private var crown = 0.0
    @State private var notch = 0
    @FocusState private var hasCrown: Bool

    func body(content: Content) -> some View {
        content
            .focusable(isOn)
            .focused($hasCrown)
            .digitalCrownRotation($crown, from: -100_000, through: 100_000, by: 1, sensitivity: .low, isContinuous: false,
                                  isHapticFeedbackEnabled: true)
            .onChange(of: crown) { _, place in
                let next = Int(place.rounded())
                guard next != notch else { return }
                turned(next - notch)
                notch = next
            }
            .onAppear { hasCrown = isOn }
            .onChange(of: isOn) { hasCrown = isOn }
    }
}

/// The road and, beneath it, the figures. The crown or a finger goes from one
/// to the other. A touch brings up Pause, so that a wet sleeve cannot press it.
struct WatchRunGoing: View {
    let run: WatchRun
    let art: JourneyArt?
    @Environment(\.isLuminanceReduced) private var isWristDown

    var body: some View {
        WatchTrainPage { scale in
            if isWristDown {
                WatchRunWristDown(run: run, scale: scale)
            } else {
                Group {
                    if run.showsNumbers {
                        WatchRunNumbers(run: run, scale: scale).transition(.move(edge: .bottom))
                    } else {
                        WatchRunRoad(run: run, art: art, scale: scale).transition(.move(edge: .top))
                    }
                }
                WatchRunDots(isLower: run.showsNumbers, scale: scale)
                if run.showsPause { pause(scale) }
            }
        }
        .animation(.easeOut(duration: 0.3), value: run.showsNumbers)
        .contentShape(Rectangle())
        .onTapGesture { run.showsPause.toggle() }
        .gesture(DragGesture(minimumDistance: 20).onEnded { drag in
            guard abs(drag.translation.height) > abs(drag.translation.width) else { return }
            run.showsNumbers = drag.translation.height < 0
        })
        .modifier(WatchCrown { notches in run.showsNumbers = notches > 0 })
        .task(id: run.showsPause) {
            guard run.showsPause, !run.isPosed, (try? await Task.sleep(for: .seconds(4))) != nil else { return }
            run.showsPause = false
        }
        .containerIdentifier(run.showsNumbers ? "watch.run.numbers" : "watch.run.road")
    }

    private func pause(_ scale: WatchBoardScale) -> some View {
        Button(RunCopy.pause.uppercased()) {
            run.showsPause = false
            run.live.pause()
        }
        .buttonStyle(WatchTrainButtonStyle(look: .gold, scale: scale, width: 184, height: 52))
        .placed(scale, 12, 186, 184, 52)
        .accessibilityIdentifier("watch.run.pause")
    }
}

/// Which of two pages this is, one above the other.
struct WatchRunDots: View {
    let isLower: Bool
    var x: CGFloat = 198
    let scale: WatchBoardScale

    var body: some View {
        VStack(spacing: scale(5)) {
            ForEach([false, true], id: \.self) { place in
                Circle().fill(WatchTrainColour.cream.opacity(place == isLower ? 1 : 0.33)).frame(width: scale(6), height: scale(6))
            }
        }
        .placed(scale, x, 60, 6, 17)
        .allowsHitTesting(false)
    }
}

/// The road over the four figures that are read at a run.
private struct WatchRunRoad: View {
    let run: WatchRun
    let art: JourneyArt?
    let scale: WatchBoardScale

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            WatchRunScene(run: run, art: art, scale: scale)
            WatchRunBar(scale: scale)
            TimelineView(.periodic(from: run.live.body?.clock.startedAt ?? .now, by: 1)) { moment in
                if let reading = run.reading(at: run.time(moment.date)) {
                    let body = reading.body
                    let numbers = RunNumbers(reading)
                    let racing = reading.isMeasured && !run.showsPause && !body.clock.isPaused && !numbers.isTimed
                        && (body.activity == .running || body.activity == .walking)
                        && body.race?.instant(atRaceSeconds: body.clock.raceSeconds(at: reading.now)).rival != nil
                    WatchRunPanel(numbers: numbers, strip: reading.strip, isPauseUp: run.showsPause,
                                  racing: racing, scale: scale)
                }
            }
        }
    }
}

/// The four figures and the line at the foot, on the stone under the road.
struct WatchRunPanel: View {
    let numbers: RunNumbers
    let strip: RunStrip?
    /// It stands over all from the pace down.
    var isPauseUp = false
    var racing = false
    let scale: WatchBoardScale

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            left
            if racing {
                Text(numbers.clock).font(IronroadStyle.gameFont(size: scale(18)))
                    .foregroundStyle(WatchTrainColour.cream).lineLimit(1).minimumScaleFactor(0.7)
                    .shadow(color: .black, radius: 1)
                    .placed(scale, 22, 10, 96, 20, alignment: .leading)
                let current = (numbers.splits.last?.kilometre ?? 0) + 1
                Text(RaceWords.kilometre(current)).font(IronroadStyle.gameFont(size: scale(21)))
                    .foregroundStyle(WatchTrainColour.cream).lineLimit(1).minimumScaleFactor(0.7)
                    .placed(scale, 125, 178, 72, 28, alignment: .trailing)
            }
            LinearGradient(colors: [.clear, WatchTrainColour.line, .clear], startPoint: .top, endPoint: .bottom)
                .placed(scale, 118, 138, 1, 66)
            if let beats = numbers.beats {
                HStack(spacing: scale(5)) {
                    WatchRunHeart(size: scale(28))
                    Text(beats).font(IronroadStyle.gameFont(size: scale(36))).foregroundStyle(WatchTrainColour.cream).lineLimit(1)
                }
                .placed(scale, 125, 138, 80, 32, alignment: .leading)
                .accessibilityIdentifier("watch.run.heart")
            }
            if let pace = numbers.pace, !isPauseUp {
                HStack(alignment: .firstTextBaseline, spacing: scale(3)) {
                    Text(pace).font(IronroadStyle.gameFont(size: scale(numbers.sizes.pace))).foregroundStyle(numbers.paceColour)
                    Text(numbers.paceMark).font(IronroadStyle.gameFont(size: scale(15))).foregroundStyle(WatchTrainColour.quiet)
                }
                .lineLimit(1).minimumScaleFactor(0.7)
                .placed(scale, racing ? 12 : 128, 178, racing ? 104 : 76, 28, alignment: .leading)
                .accessibilityIdentifier("watch.run.pace")
            }
            if !isPauseUp { WatchRunStrip(strip: strip, scale: scale) }
        }
    }

    /// How far, and the next level. With a time set, or nothing to measure by, the clock stands in its place.
    @ViewBuilder
    private var left: some View {
        if let distance = numbers.distance, !numbers.isTimed {
            WatchRunDistance(distance: distance, head: numbers.distanceHead, size: numbers.sizes.panel, unit: 15, unitColour: WatchTrainColour.quiet, scale: scale)
                .placed(scale, 12, 130, 104, 54, alignment: .leading)
            if let line = numbers.next ?? numbers.xp, !isPauseUp, !racing {
                WatchTrainLine(words: line, sizes: [18, 15, 12.6], scale: scale)
                    .foregroundStyle(numbers.next == nil ? WatchTrainColour.quiet : WatchTrainColour.done)
                    .placed(scale, 12, 185, 104, 20, alignment: .leading)
                    .accessibilityIdentifier("watch.run.next")
            }
        } else {
            Text(numbers.clock).font(IronroadStyle.gameFont(size: scale(44))).foregroundStyle(WatchTrainColour.figure)
                .shadow(color: .black, radius: 0, x: scale(2), y: scale(2))
                .lineLimit(1).minimumScaleFactor(0.6)
                .placed(scale, 12, 138, 102, 44, alignment: .leading)
                .accessibilityIdentifier("watch.run.clock")
            if let distance = numbers.distance, !isPauseUp {
                WatchRunDistance(distance: distance, head: numbers.distanceHead, size: 26, unit: 15, unitColour: WatchTrainColour.quiet, scale: scale)
                    .placed(scale, 12, 183, 104, 24, alignment: .leading)
            } else if !isPauseUp {
                Text(numbers.isLooking ? RunCopy.lookingForYou : numbers.ofTime ?? RunCopy.noDistance)
                    .font(IronroadStyle.gameFont(size: scale(16))).foregroundStyle(WatchTrainColour.quiet)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .placed(scale, 12, 185, 104, 20, alignment: .leading)
            }
        }
    }
}

extension RunNumbers {
    /// The boards' own sizes: a row's distance has more figures in it, and "km/h" is wider than "/km".
    var sizes: (panel: CGFloat, page: CGFloat, pace: CGFloat) {
        distanceHead == RunCopy.metresHead ? (42, 52, 28) : paceHead == PaceUnit.kilometresPerHour.unit ? (54, 60, 24) : (54, 64, 28)
    }

    /// Green when at least as quick as whoever you race, and amber when slower. With nobody it is green when quicker than you have been.
    var paceColour: Color { isFast ? WatchTrainColour.done : isSlow ? WatchTrainColour.amber : WatchTrainColour.cream }
}

/// The heart beside its rate.
struct WatchRunHeart: View {
    let size: CGFloat

    var body: some View {
        Image(Skill.conditioning.assetName).resizable().interpolation(.none).frame(width: size, height: size)
    }
}

/// "4.18 km", the largest thing on its page. Its box is as tall as its letters, or they shrink to fit it.
struct WatchRunDistance: View {
    let distance: String
    /// "km", or "m" of a row.
    let head: String
    let size: CGFloat, unit: CGFloat
    let unitColour: Color
    let scale: WatchBoardScale

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: scale(3)) {
            IronroadStyle.numberText(distance, size: scale(size)).font(IronroadStyle.gameFont(size: scale(size))).foregroundStyle(WatchTrainColour.figure)
                .shadow(color: .black, radius: 0, x: scale(2), y: scale(2))
                .accessibilityIdentifier("watch.run.distance")
            Text(head).font(IronroadStyle.gameFont(size: scale(unit))).foregroundStyle(unitColour)
        }
        .lineLimit(1).minimumScaleFactor(0.6)
    }
}

/// "10:30" with "of 15 min" beside it, where a time was set.
struct WatchRunClock: View {
    let clock: String, ofTime: String
    let scale: WatchBoardScale

    var body: some View {
        HStack(spacing: scale(6)) {
            Text(clock).font(IronroadStyle.gameFont(size: scale(56))).foregroundStyle(WatchTrainColour.figure)
                .lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityIdentifier("watch.run.clock")
            Text(ofTime).font(IronroadStyle.gameFont(size: scale(17))).foregroundStyle(WatchTrainColour.cream)
                .lineLimit(2).frame(width: scale(48), alignment: .leading)
        }
    }
}

/// The bronze bar between the road and the stone.
struct WatchRunBar: View {
    let scale: WatchBoardScale

    var body: some View {
        LinearGradient(colors: [Color(hex: 0xE9BB6C), Color(hex: 0x7A5A2A)], startPoint: .top, endPoint: .bottom)
            .frame(width: scale.size.width, height: scale(4))
            .shadow(color: .black.opacity(0.7), radius: 2, y: 1)
            .offset(y: scale(128))
    }
}

/// The road across the top of the screen with everybody on it, at one of the
/// screen's points to a pixel of the art, fifteen pictures a second.
struct WatchRunScene: View {
    let run: WatchRun
    let art: JourneyArt?
    let scale: WatchBoardScale
    @Environment(\.isLuminanceReduced) private var isWristDown

    var body: some View {
        WatchRunWindow(scale: scale) {
            if let art, let body = run.live.body, let race = body.race {
                TimelineView(.animation(minimumInterval: 1 / 15, paused: isWristDown || !moves(body))) { moment in
                    let now = run.time(moment.date), reading = run.reading(at: now)
                    WatchRunPicture(instant: instant(race, body, reading, now), kit: race.kit, art: art,
                                    badge: reading.flatMap { WatchRunBadge($0) }, scale: scale)
                }
            }
        }
    }

    /// Standing still, nothing moves but a ghost that runs on, or slides to a new place.
    private func moves(_ body: RunBody) -> Bool {
        let now = run.time(.now)
        guard let held = body.clock.pausedFor(at: now) else { return true }
        guard held > 0.5, !run.isSliding(at: now), let race = body.race else { return true }
        let instant = race.instant(atRaceSeconds: body.clock.raceSeconds(at: now))
        if let rival = instant.rival, !rival.isStanding { return true }
        return instant.ghosts.contains { !$0.isStanding && GhostScale.isOnScreen(gap: (instant.you - $0.metres) / race.kit.metresToOne) }
    }

    private func instant(_ race: RaceState, _ body: RunBody, _ reading: RunReading?, _ now: Date) -> RaceInstant {
        var instant = race.instant(atRaceSeconds: body.clock.raceSeconds(at: now))
        guard let reading, !reading.isMeasured else { return instant }
        // Nothing measures it, or no longer. The road goes by at an ordinary pace, with nobody on it.
        let blind = RaceInstant(you: instant.you + body.clock.activeSeconds(at: now) * race.kit.usualSpeed)
        (instant.you, instant.isStanding) = (blind.you, body.clock.isPaused)
        (instant.ghosts, instant.stones, instant.name, instant.rival) = ([], [], nil, nil)
        return instant
    }
}

/// The top of the screen, down to the bar, with the road in it.
struct WatchRunWindow<Road: View>: View {
    let scale: WatchBoardScale
    @ViewBuilder let road: Road

    /// The road's foot is a little under the bar, so that the feet stand where the board has them.
    static func height(_ scale: WatchBoardScale) -> CGFloat { scale(132) + 11 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(hex: 0x2B2B45)
            road
        }
        .frame(width: scale.size.width, height: Self.height(scale))
        .frame(width: scale.size.width, height: scale(132), alignment: .top)
        .clipped()
        .allowsHitTesting(false)
    }
}

/// One moment of the road, with the badge over whoever you race.
struct WatchRunPicture: View {
    let instant: RaceInstant
    let kit: JourneyKit
    let art: JourneyArt
    var turns: Double?
    let badge: WatchRunBadge?
    let scale: WatchBoardScale

    private var height: CGFloat { WatchRunWindow<EmptyView>.height(scale) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            JourneyScene(instant: instant, kit: kit, art: art, turns: turns)
            if let rival = instant.rival, let words = RoadRook.forFigure(kit.figure) {
                let line = words.speech(rival, onWrist: true) ?? RoadRook.gap(rival.gap)
                WatchRoadSpeech(line: line, ahead: rival.gap <= 0, scale: scale, rivalName: instant.rivalName ?? RowRivalInstant.name)
                    .frame(width: scale(158), height: scale(25))
                    .anchorPreference(key: WatchRunBadgeBounds.self, value: .bounds) { $0 }
                    .frame(width: scale.size.width - scale(12)).offset(x: scale(6), y: scale(33))
            } else if let badge { WatchRunBadgeView(badge: badge, medal: instant.ghosts.first { $0.isMain }?.medal, middle: middle, top: top, scale: scale) }
        }
        .overlayPreferenceValue(WatchRunBadgeBounds.self) { badge in
            if instant.ghosts.contains(where: { !$0.isMain }) {
                GeometryReader { proxy in
                    WatchRunCoins(frame: JourneyFrame(instant, kit: kit, yourCycles: turns, width: proxy.size.width, height: proxy.size.height),
                                  badge: badge.map { proxy[$0] })
                }
            }
        }
    }

    /// Without the pull of a stroke, by which the badge would sway.
    private var middle: CGFloat {
        let width = scale.size.width, gap = instant.ghosts.first { $0.isMain }.map { (instant.you - $0.metres) / kit.metresToOne }
        return width / 2 + JourneyFrame.aside(kit, width: width, height: height) + (gap.map { GhostScale.offset(gap: $0, width: width) } ?? 0)
    }

    /// Just over the ghost's head, and under the system's clock. A boat's ghost is further up the river than a runner is up the road.
    private var top: CGFloat { max(scale(22), min(scale(kit.figure == .boat ? 30 : 40), height - 77 - scale(23))) }
}

/// The name and the gap over the ghost's head, or at the side they went off.
struct WatchRunBadgeView: View {
    let badge: WatchRunBadge
    /// Of whoever you race, if they hold one.
    var medal: Medal?
    let middle: CGFloat
    let top: CGFloat
    let scale: WatchBoardScale

    var body: some View {
        WatchRunBadgePlace(middle: place, left: scale(6), right: scale(14)) {
            HStack(spacing: scale(4)) {
                if let medal, case .ghost(_, _, _, let edge) = badge {
                    if edge == .behind { Text(verbatim: "‹").foregroundStyle(JourneyScene.ghostName) }
                    WatchRunCoin(medal: medal)
                }
                words.lineLimit(1).minimumScaleFactor(0.6).accessibilityIdentifier("watch.run.badge")
            }
            .font(IronroadStyle.gameFont(size: scale(17)))
            .padding(.horizontal, scale(7))
            .frame(height: scale(21))
            .background(RoundedRectangle(cornerRadius: scale(5)).fill(Color(hex: 0x141109).opacity(0.85)))
            .anchorPreference(key: WatchRunBadgeBounds.self, value: .bounds) { $0 }
        }
        .frame(width: scale.size.width, height: scale(21))
        .offset(y: top)
    }

    /// Off the screen, at that side of it. In front, over you.
    private var place: CGFloat {
        switch badge {
        case .inFront, .behind: scale.size.width / 2
        case .ghost(_, _, _, .behind?): -.greatestFiniteMagnitude / 4
        case .ghost(_, _, _, .ahead?): .greatestFiniteMagnitude / 4
        case .ghost(_, _, _, nil): middle
        }
    }

    private var words: Text {
        switch badge {
        case .inFront: return Text(verbatim: RaceWords.inFront).foregroundStyle(WatchTrainColour.figure)
        case .behind: return Text(verbatim: RaceWords.behind).foregroundStyle(WatchTrainColour.amber)
        case .ghost(let name, let gap, let isInFront, let edge):
            let name = Text(verbatim: name).foregroundStyle(JourneyScene.ghostName)
            let gap = IronroadStyle.numberText(gap, size: scale(17)).foregroundStyle(isInFront ? WatchTrainColour.done : WatchTrainColour.amber)
            let behind = Text(verbatim: edge == .behind && medal == nil ? "‹ " : "").foregroundStyle(JourneyScene.ghostName)
            let ahead = Text(verbatim: edge == .ahead ? " ›" : "").foregroundStyle(JourneyScene.ghostName)
            return Text("\(behind)\(name) \(gap)\(ahead)")
        }
    }
}

/// Puts one thing over a point, and never past the sides.
private struct WatchRunBadgePlace: Layout {
    let middle: CGFloat, left: CGFloat, right: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for badge in subviews {
            let size = badge.sizeThatFits(.init(width: bounds.width - left - right, height: nil))
            let place = min(max(middle - size.width / 2, left), bounds.width - right - size.width)
            badge.place(at: CGPoint(x: bounds.minX + place, y: bounds.minY), proposal: .init(size))
        }
    }
}

extension RunReading {
    /// Where nothing measures it a time that was set still fills it.
    var strip: RunStrip? {
        if let share = RunNumbers(self).line { return .line(share) }
        return isMeasured ? body.strip(at: now) : nil
    }
}

/// The whole run in one line at the foot: what is done, you, and the levels on the way.
struct WatchRunStrip: View {
    /// Nil where there is none to draw.
    let strip: RunStrip?
    let scale: WatchBoardScale

    var body: some View {
        if let strip {
            // Keep pictures above the line, so passing a level never covers its skill.
            let pins = (strip.levels.map(\.at) + strip.medals.map(\.at)).map { 164 * $0 }
            let step = min(19.0, 164.0 / Double(max(1, pins.count)))
            let side = max(1, step - 2)
            let places = GapChart.apart(pins, by: step, within: side / 2...(164 - side / 2))
            let rail: CGFloat = pins.isEmpty ? 220 : 230
            ZStack(alignment: .topLeading) {
                Color.clear
                Capsule().fill(WatchTrainColour.well)
                    .overlay(alignment: .leading) {
                        LinearGradient(colors: [Color(hex: 0xFFF27A), Color(hex: 0xD9B51E)], startPoint: .top, endPoint: .bottom)
                            .frame(width: scale(164) * strip.you)
                    }
                    .clipShape(Capsule())
                    .overlay { Capsule().strokeBorder(Color(hex: 0x6D5A38), lineWidth: 1) }
                    .placed(scale, 22, rail - 3, 164, 6)
                ForEach(places.indices, id: \.self) { index in
                    let x = 22 + places[index] - side / 2
                    if index < strip.levels.count {
                        let level = strip.levels[index]
                        SkillIcon(skill: level.skill).frame(width: scale(side * 0.78), height: scale(side * 0.78))
                            .frame(width: scale(side), height: scale(side))
                            .background(Circle().fill(Color(hex: 0x141109)))
                            .overlay { Circle().strokeBorder(level.isPassed ? WatchTrainColour.done : Color(hex: 0x6D5A38), lineWidth: scale(1)) }
                            .placed(scale, x, 226 - side, side, side)
                    } else {
                        WatchRunCoin(medal: strip.medals[index - strip.levels.count].medal)
                            .scaleEffect(scale(side) / WatchRunCoin.side)
                            .placed(scale, x, 226 - side, side, side)
                    }
                }
                if !strip.medals.isEmpty, let ghost = strip.ghost {
                    Rectangle().fill(Color(hex: 0x9FB4C9))
                        .placed(scale, 22 + 164 * ghost - 1.5, rail - 5, 3, 10)
                }
                Rectangle().fill(WatchTrainColour.figure).border(.black, width: scale(1.5))
                    .placed(scale, 22 + 164 * strip.you - 4, rail - 4, 8, 8)
            }
            .allowsHitTesting(false)
        }
    }
}

/// With the wrist down the screen is drawn once a minute: how far, how long and the gap, on black.
struct WatchRunWristDown: View {
    let run: WatchRun
    let scale: WatchBoardScale

    var body: some View {
        TimelineView(.everyMinute) { moment in
            let now = run.time(moment.date)
            if let reading = run.reading(at: now) {
                let numbers = RunNumbers(reading)
                ZStack(alignment: .topLeading) {
                    Color.black
                    // What was set comes first: the time, or how far.
                    if let distance = numbers.distance {
                        WatchRunDistance(distance: distance, head: numbers.distanceHead, size: numbers.isTimed ? 36 : 64, unit: 18, unitColour: WatchTrainColour.quiet, scale: scale)
                            .placed(scale, 16, numbers.isTimed ? 124 : 58, 180, numbers.isTimed ? 36 : 64, alignment: .leading)
                    }
                    Text(numbers.paused == nil ? RunCopy.minutes(reading.body.clock.activeSeconds(at: now)) : RunCopy.pausedHead)
                        .font(IronroadStyle.gameFont(size: scale(numbers.isTimed ? 56 : 36)))
                        .foregroundStyle(numbers.isTimed ? WatchTrainColour.figure : WatchTrainColour.cream)
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .placed(scale, 16, numbers.isTimed ? 58 : 124, 180, numbers.isTimed ? 64 : 36, alignment: .leading)
                    if let gap = numbers.gap {
                        Text("\(Text(verbatim: gap.name).foregroundStyle(JourneyScene.ghostName)) \(IronroadStyle.numberText(gap.words, size: scale(22)).foregroundStyle(gap.isInFront ? WatchTrainColour.done : WatchTrainColour.amber))")
                            .font(IronroadStyle.gameFont(size: scale(22))).lineLimit(1).minimumScaleFactor(0.6)
                            .placed(scale, 16, 170, 180, 26, alignment: .leading)
                    }
                }
            }
        }
        .containerIdentifier("watch.run.wrist-down")
    }
}

/// A single line under the clock on foot, or under the heart zones on the paired bike.
struct WatchRoadSpeech: View {
    let line: String
    let ahead: Bool
    let scale: WatchBoardScale
    var rivalName = RowRivalInstant.name

    var body: some View {
        let rim = Color(hex: 0xBD916E), plum = Color(hex: 0x231720)
        HStack(spacing: scale(6)) {
            Text(verbatim: rivalName).foregroundStyle(Color(hex: 0xEDC2F5))
            Text(verbatim: line).foregroundStyle(IronroadStyle.cream).frame(maxWidth: .infinity)
        }
        .font(IronroadStyle.gameFont(size: scale(17)))
        .lineLimit(1).minimumScaleFactor(0.65)
        .padding(.horizontal, scale(8))
        .frame(maxHeight: .infinity)
        .background(plum, in: RoundedRectangle(cornerRadius: scale(7)))
        .overlay(RoundedRectangle(cornerRadius: scale(7)).strokeBorder(rim, lineWidth: scale(1)))
        .overlay {
            GeometryReader { proxy in
                let x = proxy.size.width * (ahead ? 0.76 : 0.24), y = proxy.size.height - scale(1)
                let tip = Path { path in
                    path.move(to: CGPoint(x: x - scale(11), y: y))
                    path.addLine(to: CGPoint(x: x, y: y + scale(6)))
                    path.addLine(to: CGPoint(x: x, y: y))
                }
                tip.fill(plum)
                tip.stroke(rim, lineWidth: scale(1))
            }
        }
    }
}
