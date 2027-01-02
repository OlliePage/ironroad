import IronroadCore
import SwiftUI
import UIKit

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

    private var rivalName: String { helper.state?.rivalName ?? RowRivalInstant.name }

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
                        callout(RaceWords.distance(rival.gap, .rowing), "ahead of \(rivalName)", WatchTrainColour.done)
                    } else if rival.fellFor != nil, rival.gap.rounded() < 0 {
                        callout(RaceWords.distance(-rival.gap, .rowing), "behind \(rivalName)", WatchTrainColour.amber)
                    } else {
                        usual(moment)
                    }
                case .finish(let result):
                    let margin = abs(result.gapSeconds)
                    let time = margin < 1 ? "Under 1 s" : DiaryFormat.count(margin.rounded()) + " s"
                    callout(time, result.youWon ? "You beat \(rivalName)" : "\(rivalName) won",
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
        // The rider sits higher than the rower. Lift the bars with the
        // comparison so the ghost has room below them on the smallest wrist.
        let lift: CGFloat = activity == .cycling ? 11 : 5
        if let pulse {
            if !showsBack { WatchRunHeart(size: scale(42)).placed(scale, 28, 43, 42, 42) }
            WatchBesideFigure(words: String(pulse), size: 66, colour: WatchTrainColour.cream, scale: scale)
                .accessibilityIdentifier("watch.beside.heart")
                .placed(scale, 78, 37, 112, 56, alignment: .leading)
            if let zone { WatchZoneBars(zone: zone, scale: scale).placed(scale, 28, 97 - lift, 151, 16) }
        } else if let state = helper.state {
            // The time has the heart's place.
            WatchBesideFigure(words: WorkoutLogCopy.clock(state.activeSeconds(at: now)), size: 56, colour: WatchTrainColour.cream, scale: scale)
                .accessibilityIdentifier("watch.beside.clock")
                .placed(scale, 26, 34, 156, 50)
            if helper.heartIsMissing(at: now) { WatchBesideNoHeart(scale: scale).placed(scale, 29, 172, 150, 44) }
        }
        if activity == .cycling, case .rival(let rival) = moment,
           let line = RoadRook.forFigure(.bicycle)?.speech(rival, onWrist: true) {
            WatchRoadSpeech(line: line, ahead: rival.gap <= 0, scale: scale, rivalName: rivalName)
                .placed(scale, 25, 114 - lift, 158, 22)
        } else {
            plate(moment).placed(scale, 14, 116 - lift, 180, 24)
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
                return Text(verbatim: "\(rivalName) joined!").foregroundStyle(WatchTrainColour.figure)
            }
            return WatchBesideGap.rivalWords(rival.gap, size: scale(20), name: rivalName)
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
    static func rivalWords(_ metres: Double, size: CGFloat, name: String = RowRivalInstant.name, dimmed: Bool = false) -> Text {
        let gap = metres.rounded()
        let opacity = dimmed ? 0.65 : 1.0
        guard gap != 0 else { return Text(verbatim: "Level with \(name)").foregroundStyle(WatchTrainColour.cream.opacity(opacity)) }
        let distance = IronroadStyle.numberText(RaceWords.distance(abs(gap), .rowing), size: size)
        let words = gap > 0 ? Text("\(distance) ahead of \(name)") : Text("\(name) \(distance) ahead")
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

/// The pages on a row that can be controlled from the wrist. The workout
/// remains on the recording device, including when the player presses Save.
struct WatchRowRace: View {
    let train: WatchTrain
    let helper: WatchBesideSession
    let state: BesideState
    let row: BesideRow
    let art: JourneyArt?
    let now: Date
    let pulse: Int?
    let scale: WatchBoardScale
    @State private var discardRequest: BesideState?
    @State private var showsDetails = false

    private var rivalName: String { row.rivalName ?? RowRivalInstant.name }
    private var face: WatchBesideFace { train.besideFace }
    private var clock: String { WorkoutLogCopy.clock(state.activeSeconds(at: now)) }
    private var rowDistanceText: String { state.metres.map { RunCopy.distance($0, .rowing) } ?? RunCopy.noPace }
    private var figures: RunNumbers? { RunNumbers(state, now: now, beats: pulse) }
    private var rival: RowRivalInstant? { helper.road.instant(at: now)?.rival }
    private var isPaused: Bool { state.pausedAt != nil }

    var body: some View {
        ZStack(alignment: .topLeading) {
            IronroadStyle.background
            switch row.phase {
            case .setup: setup
            case .finish:
                if showsDetails { details } else { finish }
            case .live:
                switch face.rowPage {
                case .controls: controls
                case .numbers: numbers
                case .river: river
                case .zones: heartZones
                }
            }
        }
        .alert(RunCopy.discard(.rowing), isPresented: Binding(
            get: { discardRequest != nil }, set: { if !$0 { discardRequest = nil } }
        ), presenting: discardRequest) { requested in
            Button(RunCopy.keepIt, role: .cancel) {}
            Button(WorkoutLogCopy.discard, role: .destructive) { helper.requestRow(.discard, for: requested) }
        }
        .containerIdentifier("watch.beside.river")
    }

    private func line(_ words: String, _ size: CGFloat, _ colour: Color) -> some View {
        WatchTrainLine(words: words, sizes: [size, size * 0.9, size * 0.8, size * 0.7, size * 0.6, size * 0.55], scale: scale)
            .fixedSize(horizontal: false, vertical: true).foregroundStyle(colour)
    }

    @ViewBuilder
    private var heading: some View {
        if !face.showsBack {
            let live = row.phase == .live
            line(live ? clock : "Row", 21, live ? WatchTrainColour.cream : WatchTrainColour.figure)
                .placed(scale, live ? 22 : 24, 8, 102, 21, alignment: .leading)
                .accessibilityIdentifier("watch.row.title")
        }
    }

    private func button(_ title: String, _ action: BesideRowAction, _ look: WatchTrainButtonStyle.Look,
                        _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, size: CGFloat = 23) -> some View {
        Button {
            helper.requestRow(action, for: state)
        } label: {
            Text(verbatim: title).lineLimit(1).minimumScaleFactor(0.75)
        }
        .buttonStyle(WatchTrainButtonStyle(look: look, scale: scale, width: width, height: height, corner: height * (action == .start ? 0.38 : 0.43),
                                           text: size, onRiver: action != .start))
        .placed(scale, x, y, width, height)
        .accessibilityIdentifier("watch.row.\(action)")
    }

    @ViewBuilder
    private var setup: some View {
        WatchBesideScene(train: train, helper: helper, activity: .rowing, art: art, dusk: 0, still: now, scale: scale, height: 110)
        heading
        line(row.plannedMetres.map { RunCopy.metres($0) } ?? "Open row", 33, WatchTrainColour.figure)
            .placed(scale, 12, 115, 184, 34)
        if let previous = row.previousSeconds {
            line("\(RaceWords.lastTime)  \(RaceWords.time(previous))", 20, WatchTrainColour.cream).placed(scale, 12, 148, 184, 22)
        }
        let recorder = row.recorder ?? (helper.helpsPad ? .pad : nil)
        let connection = recorder == .pad ? "Via iPad" : recorder == .phone ? "Via iPhone" : "Linked session"
        line(row.rowerConnected ? connection : "Waiting for rower", 17,
             row.rowerConnected ? WatchTrainColour.done : WatchTrainColour.amber).placed(scale, 12, 170, 184, 20)
        button("Start row", .start, .gold, 18, 196, 172, 41).disabled(!row.rowerConnected).opacity(row.rowerConnected ? 1 : 0.5)
    }

    @ViewBuilder
    private var river: some View {
        if !isPaused, let up = helper.road.levelUp(at: now) {
            WatchBesideLevel(train: train, helper: helper, art: art, skill: up.mark.skill, level: up.mark.level, scale: scale)
        } else if !isPaused, let rival, (rival.passedFor != nil && rival.gap.rounded() > 0) || (rival.fellFor != nil && rival.gap.rounded() < 0) {
            WatchBesideScene(train: train, helper: helper, activity: .rowing, art: art, dusk: 0, scale: scale, headToHead: true)
            LinearGradient(colors: [.black.opacity(0.75), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: scale(160))
            heading
            let ahead = rival.gap > 0
            line(RaceWords.distance(abs(rival.gap), .rowing), 55, ahead ? WatchTrainColour.done : WatchTrainColour.amber)
                .placed(scale, 14, 35, 180, 56).accessibilityIdentifier("watch.beside.turn")
            line((ahead ? "ahead of " : "behind ") + rivalName, 24, WatchTrainColour.cream)
                .placed(scale, 14, 91, 180, 26)
        } else {
            WatchBesideScene(train: train, helper: helper, activity: .rowing, art: art, dusk: isPaused ? 0.8 : 0, scale: scale, height: 140)
            heading
            badge
            WatchTrainColour.line.placed(scale, 0, 140, 208, 2)
            distanceAndHeart(at: 163, large: false)
            line(figures?.pace ?? RunCopy.noPace, 27, figures?.paceColour ?? WatchTrainColour.cream)
                .placed(scale, 12, 184, 52, 28, alignment: .leading)
            line("/500 m", 16, WatchTrainColour.quiet).placed(scale, 65, 191, 55, 19, alignment: .leading)
            if let cadence = figures?.cadence {
                line("\(cadence) spm", 19, WatchTrainColour.cream).placed(scale, 119, 190, 76, 21, alignment: .trailing)
            }
            progress
            dots
            zoneLink(open: true)
        }
    }

    private var badge: some View {
        Group {
            if isPaused {
                line(RunCopy.pausedHead, 22, WatchTrainColour.amber)
            } else if !row.rowerConnected {
                line("Waiting for rower", 20, WatchTrainColour.amber)
            } else if let rival {
                if rival.joinedFor < RowRivalInstant.momentSeconds {
                    line("\(rivalName) joined!", 25, WatchTrainColour.figure)
                } else {
                    WatchBesideGap.rivalWords(rival.gap, size: scale(22), name: rivalName).font(IronroadStyle.gameFont(size: scale(22)))
                        .lineLimit(1).minimumScaleFactor(0.65)
                }
            } else if let ghost = WatchBesideGap(helper.road.instant(at: now)) {
                ghost.words(size: scale(20)).font(IronroadStyle.gameFont(size: scale(20))).lineLimit(1).minimumScaleFactor(0.65)
            }
        }
        .padding(.horizontal, scale(9)).frame(maxWidth: scale(176), minHeight: scale(29))
        .background(RoundedRectangle(cornerRadius: scale(5)).fill(Color.black.opacity(0.82)))
        .placed(scale, 16, 29, 176, 34)
        .accessibilityIdentifier("watch.beside.plate")
    }

    @ViewBuilder
    private func distanceAndHeart(at y: CGFloat, large: Bool) -> some View {
        if large {
            // On the figures page the unit sits just below the baseline.
            // Keep space for the heart even when a fifth digit arrives.
            HStack(alignment: .firstTextBaseline, spacing: scale(6)) {
                line(rowDistanceText, 47, WatchTrainColour.figure).accessibilityIdentifier("watch.run.distance")
                line(RunCopy.metresHead, 17, Color(hex: 0xAFA485)).offset(y: scale(4)).layoutPriority(1)
            }
            .placed(scale, 12, y - 24, pulse == nil ? 184 : 118, 48, alignment: .leading)
        } else {
            WatchRunDistance(distance: rowDistanceText, head: RunCopy.metresHead, size: 39, unit: 16,
                             unitColour: WatchTrainColour.quiet, scale: scale)
                .placed(scale, 10, y - 24, pulse == nil ? 184 : 118, 48, alignment: .leading)
        }
        if let pulse {
            HStack(spacing: scale(2)) {
                WatchRunHeart(size: scale(26))
                line(String(pulse), large ? 26 : 28, WatchTrainColour.cream)
            }
            .placed(scale, large ? 131 : 128, y - 16, 64, 32, alignment: .leading)
            .accessibilityIdentifier("watch.beside.heart")
        }
    }

    @ViewBuilder
    private var progress: some View {
        if let share = helper.road.share(at: now) {
            let fill = CGFloat(min(1, max(0, share))) * 170
            Capsule().fill(WatchTrainColour.toCome).placed(scale, 19, 221, 170, 5)
            Capsule().fill(WatchTrainColour.figure).placed(scale, 19, 221, fill, 5)
            Rectangle().fill(WatchTrainColour.figure).overlay(Rectangle().strokeBorder(Color.black, lineWidth: scale(1.5)))
                .placed(scale, 14 + fill, 218.5, 10, 10)
        }
    }

    private var dots: some View {
        HStack(spacing: scale(5)) {
            ForEach([WatchBesideFace.RowPage.controls, .river, .numbers], id: \.self) { page in
                Circle().fill(Color.white.opacity(page == face.rowPage ? 0.94 : 0.32)).frame(width: scale(5), height: scale(5))
            }
        }
        .placed(scale, face.rowPage == .river ? 56 : 84, 232, 40, 10)
    }

    private func zoneLink(open: Bool) -> some View {
        Button { face.showZones(open) } label: {
            HStack(spacing: scale(3)) {
                PixelIcon(rows: ["....w....", "...www...", "..ww.ww..", ".ww...ww.", "ww.....ww"])
                    .frame(width: scale(10), height: scale(10)).colorMultiply(WatchTrainColour.cream).scaleEffect(x: 1, y: open ? 1 : -1)
                line(open ? "Zones" : "River", 17, WatchTrainColour.cream)
            }
            .foregroundStyle(WatchTrainColour.cream)
            .frame(width: scale(72), height: scale(32))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .placed(scale, open ? 91 : 68, open ? 220 : 211, 72, 32)
        .accessibilityIdentifier(open ? "watch.row.showZones" : "watch.row.showRiver")
    }

    /// The active clock comes from the recorder. The heart readings, their
    /// freshness and the time in each zone belong to this Watch.
    @ViewBuilder
    private var heartZones: some View {
        heading
        let zone = pulse.flatMap { train.run?.live.zone(of: Double($0)) }
        let page = RunNumbers(state, now: now, beats: pulse, zone: zone, zoneSeconds: helper.zoneSeconds(at: now))
        if let beats = pulse {
            HStack(spacing: scale(3)) {
                WatchRunHeart(size: scale(30))
                line(String(beats), 36, WatchTrainColour.cream)
            }
            .placed(scale, 101, 38, 96, 36, alignment: .trailing)
            .accessibilityIdentifier("watch.row.zone.pulse")
        }
        if let page, let current = page.zones.first(where: \.isNow) {
            line(RunCopy.zone(current.number), 30, tint(current))
                .placed(scale, 12, 38, 88, 36, alignment: .leading)
                .accessibilityIdentifier("watch.row.zone.current")
            HStack(alignment: .bottom, spacing: scale(3)) {
                ForEach(page.zones, id: \.number) { zone in
                    let colour = tint(zone)
                    VStack(spacing: scale(2)) {
                        LinearGradient(colors: [colour.opacity(zone.isNow ? 1 : 0.74), colour.opacity(zone.isNow ? 0.76 : 0.32)],
                                       startPoint: .top, endPoint: .bottom)
                            .overlay(alignment: .top) { colour.frame(height: scale(zone.isNow ? 4 : 2)) }
                            .frame(height: scale(max(4, 86 * zone.share)))
                        line("Z\(zone.number)", 16, zone.isNow ? colour : WatchTrainColour.quiet)
                        line(zone.time, 18, zone.isNow ? colour : zone.isEmpty ? WatchTrainColour.quiet : WatchTrainColour.cream)
                            .frame(height: scale(19))
                            .accessibilityIdentifier("watch.row.zone.\(zone.number).time")
                    }
                    .frame(width: scale(35))
                }
            }
            .placed(scale, 10.5, 79, 187, 130, alignment: .bottom)
            .containerIdentifier("watch.row.zones")
        } else {
            let status = isPaused ? RunCopy.pausedHead : pulse == nil ? "Waiting for pulse" : "Zones unavailable"
            line(status, 22, WatchTrainColour.cream).placed(scale, 12, 103, 184, 32)
        }
        zoneLink(open: false)
    }

    private func tint(_ zone: RunNumbers.Zone) -> Color {
        zone.isEmpty && !zone.isNow ? WatchTrainColour.toCome : Color(hex: WatchZoneBars.colours[zone.number - 1])
    }

    @ViewBuilder
    private var controls: some View {
        heading
        line("\(rowDistanceText) m", 36, WatchTrainColour.figure).placed(scale, 14, 41, 180, 38)
        button(isPaused ? "Resume" : RunCopy.pause, isPaused ? .resume : .pause, .plain, 12.5, 93.5, 183, 52, size: 23.5)
        button(RunCopy.finish, .finish, .gold, 12, 157, 184, 53, size: 23.5)
        dots
    }

    @ViewBuilder
    private var numbers: some View {
        heading
        distanceAndHeart(at: 60.5, large: true)
        cell(figures?.pace ?? RunCopy.noPace, RunCopy.rowPace, 12, 110, figures?.paceColour ?? WatchTrainColour.cream)
        cell(figures?.cadence ?? RunCopy.noPace, RunCopy.strokes, 116, 110, WatchTrainColour.cream)
        Color(hex: 0x72562B).placed(scale, 12.5, 154.5, 183, 1)
        if let rival { lead(rivalName, rival.gap, 176, WatchTrainColour.cream) }
        if let ghost = WatchBesideGap(helper.road.instant(at: now)) { lead(ghost.name, ghost.gap, 205, JourneyScene.ghostName) }
        dots
    }

    @ViewBuilder
    private func lead(_ name: String, _ gap: Double, _ y: CGFloat, _ colour: Color) -> some View {
        let words = gap.rounded() == 0 ? "Level" : RaceWords.distance(abs(gap), .rowing) + (gap > 0 ? " back" : " ahead")
        line(name, 21, colour).placed(scale, 13, y - 12, 84, 24, alignment: .leading)
        line(words, 20, gap >= 0 ? WatchTrainColour.done : Color(hex: 0xFFB045)).placed(scale, 99, y - 12, 95, 24, alignment: .trailing)
    }

    @ViewBuilder
    private func cell(_ value: String, _ name: String, _ x: CGFloat, _ y: CGFloat, _ colour: Color) -> some View {
        line(value, 31.5, colour).placed(scale, x, y - 17, 86, 34, alignment: .leading)
        line(name, 16, Color(hex: 0xAFA485)).placed(scale, x, y + 13, 86, 20, alignment: .leading)
    }

    /// Hold both boats at the crossing while the recorder waits for Save.
    /// A later coast or an expired live message must never reverse the result.
    private var crossing: RaceInstant {
        let distance = state.metres ?? 0
        let finish = state.rivalResult == nil ? distance : (row.plannedMetres ?? distance)
        var picture = RaceInstant(you: finish)
        picture.isStanding = true
        guard let result = state.rivalResult else { return picture }
        let speed = result.rivalSeconds > 0 ? finish / result.rivalSeconds : 0
        let lead = abs(result.gapSeconds) < 0.05 ? 0 : result.gapSeconds * speed
        picture.rivalBody = state.rivalBody
        picture.rival = RowRivalInstant(metres: finish - lead, gap: lead, metresPerSecond: speed,
                                        joinedFor: result.yourSeconds, isStanding: true)
        return picture
    }

    private var verdict: String {
        guard let result = state.rivalResult else { return "Row complete" }
        if abs(result.gapSeconds) < 0.05 { return "\(rivalName) wins the tie" }
        return result.youWon ? "You beat \(rivalName)" : "\(rivalName) won"
    }

    @ViewBuilder
    private var details: some View {
        ZStack {
            if let art {
                JourneyScene(instant: crossing, kit: .rowing, art: art, isBare: true, fillsWrist: true)
            }
            LinearGradient(colors: [.black.opacity(0.7), .black.opacity(0.22), .clear], startPoint: .top, endPoint: .bottom)
        }
        .frame(width: scale.size.width, height: scale(152)).clipped().allowsHitTesting(false)
        VStack(spacing: scale(2)) {
            line("\(rowDistanceText) m", 29, WatchTrainColour.figure)
            line(clock, 23, WatchTrainColour.cream)
        }
        .outlined(scale(1.5)).placed(scale, 12, 25, 184, 50)
        .containerIdentifier("watch.row.details.sheet")
        if let xp = row.xpWaiting {
            line("\(DiaryFormat.count(Double(xp))) \(WorkoutLogCopy.xpWaiting)", 21, WatchTrainColour.figure)
                .placed(scale, 10, 158, 188, 26).accessibilityIdentifier("watch.row.xp")
        }
        Button { showsDetails = false } label: {
            Text("Back to finish")
        }
        .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 166, height: 42,
                                           corner: 18, text: 21, onRiver: true))
        .placed(scale, 21, 189, 166, 42)
        .accessibilityIdentifier("watch.row.return")
    }

    @ViewBuilder
    private var finish: some View {
        ZStack(alignment: .top) {
            if let art {
                JourneyScene(instant: crossing, kit: .rowing, art: art, isBare: true, fillsWrist: true)
            }
            LinearGradient(stops: [.init(color: .black.opacity(0.7), location: 0),
                                   .init(color: .black.opacity(0.22), location: 0.45),
                                   .init(color: .clear, location: 0.62),
                                   .init(color: .clear, location: 0.86),
                                   .init(color: IronroadStyle.background, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .frame(width: scale.size.width, height: scale(157)).clipped()
        .contentShape(Rectangle())
        .onTapGesture { face.showsBack.toggle() }
        // The system status bar intercepts touches beside the clock.
        // Make the verdict itself the target, clear of both the clock and Save.
        // On the small Watch the distant boat sits higher against the bank.
        // Keep its rower clear of the second line without shrinking the tap area.
        let compact = scale.size.width < 190
        Button { showsDetails = true } label: {
            VStack(spacing: 0) {
                line(verdict, compact ? 25 : 29, state.rivalResult?.youWon == false ? WatchTrainColour.cream : WatchTrainColour.figure)
                HStack(spacing: scale(5)) {
                    if let result = state.rivalResult, abs(result.gapSeconds) >= 0.05 {
                        let seconds = abs(result.gapSeconds)
                        let margin = seconds.rounded() < 60 ? DiaryFormat.count(seconds.rounded()) + " s" : RaceWords.time(seconds)
                        line(seconds < 1 ? "by under 1 s" : "by " + margin, compact ? 18 : 21, WatchTrainColour.cream)
                    } else {
                        line("Details", compact ? 18 : 20, WatchTrainColour.cream)
                    }
                    PixelIcon(rows: ["..wwwww..", ".w.....w.", "w...w...w", "w.......w", "w..ww...w", "w...w...w", "w..www..w", ".w.....w.", "..wwwww.."]).frame(width: scale(14), height: scale(14)).colorMultiply(WatchTrainColour.cream)
                        .foregroundStyle(WatchTrainColour.cream)
                }
            }
            .outlined(scale(1.5))
            .frame(width: scale(190), height: scale(58), alignment: .top).contentShape(Rectangle())
        }
        .buttonStyle(.plain).placed(scale, 9, compact ? 30 : 36, 190, 58)
        .accessibilityIdentifier("watch.row.details")
        .containerIdentifier("watch.row.result")
        button(WorkoutLogCopy.saveOnWatch, .save, .gold, 15, 151, 178, 44, size: 24)
        Button { helper.requestRow(.keepGoing, for: state) } label: {
            line(WorkoutLogCopy.keepGoing, 21, WatchTrainColour.cream)
                .frame(width: scale(115), height: scale(42)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).placed(scale, 22, 197, 115, 42)
        .accessibilityIdentifier("watch.row.keepGoing")
        Button { discardRequest = state } label: {
            PixelIcon(rows: ["...www...", "..w...w..", "wwwwwwwww", ".w.....w.", ".w.w.w.w.", ".w.w.w.w.", ".w.w.w.w.", ".w.....w.", "..wwwww.."]).frame(width: scale(17), height: scale(17)).colorMultiply(Color(hex: 0xFF9982))
                .foregroundStyle(Color(hex: 0xFF9982))
                .frame(width: scale(44), height: scale(42)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).placed(scale, 139, 197, 44, 42)
        .accessibilityIdentifier("watch.row.discard")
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
    var height: CGFloat?
    var headToHead = false

    var body: some View {
        ZStack {
            Color(hex: 0x2B2B45)
            if let art {
                if let still { picture(still, art) } else {
                    TimelineView(.animation(minimumInterval: 1 / 15)) { moment in picture(train.time(moment.date), art) }
                }
            }
        }
        .frame(width: scale.size.width, height: height.map { scale($0) } ?? scale.size.height)
        .clipped()
        .allowsHitTesting(false)
    }

    private func picture(_ now: Date, _ art: JourneyArt) -> some View {
        let kit = JourneyKit.kit(for: activity)
        return JourneyScene(instant: instant(now, kit), kit: kit, art: art, turns: helper.road.turns(at: now), fillsWrist: true)
    }

    private func instant(_ now: Date, _ kit: JourneyKit) -> RaceInstant {
        // Until the iPhone has said how far, it goes by at a usual speed. No figure is made of that.
        var instant = helper.road.instant(at: now) ?? RaceInstant(you: kit.usualSpeed * max(0, now.timeIntervalSince(helper.beganAt)))
        if helper.state?.row?.phase == .setup {
            instant = RaceInstant(you: 0)
            instant.isStanding = true
        }
        if headToHead { instant.ghosts = [] }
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
            return Text(verbatim: result.youWon ? "You beat \(state.rivalName ?? RowRivalInstant.name)" : "\(state.rivalName ?? RowRivalInstant.name) won").foregroundStyle(Self.pale)
        }
        if state.pausedAt != nil { return Text(verbatim: RunCopy.pausedHead).foregroundStyle(WatchTrainColour.amber.opacity(0.75)) }
        let instant = helper.road.instant(at: now)
        if isEverySecond, helper.lostAt == nil, let rival = instant?.rival {
            return WatchBesideGap.rivalWords(rival.gap, size: scale(20), name: state.rivalName ?? RowRivalInstant.name, dimmed: true)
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

/// The recorder has saved the row and the server has put this exact piece back.
struct WatchRowDrop: View {
    let item: ItemDefinition
    let done: () -> Void

    var body: some View {
        WatchTrainPage(hasStone: false) { scale in
            IronroadStyle.background
            WatchTrainLine(words: "Rare drop", sizes: [20, 18, 16], scale: scale)
                .foregroundStyle(WatchTrainColour.amber)
                .placed(scale, 22, 7, 110, 23, alignment: .leading)
            let tile = RoundedRectangle(cornerRadius: scale(16))
            tile.fill(WatchTrainColour.well)
                .overlay { tile.strokeBorder(WatchTrainColour.line, lineWidth: scale(1.5)) }
                .overlay {
                    // The Watch build packs item art as loose PNGs. Use the same
                    // cropped CGImage as the bag when UIKit can find it by name.
                    if UIImage(named: item.assetName)?.cgImage != nil {
                        ItemSlotArtwork(assetName: item.assetName).frame(width: scale(82), height: scale(82))
                    } else if let path = Bundle.main.path(forResource: item.assetName, ofType: "png"),
                              let art = UIImage(contentsOfFile: path)?.cgImage {
                        Image(decorative: art, scale: 1).resizable().interpolation(.high).scaledToFit()
                            .frame(width: scale(86), height: scale(86))
                    }
                }
                .placed(scale, 60, 40, 88, 88)
            WatchTrainLine(words: item.name, sizes: [26, 25, 24, 23, 22, 21, 20, 19, 18, 16], scale: scale)
                .foregroundStyle(WatchTrainColour.figure)
                .placed(scale, 7, 131, 194, 30)
            WatchTrainLine(words: "Back in your bag", sizes: [19, 18, 17, 16, 15.2], scale: scale)
                .foregroundStyle(WatchTrainColour.cream)
                .placed(scale, 10, 161, 188, 23)
            Button("Done", action: done)
                .buttonStyle(WatchTrainButtonStyle(look: .gold, scale: scale, width: 166, height: 44, corner: 18, text: 24))
                .placed(scale, 21, 193, 166, 44)
                .accessibilityIdentifier("watch.row.drop.done")
        }
        .containerIdentifier("watch.row.drop")
    }
}
