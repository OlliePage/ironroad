import Foundation
import IronroadCore
import Observation
import SwiftUI

/// Which page shows while this Watch helps with a workout on the iPhone. Every
/// tap on the wrist is `WatchBesideSession`'s, which needs no page for it.
@MainActor @Observable
final class WatchBesideFace {
    enum Page: Equatable { case lift, run, river, rest(BesideState.Rest), ready, record }

    static let readySeconds = 2.0
    static let recordSeconds = 3.0

    /// The player went back to the routines. The Watch goes on helping, and TRAIN shows this again.
    private(set) var isPutAway = false
    /// Of a race: the page with the figures, under the road.
    var showsNumbers = false
    enum RowPage: Int { case controls, river, numbers, zones }
    var rowPage = RowPage.river

    /// Controls and figures sit either side of the river. The crown also
    /// reaches the heart chart, just beyond the figures.
    func swipeRow(_ offset: CGSize) {
        if abs(offset.height) > abs(offset.width) {
            if rowPage == .river, offset.height < 0 { return showZones(true) }
            if rowPage == .zones { return showZones(offset.height < 0) }
        } else if rowPage == .zones {
            rowPage = .river
        } else if rowPage == .numbers, offset.width < 0 {
            return
        }
        turnRowPage(forward: (abs(offset.width) > abs(offset.height) ? offset.width : offset.height) < 0)
    }

    func showZones(_ show: Bool) {
        rowPage = show ? .zones : .river
        showsBack = false
    }

    func turnRowPage(forward: Bool) {
        guard let next = RowPage(rawValue: rowPage.rawValue + (forward ? 1 : -1)) else { return }
        rowPage = next
        showsBack = false
    }
    /// A touch on a race brings up the way back for a moment. The boards have no room for it.
    var showsBack = false
    /// The heart as the last set began. A rest's is green once it is back there.
    private(set) var pulseAtSet: Int?
    private var recordAt: Date?
    @ObservationIgnored private var heard: BesideState?
    /// The heart as the set in hand began.
    @ObservationIgnored private var pulseNow: Int?

    func putAway() { (isPutAway, showsBack) = (true, false) }
    func opened() { isPutAway = false }

    /// At every word from the iPhone, and once a second.
    func follow(_ state: BesideState?, pulse: Int?, now: Date) {
        if state?.workoutID != heard?.workoutID || state?.row?.phase != heard?.row?.phase {
            rowPage = .river
            showsBack = false
        } else if heard?.pausedAt != nil, state?.pausedAt == nil, rowPage == .controls {
            rowPage = .river
        }
        if state?.workoutID != heard?.workoutID { (heard, pulseNow, pulseAtSet, recordAt, showsNumbers) = (nil, nil, nil, nil, false) }
        if let state, let heard {
            if state.records > heard.records { recordAt = now }
            // Rest begins as a set is logged.
            if let rest = state.rest, rest.startedAt != heard.rest?.startedAt { (pulseAtSet, pulseNow) = (pulseNow ?? pulseAtSet, nil) }
        }
        heard = state
        // A set begins once the rest before it is over: the rest is what brings the heart down.
        if pulseNow == nil, let state, state.rest.map({ $0.endsAt <= now }) ?? true { pulseNow = pulse }
    }

    /// `isLost` while the iPhone cannot be heard. The road would only stand still then, and the page says what it waits for.
    /// `asked` is what the iPhone asked for help with, which is known before it has said a word.
    func page(_ state: BesideState?, asked: ActivityType? = nil, now: Date) -> Page {
        guard let state else { return asked == .rowing || asked == .cycling ? .river : .lift }
        if let recordAt, (0..<Self.recordSeconds).contains(now.timeIntervalSince(recordAt)) { return .record }
        if let rest = state.rest {
            if now < rest.endsAt { return .rest(rest) }
            if now < rest.endsAt + Self.readySeconds { return .ready }
        }
        guard state.kind != .lift else { return .lift }
        return state.kind == .row || state.kind == .ride ? .river : .run
    }

    #if DEBUG
    func pose(pulseAtSet: Int?, recordAt: Date?) { (self.pulseAtSet, self.recordAt) = (pulseAtSet, recordAt) }
    #endif
}

/// The recording device owns the session. Only a row that accepts commands
/// offers controls, and the displayed state always comes back from the host.
struct WatchBesideScreen: View {
    let train: WatchTrain
    let helper: WatchBesideSession
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @State private var art: JourneyArt?

    private var face: WatchBesideFace { train.besideFace }
    /// Of a row or a ride. A lift has no road.
    private var kit: JourneyKit? {
        river.map { .kit(for: $0) }
    }
    private var river: ActivityType? { helper.activity.flatMap { $0 == .rowing || $0 == .cycling ? $0 : nil } }
    private func shown(_ now: Date) -> WatchBesideFace.Page { face.page(helper.state, asked: helper.activity, now: now) }
    private var isOnRiver: Bool { !isWristDown && shown(train.time(.now)) == .river }
    /// The page under it, which there is while the iPhone tells of a race.
    private var hasNumbers: Bool { isOnRiver && helper.lostAt == nil && helper.state?.race != nil && helper.state?.metres != nil }
    private var rowPages: Bool { isOnRiver && helper.lostAt == nil && helper.state?.row?.phase == .live }

    var body: some View {
        Group {
            // The recorder has stopped the clock. Leave the result and its
            // buttons outside the live timeline, swipe and crown gestures.
            if isOnRiver, helper.lostAt == nil, let state = helper.state, state.kind == .row,
               let row = state.row, row.phase == .finish {
                WatchTrainPage { scale in
                    WatchRowRace(train: train, helper: helper, state: state, row: row, art: art,
                                 now: train.time(.now), pulse: nil, scale: scale)
                        .id(state.workoutID)
                    if face.showsBack {
                        WatchBesideBack(scale: scale, back: face.putAway).placed(scale, 14, 9, 30, 30)
                    }
                }
            } else {
                livePage
            }
        }
        .task(id: face.showsBack) {
            guard face.showsBack, (try? await Task.sleep(for: .seconds(4))) != nil else { return }
            face.showsBack = false
        }
        .loads($art, for: kit)
        .onChange(of: helper.state, initial: true) { follow() }
        .containerIdentifier("watch.beside")
    }

    private var livePage: some View {
        WatchTrainPage(hasStone: !isWristDown) { scale in
            if isWristDown {
                if let river {
                    // In a workout watchOS may draw it every second. When it does not, it says so.
                    TimelineView(.periodic(from: .now, by: 1)) { moment in
                        let now = train.time(moment.date)
                        WatchBesideNight(train: train, helper: helper, activity: river, art: art, now: now, pulse: helper.pulse(at: now),
                                         isEverySecond: isEverySecond(moment.cadence), scale: scale)
                    }
                } else {
                    TimelineView(.everyMinute) { moment in WatchBesideWristDown(state: helper.state, now: train.time(moment.date), scale: scale) }
                }
            } else {
                // The seconds change with the iPhone's own: a rest's from its end, a workout's from its beginning.
                TimelineView(.periodic(from: (helper.state?.rest?.endsAt ?? helper.state?.countsFrom ?? .now) - 3_600, by: 1)) { moment in
                    let now = train.time(moment.date)
                    ZStack(alignment: .topLeading) {
                        page(now, scale)
                        // A record's page leaves by itself, so it has no way back. The river shows its own at a touch.
                        let shown = shown(now)
                        if shown != .record, shown != .river || face.showsBack {
                            WatchBesideBack(scale: scale, back: face.putAway).placed(scale, 14, 9, 30, 30)
                        }
                    }
                    .onChange(of: moment.date) { follow() }
                }
            }
        }
        .animation(.easeOut(duration: 0.3), value: face.showsNumbers)
        .animation(.easeOut(duration: 0.18), value: face.rowPage)
        .contentShape(Rectangle())
        .onTapGesture { if isOnRiver { face.showsBack.toggle() } }
        .gesture(DragGesture(minimumDistance: 20).onEnded { drag in
            if rowPages { return face.swipeRow(drag.translation) }
            guard hasNumbers, abs(drag.translation.height) > abs(drag.translation.width) else { return }
            face.showsNumbers = drag.translation.height < 0
        })
        .modifier(WatchCrown(isOn: hasNumbers || rowPages) { notches in
            if rowPages { face.turnRowPage(forward: notches > 0) } else { face.showsNumbers = notches > 0 }
        })
    }

    private func follow() {
        let now = train.time(.now)
        face.follow(helper.state, pulse: helper.pulse(at: now), now: now)
    }

    private func isEverySecond(_ cadence: TimelineViewDefaultContext.Cadence) -> Bool {
        #if DEBUG
        if WatchTrainProof.besideState == .riverMinute { return false }
        #endif
        return cadence != .minutes
    }

    private var isWristDown: Bool {
        #if DEBUG
        isLuminanceReduced || WatchTrainProof.besideState?.isDown == true
        #else
        isLuminanceReduced
        #endif
    }

    @ViewBuilder
    private func page(_ now: Date, _ scale: WatchBoardScale) -> some View {
        let state = helper.state, pulse = helper.pulse(at: now)
        switch shown(now) {
        case .record: WatchBesideRecord(scale: scale)
        case .rest(let rest):
            WatchBesideRest(light: RestRoad.light(startedAt: rest.startedAt, endsAt: rest.endsAt, now: now), left: rest.endsAt.timeIntervalSince(now),
                            pulse: pulse, isBack: isBack(pulse), next: state?.next, scale: scale, rival: state?.rivalBody)
        case .ready: WatchBesideRest(light: 1, left: 0, pulse: pulse, isBack: isBack(pulse), next: state?.next, scale: scale)
        case .lift:
            WatchBesideLift(state: state, now: now, pulse: pulse, isLost: helper.lostAt != nil, isPad: helper.helpsPad, isMissing: helper.heartIsMissing(at: now), scale: scale)
        case .run:
            WatchBesideRun(state: state, now: now, pulse: pulse, zone: zone(pulse), isLost: helper.lostAt != nil, isPad: helper.helpsPad,
                           isMissing: helper.heartIsMissing(at: now), scale: scale)
        case .river: race(now, pulse, scale)
        }
    }

    private func zone(_ pulse: Int?) -> Int? { pulse.flatMap { train.run?.live.zone(of: Double($0)) } }

    /// The river or the road over the whole screen, and the figures under it (boards `WatchRowPlain` and `WatchRidePlain`).
    @ViewBuilder
    private func race(_ now: Date, _ pulse: Int?, _ scale: WatchBoardScale) -> some View {
        if helper.lostAt == nil, let state = helper.state, state.kind == .row, let row = state.row {
            WatchRowRace(train: train, helper: helper, state: state, row: row, art: art, now: now, pulse: pulse, scale: scale)
        } else if face.showsNumbers, helper.lostAt == nil, let state = helper.state, state.rivalResult == nil,
           let numbers = RunNumbers(state, now: now, beats: pulse, zone: zone(pulse), zoneSeconds: helper.zoneSeconds(at: now)) {
            ZStack(alignment: .topLeading) {
                WatchRunFigures(numbers: numbers, strip: helper.road.strip(at: now), hasZones: true, scale: scale)
                if pulse == nil, helper.heartIsMissing(at: now) {
                    WatchBesideNoHeart(scale: scale).placed(scale, 16, 98, 178, 44, alignment: .leading)
                }
                WatchRunDots(isLower: true, scale: scale)
            }
            .transition(.move(edge: .bottom))
        } else if let river {
            WatchBesideRiver(train: train, helper: helper, activity: river, art: art, now: now, pulse: pulse, zone: zone(pulse), showsBack: face.showsBack, scale: scale)
                .transition(.move(edge: .top))
        }
    }

    private func isBack(_ pulse: Int?) -> Bool {
        guard let pulse, let before = face.pulseAtSet else { return false }
        return pulse <= before
    }
}

// MARK: - The pages

/// Between two sets there is only a next one, and the time (board `WatchBesideSet`).
private struct WatchBesideLift: View {
    let state: BesideState?
    let now: Date
    let pulse: Int?
    let isLost: Bool, isPad: Bool, isMissing: Bool
    let scale: WatchBoardScale

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let pulse { WatchBesideHeart(pulse: pulse, scale: scale) }
            if let state { clock(state) }
            // The time has the heart's place, and the words are under it.
            if pulse == nil, isMissing { WatchBesideNoHeart(scale: scale).placed(scale, 22, 108, 170, 62, alignment: .topLeading) }
            if isLost {
                WatchBesideWaiting(isPad: isPad, scale: scale).placed(scale, 22, 186, 168, 50, alignment: .topLeading)
            } else if let next = state?.next {
                WatchBesideNext(name: next, colour: WatchTrainColour.cream, scale: scale).placed(scale, 22, 176, 168, 66, alignment: .topLeading)
            }
        }
    }

    private func clock(_ state: BesideState) -> some View {
        WatchBesideFigure(words: WorkoutLogCopy.clock(state.activeSeconds(at: now)), size: pulse == nil ? 64 : 44, colour: WatchTrainColour.figure, scale: scale)
            .accessibilityIdentifier("watch.beside.clock")
            .placed(scale, 22, pulse == nil ? 48 : 120, 172, pulse == nil ? 56 : 40, alignment: .leading)
    }
}

/// A run or a walk that the iPhone measures (board `WatchBesideRun`).
private struct WatchBesideRun: View {
    let state: BesideState?
    let now: Date
    let pulse: Int?
    /// Nil without the player's maximum heart rate.
    let zone: Int?
    let isLost: Bool, isPad: Bool, isMissing: Bool
    let scale: WatchBoardScale

    private var isPaused: Bool { state?.pausedAt != nil }
    private var activity: ActivityType { state?.activity ?? .running }
    private var time: String { WorkoutLogCopy.clock(state?.activeSeconds(at: now) ?? 0) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let pulse { WatchBesideHeart(pulse: pulse, scale: scale) } else if isMissing {
                WatchBesideNoHeart(scale: scale).placed(scale, 22, 48, 170, 62, alignment: .topLeading)
            }
            if isPaused {
                Text(RunCopy.pausedHead).font(IronroadStyle.gameFont(size: scale(30))).foregroundStyle(WatchTrainColour.amber).lineLimit(1)
                    .accessibilityIdentifier("watch.beside.paused")
                    .placed(scale, 22, 114, 160, 32, alignment: .leading)
            } else if let zone { bars(zone) }
            if isLost {
                WatchBesideWaiting(isPad: isPad, scale: scale).placed(scale, 22, 152, 168, 50, alignment: .topLeading)
                small
            } else if let metres = state?.metres {
                WatchRunDistance(distance: RunCopy.distance(metres, activity), head: RunCopy.distanceHead(activity), size: 58, unit: 18, unitColour: WatchTrainColour.quiet, scale: scale)
                    .outlined(scale(2)).placed(scale, 22, 146, 172, 58, alignment: .leading)
                small
            } else if state != nil {
                // Nothing measures it, so the time is all there is.
                WatchBesideFigure(words: time, size: 58, colour: isPaused ? WatchTrainColour.quiet : WatchTrainColour.figure, scale: scale)
                    .accessibilityIdentifier("watch.beside.clock")
                    .placed(scale, 22, 150, 172, 50, alignment: .leading)
            }
        }
    }

    private var small: some View {
        WatchBesideFigure(words: time, size: 28, colour: isPaused ? WatchTrainColour.quiet : WatchTrainColour.cream, edge: 0, scale: scale)
            .accessibilityIdentifier("watch.beside.clock")
            .placed(scale, 22, 204, 120, 28, alignment: .leading)
    }

    private func bars(_ zone: Int) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(WatchZoneBars.colours.indices, id: \.self) { index in
                RoundedRectangle(cornerRadius: scale(2)).fill(Color(hex: WatchZoneBars.colours[index]).opacity(index + 1 == zone ? 1 : 0.33))
                    .placed(scale, 22 + 34 * CGFloat(index), 114, 30, 9)
            }
            Text(RunCopy.zone(zone)).font(IronroadStyle.gameFont(size: scale(19)))
                .foregroundStyle(Color(hex: WatchZoneBars.colours[min(4, max(0, zone - 1))]))
                .lineLimit(1)
                .accessibilityIdentifier("watch.beside.zone")
                .placed(scale, 22, 124, 120, 22, alignment: .leading)
        }
    }
}

/// The road at rest, as for a workout of the Watch's own, and Ready at its end (boards `WatchBesideRest` and `WatchBesideReady`).
private struct WatchBesideRest: View {
    let light: Double
    let left: TimeInterval
    let pulse: Int?
    let isBack: Bool
    let next: String?
    let scale: WatchBoardScale
    var rival: OwnBody?

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let rival {
                RookRestScene(rival: rival, light: light, above: scale(109),
                              below: scale.size.height - scale(next == nil ? 222 : 179))
                    .frame(width: scale.size.width, height: scale.size.height)
            } else {
                WatchRestRoad(light: light, scale: scale)
            }
            LinearGradient(stops: [.init(color: WatchTrainColour.shade.opacity(0.6), location: 0), .init(color: .clear, location: 0.34)],
                           startPoint: .top, endPoint: .bottom)
            WatchEdgeRing(share: left > 0 ? 1 - light : 0, colour: WatchTrainColour.amber, scale: scale)
            if let pulse {
                HStack(spacing: scale(5)) {
                    WatchRunHeart(size: scale(20))
                    Text(String(pulse)).font(IronroadStyle.gameFont(size: scale(22)))
                        .foregroundStyle(isBack ? WatchTrainColour.done : WatchTrainColour.cream).outlined(scale(1)).lineLimit(1)
                        .accessibilityIdentifier("watch.beside.heart")
                }
                .placed(scale, 52, 14, 70, 20, alignment: .leading)
            }
            Text(left > 0 ? WorkoutLogCopy.clock(left.rounded(.up)) : WorkoutLogCopy.ready)
                .font(IronroadStyle.gameFont(size: scale(left > 0 ? 80 : 62)))
                .foregroundStyle(WatchTrainColour.figure).outlined(scale(2))
                .lineLimit(1).minimumScaleFactor(0.6)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("watch.beside.rest")
                .placed(scale, 6, 40, 196, 66)
            if let next {
                let words = next.split(separator: " ")
                // On one line two words would end at the figure's feet, so one stands over the other.
                WatchBesideName(name: words.count == 2 ? words.joined(separator: "\n") : next, sizes: [24, 21, 18, 15], scale: scale)
                    .foregroundStyle(WatchTrainColour.cream).outlined(scale(2))
                    .placed(scale, 18, 182, 118, 50, alignment: .bottomLeading)
            }
        }
    }
}

/// Which record it was is on the iPhone (board `WatchBesideRecord`).
private struct WatchBesideRecord: View {
    let scale: WatchBoardScale

    var body: some View {
        ZStack(alignment: .topLeading) {
            WatchTrainGlow(scale: scale)
            WatchRosette(side: scale(100)).placed(scale, 54, 42, 100, 100)
            Text(WorkoutLogCopy.newRecord)
                .font(IronroadStyle.gameFont(size: scale(38))).foregroundStyle(WatchTrainColour.figure).outlined(scale(2))
                .lineLimit(1).minimumScaleFactor(0.6)
                .fixedSize(horizontal: false, vertical: true)
                .placed(scale, 8, 158, 192, 40)
        }
        .containerIdentifier("watch.beside.record")
    }
}

/// Black, and drawn once a minute, so no seconds and no heart rate, which would be old (board `WatchBesideDown`).
private struct WatchBesideWristDown: View {
    let state: BesideState?
    let now: Date
    let scale: WatchBoardScale

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black
            if let state {
                Text(state.pausedAt == nil ? RunCopy.minutes(state.activeSeconds(at: now)) : RunCopy.pausedHead)
                    .font(IronroadStyle.gameFont(size: scale(44))).foregroundStyle(WatchTrainColour.cream).lineLimit(1)
                    .placed(scale, 22, 86, 172, 42, alignment: .leading)
                if let metres = state.metres {
                    let activity = state.activity ?? .running
                    WatchRunDistance(distance: RunCopy.distance(metres, activity), head: RunCopy.distanceHead(activity), size: 44, unit: 18, unitColour: WatchTrainColour.quiet, scale: scale)
                        .placed(scale, 22, 140, 172, 46, alignment: .leading)
                } else if let next = state.next {
                    WatchBesideNext(name: next, colour: WatchTrainColour.quiet, scale: scale).placed(scale, 22, 144, 168, 66, alignment: .topLeading)
                }
            }
        }
    }
}

// MARK: - Their parts

/// The largest thing on the page.
private struct WatchBesideHeart: View {
    let pulse: Int
    let scale: WatchBoardScale

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            WatchRunHeart(size: scale(50)).placed(scale, 22, 51, 50, 50)
            WatchBesideFigure(words: String(pulse), size: 84, colour: WatchTrainColour.cream, scale: scale)
                .accessibilityIdentifier("watch.beside.heart")
                .placed(scale, 81, 43, 122, 68, alignment: .leading)
        }
    }
}

struct WatchBesideFigure: View {
    let words: String
    let size: CGFloat
    let colour: Color
    var edge: CGFloat = 2
    let scale: WatchBoardScale

    var body: some View {
        Text(words).font(IronroadStyle.gameFont(size: scale(size))).foregroundStyle(colour).outlined(scale(edge))
            // "1:04:10" is longer than the board's "26:10".
            .lineLimit(1).minimumScaleFactor(0.5)
            // Its line is taller than its place, which would make the figures smaller.
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct WatchBesideNext: View {
    static let sizes: [CGFloat] = [24, 21, 18, 16, 14]

    let name: String
    let colour: Color
    let scale: WatchBoardScale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(WorkoutLogCopy.nextOnWatch).font(IronroadStyle.gameFont(size: scale(15))).foregroundStyle(WatchTrainColour.quiet)
                .lineLimit(1).frame(height: scale(17))
            WatchBesideName(name: name, sizes: Self.sizes, scale: scale).foregroundStyle(colour)
                .accessibilityIdentifier("watch.beside.next")
                .frame(width: scale(168), height: scale(49), alignment: .topLeading)
        }
    }
}

/// An exercise's whole name on two lines, at the largest of `sizes` that has room.
private struct WatchBesideName: View {
    let name: String
    let sizes: [CGFloat]
    let scale: WatchBoardScale

    var body: some View {
        ViewThatFits(in: .vertical) {
            ForEach(sizes, id: \.self) { size in
                Text(name).font(IronroadStyle.gameFont(size: scale(size))).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Only when the iPhone or the iPad is known to be gone, and never because it has nothing to say.
private struct WatchBesideWaiting: View {
    let isPad: Bool
    let scale: WatchBoardScale

    var body: some View {
        Text(isPad ? WorkoutLogCopy.waitingForPad : WorkoutLogCopy.waitingForPhone).font(IronroadStyle.gameFont(size: scale(24))).foregroundStyle(WatchTrainColour.amber)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: scale(140), alignment: .leading)
            .accessibilityIdentifier("watch.beside.waiting")
    }
}

struct WatchBesideNoHeart: View {
    let scale: WatchBoardScale

    var body: some View {
        Text(WorkoutLogCopy.noHeartRate).font(IronroadStyle.gameFont(size: scale(18))).foregroundStyle(WatchTrainColour.quiet)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: scale(150), alignment: .leading)
            .accessibilityIdentifier("watch.beside.no-heart")
    }
}

/// The way back, as on a set's page.
private struct WatchBesideBack: View {
    let scale: WatchBoardScale
    let back: () -> Void

    var body: some View {
        Button(action: back) {
            WatchTrainArrow(isForward: false).stroke(Color(hex: 0xFFE7B0), lineWidth: scale(2.8)).frame(width: scale(5.4), height: scale(10.5))
        }
        .buttonStyle(WatchTrainButtonStyle(look: .plain, scale: scale, width: 30, height: 30, corner: 15))
        .accessibilityIdentifier("watch.beside.back")
    }
}
