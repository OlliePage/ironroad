import IronroadCore
import SwiftUI

/// What the pages of a run can do. The screens know nothing more of what records it.
@MainActor
struct RunActions {
    var pause: () -> Void = {}
    var resume: () -> Void = {}
    var finish: () -> Void = {}
    var keepGoing: () -> Void = {}
    /// Metres the player says it was.
    var type: (Double) -> Void = { _ in }
    /// The average a gym bike's screen shows. Nil once the field is empty again.
    var typeWatts: (Double?) -> Void = { _ in }
    /// Seconds the player says it took, where it was left going.
    var typeSeconds: (Double) -> Void = { _ in }
    var save: () -> Void = {}
    var discard: () -> Void = {}
    /// The finish is closed, with what was paid if it was seen.
    var leave: () -> Void = {}
    /// Of a guided stretch: on to the next hold, and 15 seconds more of this one.
    var skipHold: () -> Void = {}
    var holdLonger: () -> Void = {}
    var inviteSwimRival: (UUID) async -> Void = { _ in }
}

/// Draws a run once a second, on the second of its own clock.
struct RunTimeline<Content: View>: View {
    let read: (Date) -> RunReading
    @ViewBuilder let content: (RunReading) -> Content
    @Environment(\.workoutInstant) private var still

    var body: some View {
        if let still {
            content(read(still))
        } else {
            let reading = read(.now), clock = reading.body.clock
            let shown = clock.pausedFor(at: reading.now) ?? clock.activeSeconds(at: reading.now)
            TimelineView(.periodic(from: reading.now.addingTimeInterval(shown.rounded(.down) - shown), by: 1)) { timeline in
                // The tick itself can come a hair before its second.
                content(read(timeline.date.addingTimeInterval(0.02)))
            }
        }
    }
}

/// A run in numbers, in one column: board `RunPlain`. With nothing to measure
/// it, the clock has the distance's place. Nothing on it slides or bounces.
struct TrainRunNumbers: View {
    let read: (Date) -> RunReading
    let isPad: Bool
    let actions: RunActions
    /// The switch to the road. Nil where there is no race to show.
    var showsRoad: Binding<Bool>?
    @State private var width: CGFloat = 358

    var body: some View {
        RunTimeline(read: read) { reading in
            let page = RunNumbers(reading)
            VStack(spacing: 0) {
                HStack {
                    IronroadStyle.wordsText(page.title, size: 26).font(IronroadStyle.gameFont(size: 26)).foregroundStyle(IronroadStyle.figure)
                        .accessibilityIdentifier("train.run.title")
                    Spacer(minLength: 0)
                    if let showsRoad { TrainRunViewSwitch(showsRoad: showsRoad, ground: reading.body.ground).padding(.trailing, isPad ? 0 : -8) }
                }
                .frame(height: 44)
                if page.xp != nil { RunXPLine(page: page).padding(.top, 22) }
                if page.distance != nil {
                    if let strip = reading.body.strip(at: reading.now) { TrainRunStrip(strip: strip).padding(.top, 8) }
                } else if page.isLooking, let line = page.line {
                    TrainRunStrip(strip: .line(line)).padding(.top, 8)
                }
                if page.distance == nil, !page.isLooking {
                    // The clock is all there is, so it has the middle of the page.
                    Spacer(minLength: 0)
                    RunBackdrop(page: page, clock: width / 2, scale: isPad && page.beats != nil ? min(1.8, max(1, width / 358)) : 1)
                    if let line = page.line { TrainRunStrip(strip: .line(line)).padding(.top, page.beats == nil ? 32 : 18) }
                    Spacer(minLength: 0)
                } else {
                    RunBackdrop(page: page).padding(.top, page.xp == nil ? 38 : showsRoad == nil ? 44 : 6)
                }
                if page.distance != nil || page.isLooking { RunFigures(page: page).padding(.top, 16) }
                let medals: [RunMedalGaps.Gap] = page.distance == nil ? [] : reading.body.race.map { race in
                    RunMedalGaps.read(race.instant(atRaceSeconds: reading.body.clock.raceSeconds(at: reading.now)))
                } ?? []
                if !medals.isEmpty { RunMedalGaps(gaps: medals).padding(.top, 18) }
                if page.distance != nil || page.isLooking {
                    RunSplitBars(splits: Array(page.splits.suffix(medals.isEmpty ? page.splits.count : 3)), row: 47).padding(.top, medals.isEmpty ? 26 : 16)
                }
            }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
            .padding(.horizontal, isPad ? 28 : 22)
        }
        .safeAreaInset(edge: .bottom, spacing: 8) {
            RunButtons(isPaused: false, height: 60, text: 24, gap: 12, actions: actions)
                .padding(.horizontal, isPad ? 28 : 16)
                .padding(.bottom, isPad ? 24 : 18)
        }
        .padding(.top, isPad ? 24 : 0)
        .background(IronroadStyle.background.ignoresSafeArea())
        .containerIdentifier("train.run.numbers")
    }
}

// MARK: - Its parts

/// "25,377 XP", and at the other end "4 levels up", or "62 in 820 m" while there is none.
struct RunXPLine: View {
    let page: RunNumbers
    var size: CGFloat = 26, next: CGFloat = 20

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            if let paid = page.xp {
                IronroadStyle.numberText(paid, size: size).font(IronroadStyle.gameFont(size: size)).foregroundStyle(IronroadStyle.figure)
                    .accessibilityIdentifier("train.run.xp")
            }
            Spacer(minLength: 0)
            if let further = page.levelsUp ?? page.next {
                IronroadStyle.numberText(further, size: next).font(IronroadStyle.gameFont(size: next)).foregroundStyle(TrainPalette.good)
                    .accessibilityIdentifier(page.levelsUp == nil ? "train.run.next-level" : "train.run.levels-up")
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(height: size)
    }
}

/// The distance and the heart in front of the time in each zone. The clock
/// takes the distance's place where a time was set, and where nothing measures one.
struct RunBackdrop: View {
    let page: RunNumbers
    var clock: CGFloat = 148
    /// An iPad's column is wider than an iPhone's, and all of it grows with the heart in it (board `PadRunTallHeart`).
    var scale: CGFloat = 1
    private var hasHeart: Bool { page.beats != nil }
    /// A row's metres and a ride's longer kilometres are drawn smaller than a run's: boards `RowPlain`, `RidePlain` and `RunPlain`.
    private var far: CGFloat { page.unit == .per500Metres ? 128 : page.unit == .kilometresPerHour ? 132 : 148 }
    /// The clock is all there is to tell.
    private var isAlone: Bool { page.distance == nil && !page.isLooking && !hasHeart }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if !page.zones.isEmpty {
                RunZoneBars(zones: page.zones, height: 226 * scale, gap: 4, label: 18 * scale, time: 16 * scale).frame(height: 250 * scale, alignment: .top)
            }
            VStack(alignment: .leading, spacing: 0) {
                Group {
                    if page.isLooking {
                        Text(page.lookingWords).font(IronroadStyle.gameFont(size: 44)).foregroundStyle(IronroadStyle.figure)
                            .accessibilityIdentifier("train.run.looking")
                    } else if let words = page.distance, !page.isTimed {
                        HStack(alignment: .lastTextBaseline, spacing: 10) {
                            RunBigFigure(words: words, size: far, id: "train.run.distance").foregroundStyle(IronroadStyle.figure)
                            Text(page.distanceHead).font(IronroadStyle.gameFont(size: 30)).foregroundStyle(IronroadStyle.cream).fixedSize()
                        }
                        // Their figures begin at one height, whatever their size.
                        .offset(y: (far - 148) * 0.375)
                    } else {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .lastTextBaseline, spacing: 10) {
                                RunBigFigure(words: page.clock, size: isAlone ? clock : 148 * scale, id: "train.run.clock").foregroundStyle(IronroadStyle.figure)
                                if !isAlone, let whole = page.ofTime { RunOfTime(words: whole, size: 30 * scale) }
                            }
                            if isAlone {
                                Text(page.ofTime ?? RunCopy.time).font(IronroadStyle.gameFont(size: clock / 6)).foregroundStyle(IronroadStyle.muted)
                            }
                        }
                    }
                }
                .darkEdge(2)
                .frame(height: isAlone ? clock * 1.05 : 116 * scale)
                HeartOrGone { if let heart = page.beats {
                    HStack(spacing: 12 * scale) {
                        // As large as it is drawn, without the shrinking that makes the skills' icons all one size.
                        SkillIcon(skill: .conditioning).scaleEffect(1 / Skill.conditioning.iconScale).frame(width: 66 * scale, height: 66 * scale)
                        RunBigFigure(words: heart, size: 96 * scale, id: "train.run.beats").foregroundStyle(IronroadStyle.cream)
                    }
                    .darkEdge(2)
                    .frame(height: 76 * scale)
                    // Under a distance there is a little more room than under a clock.
                    .padding(.top, page.distance == nil ? 5 * scale : 10)
                } }
            }
            .padding(.top, 14 * scale)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// One figure as wide as it has room for, and never cut.
struct RunBigFigure: View {
    let words: String
    let size: CGFloat
    let id: String

    var body: some View {
        IronroadStyle.numberText(words, size: size)
            .font(IronroadStyle.gameFont(size: size))
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            // Its line is taller than the room its digits have, and must not shrink them.
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(id)
    }
}

/// "of 15 min", small beside its clock. In two lines, which leaves the clock its room.
struct RunOfTime: View {
    let words: String
    let size: CGFloat

    var body: some View {
        Text(verbatim: words).font(IronroadStyle.gameFont(size: size)).foregroundStyle(IronroadStyle.muted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: size * 2.3, alignment: .leading)
            .accessibilityIdentifier("train.run.of-time")
    }
}

/// What a run goes by, large over its other figures: the clock where a time was set, or else the distance.
struct RunLead: View {
    let page: RunNumbers

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 10) {
            if page.isTimed {
                figure(page.clock, size: 92, id: "train.run.clock")
                if let whole = page.ofTime { RunOfTime(words: whole, size: 22) }
            } else {
                // Whole metres and a ride's kilometres have more figures than a run's: 84 on the boards `Row` and `Ride`, 92 on `Run`.
                figure(page.distance ?? "", size: page.unit == .per500Metres || page.unit == .kilometresPerHour ? 84 : 92, id: "train.run.distance")
                Text(page.distanceHead).font(IronroadStyle.gameFont(size: 24)).foregroundStyle(IronroadStyle.muted).fixedSize()
            }
        }
        // The room under a line's letters, which the boards do not leave.
        .offset(y: 10)
    }

    /// 9:59 fits at full size and 10:00 is drawn smaller. It hangs from the same place in a line as high as before, as on the board
    /// `RunTimed`, so nothing beside it moves.
    private func figure(_ words: String, size: CGFloat, id: String) -> some View {
        ZStack(alignment: .topLeading) {
            Text(verbatim: "0").font(IronroadStyle.gameFont(size: size)).fixedSize().hidden()
            RunBigFigure(words: words, size: size, id: id).foregroundStyle(IronroadStyle.figure)
        }
        // The house face stands three quarters of the way down its line.
        .alignmentGuide(.lastTextBaseline) { _ in size * 0.75 }
    }
}

/// How long the heart has been in each of the five zones.
struct RunZoneBars: View {
    let zones: [RunNumbers.Zone]
    let height: CGFloat, gap: CGFloat, label: CGFloat, time: CGFloat

    static let colours = [0x6F8FAE, 0x5FAE7A, 0xE8C33D, 0xE8853D, 0xD8432E].map { Color(hex: $0) }

    var body: some View {
        HStack(alignment: .bottom, spacing: gap) {
            ForEach(zones, id: \.number) { zone in
                let colour = zone.isEmpty ? TrainPalette.line : Self.colours[(zone.number - 1) % 5]
                VStack(spacing: 0) {
                    LinearGradient(colors: [colour.opacity(0.4), colour.opacity(0.12)], startPoint: .top, endPoint: .bottom)
                        .overlay(alignment: .top) { colour.frame(height: 3) }
                        .frame(height: max(4, height * zone.share))
                    HStack(alignment: .lastTextBaseline, spacing: 6) {
                        Text(String(zone.number)).font(IronroadStyle.gameFont(size: label))
                        Text(zone.time).font(IronroadStyle.gameFont(size: time)).opacity(0.8)
                    }
                    .foregroundStyle(zone.isNow ? Self.colours[(zone.number - 1) % 5] : IronroadStyle.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(height: label + 6)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: height + label + 6, alignment: .bottom)
        .containerIdentifier("train.run.zones")
    }
}

/// Time, Pace and Average. Only what is known is there, and the distance is first where the clock leads.
struct RunFigures: View {
    let page: RunNumbers
    var size: CGFloat = 36, caption: CGFloat = 17

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if page.isTimed, let far = page.distance {
                figure(far, page.distanceHead, "train.run.distance")
            } else {
                figure(page.clock, page.paused == nil ? RunCopy.time : RunCopy.pausedHead, "train.run.clock")
            }
            if let now = page.pace { figure(now, page.paceHead, "train.run.pace", colour: page.isFast ? TrainPalette.good : IronroadStyle.cream) }
            if let gap = page.gap {
                figure(gap.words, gap.name, "train.run.gap", colour: gap.isInFront ? IronroadStyle.progress : IronroadStyle.lagging)
            } else if page.isReconnecting {
                figure(RunCopy.noPace, MachineCopy.reconnecting, "train.run.reconnecting")
            } else if let own = page.average { figure(own, RunCopy.average, "train.run.average") }
        }
    }

    private func figure(_ words: String, _ caption: String, _ id: String, colour: Color = IronroadStyle.cream) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            RunBigFigure(words: words, size: size, id: id).foregroundStyle(colour).frame(height: size * 8 / 9)
            Text(caption).font(IronroadStyle.gameFont(size: self.caption)).foregroundStyle(IronroadStyle.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// How far you are from each medal, gold first.
private struct RunMedalGaps: View {
    struct Gap: Identifiable {
        let medal: Medal
        let metres: Double
        var id: Medal { medal }
    }

    let gaps: [Gap]

    static func read(_ instant: RaceInstant) -> [Gap] {
        instant.medals.compactMap { ghost in ghost.medal.map { Gap(medal: $0, metres: instant.gap(to: ghost)) } }
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(gaps) { gap in
                HStack(spacing: 8) {
                    MedalMark(medal: gap.medal, isCoin: true, size: 85.0 / 3)
                    IronroadStyle.numberText(RaceWords.gap(gap.metres), size: 28).font(IronroadStyle.gameFont(size: 28))
                        .foregroundStyle(gap.metres.rounded() < 0 ? IronroadStyle.lagging : IronroadStyle.progress).lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("train.run.medal-gap.\(gap.medal.rawValue)")
            }
        }
        .frame(height: 29)
    }
}

/// The kilometres so far, the longest bar the fastest. The newest ones, where there is no room for all.
struct RunSplitBars: View {
    let splits: [RunNumbers.Split]
    let row: CGFloat

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                ForEach(splits.suffix(max(0, Int(proxy.size.height / row))), id: \.kilometre) { split in
                    let colour = split.isFast ? TrainPalette.good : TrainPalette.rest
                    HStack(spacing: 14) {
                        Text(String(split.kilometre)).font(IronroadStyle.gameFont(size: 26)).foregroundStyle(IronroadStyle.muted)
                            .fixedSize().frame(minWidth: 22, alignment: .leading)
                        GeometryReader { bar in
                            RoundedRectangle(cornerRadius: 3).fill(TrainPalette.card)
                            RoundedRectangle(cornerRadius: 3).fill(colour).frame(width: bar.size.width * split.length)
                        }
                        .frame(height: 14)
                        Text(split.time).font(IronroadStyle.gameFont(size: 30)).foregroundStyle(colour)
                            .lineLimit(1).minimumScaleFactor(0.7).frame(width: 76, alignment: .trailing)
                    }
                    .frame(height: row)
                    .overlay(alignment: .top) { TrainPalette.line.frame(height: 1) }
                    .containerIdentifier("train.run.split.\(split.kilometre)")
                }
            }
        }
    }
}

/// The two at the foot. The gold one is what the player most likely wants.
struct RunButtons: View {
    let isPaused: Bool
    let height: CGFloat, text: CGFloat, gap: CGFloat
    /// One over the other, beside an iPad's map.
    var isColumn = false
    let actions: RunActions

    var body: some View {
        Group {
            if isColumn { VStack(spacing: gap) { both } } else { HStack(spacing: gap) { both } }
        }
        // Pause stands where RESUME comes up, and a second tap would start it again.
        .modifier(TapsOnceStill())
        .id(isPaused)
    }

    @ViewBuilder
    private var both: some View {
        if isPaused {
            Button(RunCopy.resume, action: actions.resume).buttonStyle(TrainStartButtonStyle(height: height, text: text))
                .accessibilityIdentifier("train.run.resume")
            Button(RunCopy.finish, action: actions.finish).buttonStyle(TrainQuietButtonStyle(height: height, text: text))
                .accessibilityIdentifier("train.run.finish")
        } else {
            Button(RunCopy.pause, action: actions.pause).buttonStyle(TrainQuietButtonStyle(height: height, text: text))
                .accessibilityIdentifier("train.run.pause")
            Button(RunCopy.finishGold, action: actions.finish).buttonStyle(TrainStartButtonStyle(height: height, text: text))
                .accessibilityIdentifier("train.run.finish")
        }
    }
}
