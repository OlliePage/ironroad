import IronroadCore
import SwiftUI

/// What the race's page can do besides what every run can.
@MainActor
struct RaceActions {
    var step: (_ isFaster: Bool) -> Void = { _ in }
    var choose: (Ghost) -> Void = { _ in }
    /// Which medals run along from now on.
    var medals: ([MedalGhost]) -> Void = { _ in }
}

/// A race on its road or in numbers, whichever the player looked at last.
struct TrainRunRacePages: View {
    let read: (Date) -> RunReading
    let isPad: Bool
    /// Who can be changed to while it is held.
    let runs: RunsToRace?
    @Binding var showsRoad: Bool
    let actions: RunActions
    let race: RaceActions

    var body: some View {
        // Taken up again after the app was closed, the runs do not know what this one was set to.
        page.onAppear {
            let body = read(.now).body
            if let runs { (runs.target, runs.isIndoor) = (body.target, body.isIndoor) }
        }
    }

    /// Switched for this run, and for the next one too.
    private func turn(_ medal: Medal) {
        guard let runs, let now = read(.now).body.race else { return }
        runs.set(medals: Set(now.medals.map(\.medal)).symmetricDifference([medal]))
        race.medals(runs.medalGhosts)
    }

    @ViewBuilder
    private var page: some View {
        if isPad, read(.now).body.metres != nil {
            // The width decides, and never the device.
            GeometryReader { proxy in
                if proxy.size.width >= PadTrainRow.narrowest {
                    let edges = proxy.safeAreaInsets
                    PadTrainRow(window: CGSize(width: proxy.size.width + edges.leading + edges.trailing, height: proxy.size.height + edges.top + edges.bottom),
                                read: read, offers: runs?.offers ?? [], ghost: { runs?.ghost(for: $0) }, showsRoad: $showsRoad, actions: actions, race: race)
                } else {
                    column(isPad: proxy.size.width >= 700)
                }
            }
        } else if isPad, !showsRoad || read(.now).body.clock.isPaused {
            // An iPad's own pages, which have a road of their own while it is held.
            PadTrainRun(isPaused: read(.now).body.clock.isPaused, read: read, actions: actions, showsRoad: $showsRoad)
        } else {
            column(isPad: isPad)
        }
    }

    @ViewBuilder
    private func column(isPad: Bool) -> some View {
        if showsRoad {
            TrainRunRace(read: read, isPad: isPad, offers: runs?.offers ?? [], ghost: { runs?.ghost(for: $0) }, medals: runs?.medals,
                         turn: { turn($0) }, showsRoad: $showsRoad, actions: actions, race: race)
        } else if read(.now).body.clock.isPaused {
            TrainRunPaused(read: read, isPad: isPad, actions: actions)
                .overlay(alignment: .topTrailing) { TrainRunViewSwitch(showsRoad: $showsRoad, ground: read(.now).body.ground).padding(.top, isPad ? 24 : 8).padding(.trailing, isPad ? 28 : 14) }
        } else {
            TrainRunNumbers(read: read, isPad: isPad, actions: actions, showsRoad: $showsRoad)
        }
    }
}

/// A run on its road, going or held: boards `Run` and `RunPause`. It is one
/// page for both, so that the road you were on is the road that grows dark.
struct TrainRunRace: View {
    let read: (Date) -> RunReading
    let isPad: Bool
    /// Who can be changed to while it is held.
    let offers: [GhostOffer]
    /// Whoever a choice stands for, with their own track.
    let ghost: (GhostOffer) -> Ghost?
    /// The medals that can run along, and what switches one on or off.
    var medals: MedalOffer?
    var turn: (Medal) -> Void = { _ in }
    @Binding var showsRoad: Bool
    let actions: RunActions
    let race: RaceActions
    /// Nil where there is no map.
    @Environment(RunDesk.self) private var desk: RunDesk?

    private var showsMap: Bool { desk?.view == .map }
    /// The map begins under the clock, and the road behind it.
    private static let overMap: CGFloat = 78
    private var hasMedals: Bool { medals?.holders.isEmpty == false }

    /// Held with its medals there is more to say than there is room for, so the map goes up behind the clock, where the road is.
    private func isRaised(_ reading: RunReading) -> Bool { showsMap && hasMedals && reading.body.clock.isPaused }

    var body: some View {
        RunTimeline(read: read) { reading in
            let page = RunNumbers(reading)
            VStack(spacing: 0) {
                if let desk, showsMap {
                    TrainRunMap(run: reading.body, desk: desk)
                        .frame(height: isPad ? 460 : 318)
                        .padding(.top, isRaised(reading) ? 2 : Self.overMap)
                        .overlay(alignment: .topTrailing) {
                            TrainRunViewSwitch(showsRoad: $showsRoad, ground: reading.body.ground).padding(.top, 62).padding(.trailing, isPad ? 28 : 14)
                        }
                } else if let race = reading.body.race, !isPad, !showsMap, !reading.body.clock.isPaused,
                          !reading.body.chartIsPace, page.distance != nil,
                          [ActivityType.running, .walking, .cycling].contains(race.activity) {
                    // Give spare height to the road first. The figures and controls keep their minimum space.
                    TrainRunRoad(race: race, clock: reading.body.clock, turns: reading.body.turns)
                        .frame(minHeight: 282, maxHeight: 414)
                        .layoutPriority(1)
                        .overlay(alignment: .topTrailing) {
                            TrainRunViewSwitch(showsRoad: $showsRoad, ground: reading.body.ground).padding(.top, 62).padding(.trailing, 14)
                        }
                } else if let race = reading.body.race {
                    TrainRunRoad(race: race, clock: reading.body.clock, turns: reading.body.turns)
                        .frame(height: isPad ? 460 : 318)
                        .overlay(alignment: .topTrailing) {
                            TrainRunViewSwitch(showsRoad: $showsRoad, ground: reading.body.ground).padding(.top, 62).padding(.trailing, isPad ? 28 : 14)
                        }
                }
                IronroadStyle.phoneBronze.frame(height: 4)
                VStack(spacing: 0) {
                    if page.xp != nil { RunXPLine(page: page).padding(.top, 14) }
                    if page.distance == nil {
                        unmeasured(page)
                    } else if showsMap, !isRaised(reading), reading.body.clock.isPaused {
                        // Held under the map there is less room than there is to say. The buttons are wider than
                        // the words over them, and a scroll view cuts off whatever is wider than itself.
                        ScrollView { VStack(spacing: 0) { measured(reading, page) }.padding(.horizontal, 8) }
                            .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize).padding(.horizontal, -8)
                    } else {
                        measured(reading, page)
                    }
                }
                .padding(.horizontal, isPad ? 28 : 22)
                Spacer(minLength: 0)
            }
            // Never taller than its room. It is measured before it goes under the status bar, and
            // held it is taller than that, which pushed RESUME below where Pause had been.
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
            .animation(.easeOut(duration: 0.3), value: isRaised(reading))
            .ignoresSafeArea(edges: .top)
            .safeAreaInset(edge: .bottom, spacing: showsMap && reading.body.clock.isPaused ? 6 : 8) {
                RunButtons(isPaused: reading.body.clock.isPaused, height: 60, text: 24, gap: 12, actions: actions)
                    .padding(.horizontal, isPad ? 28 : 16)
                    .padding(.bottom, isPad ? 24 : 18)
            }
        }
        .background(IronroadStyle.background.ignoresSafeArea())
        .containerIdentifier("train.run.race")
    }

    @ViewBuilder
    private func measured(_ reading: RunReading, _ page: RunNumbers) -> some View {
        let body = reading.body, isLow = showsMap && !isRaised(reading)
        // The ghost already shows the live gap. Keep the pace graph for a solo effort.
        let ghostOnPhone = !isPad && !showsMap && !body.clock.isPaused && !body.chartIsPace
        if let strip = body.strip(at: reading.now) { TrainRunStrip(strip: strip).padding(.top, 8) }
        if ghostOnPhone { Spacer(minLength: 0) }
        HStack(alignment: .bottom, spacing: 8) {
            RunLead(page: page)
            Spacer(minLength: 0)
            TrainRunPaused.heart(page)
        }
        .frame(height: 78)
        .padding(.top, isLow ? 14 : 18)
        if ghostOnPhone { Spacer(minLength: 0) }
        RaceFigures(page: page).padding(.top, isLow ? 16 : 18)
        if body.clock.isPaused {
            TrainGhostControls(ghost: body.race?.race.ghost, kit: .kit(for: body.activity), offers: offers, step: race.step,
                               choose: { ghost($0).map(race.choose) }, stayAhead: { race.choose(.justAhead(kit: .kit(for: body.activity))) })
                .padding(.horizontal, isPad ? 0 : -6)
                .padding(.top, hasMedals ? 14 : isLow && !isPad ? 8 : 46)
            if let medals, hasMedals, let race = body.race {
                MedalSwitches(offer: medals, on: Set(race.medals.map(\.medal)), withYou: MedalGhosts.withYou(medals.holders, ghost: race.race.ghost),
                              hasDates: false, turn: turn)
                    .padding(.horizontal, isPad ? 0 : -6)
                    .padding(.top, 8)
            }
        } else {
            let skills = showsMap ? [] : page.skills
            if !skills.isEmpty { RunSkillRows(rows: skills, scale: isPad ? 1.6 : 1).padding(.top, isPad ? 24 : 8) }
            if !ghostOnPhone, let points = body.raceChart(at: reading.now) { chart(points, reading, isLow: !skills.isEmpty && !isPad) }
        }
    }

    /// Under the skills on an iPhone it is low and has no words: the gap itself stands on the road.
    @ViewBuilder
    private func chart(_ points: [GapPoint], _ reading: RunReading, isLow: Bool) -> some View {
        let body = reading.body
        TrainGapChart(points: points, caption: showsMap || isLow ? nil : RaceWords.caption(ghost: body.race?.race.ghost, average: Self.average(reading), unit: JourneyKit.kit(for: body.activity).pace),
                      reaches: body.reached(at: reading.now) ?? 1, medals: body.medalLines(at: reading.now),
                      isPace: body.chartIsPace, isLow: isLow)
            .frame(maxHeight: showsMap ? 104 : nil)
            .padding(.top, isLow ? 6 : showsMap ? 14 : 26)
    }

    /// The clock is all there is to tell, so it is nearly as wide as the page: boards `RowClock` and `PadRowClock`.
    @ViewBuilder
    private func unmeasured(_ page: RunNumbers) -> some View {
        let clock = RunBigFigure(words: page.clock, size: isPad ? 200 : 180, id: "train.run.clock")
            .foregroundStyle(IronroadStyle.figure).darkEdge(2).frame(height: isPad ? 168 : 151)
        if isPad {
            HStack(alignment: .top, spacing: 24) {
                clock
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 6) {
                    unmeasuredName(page, size: 32)
                    planned(page, size: 32)
                }
                TrainRunPaused.heart(page)
            }
            .padding(.top, 48)
            if let line = page.line { TrainRunStrip(strip: .line(line)).padding(.top, 24) }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 8) {
                    unmeasuredName(page, size: 30)
                    Spacer(minLength: 0)
                    TrainRunPaused.heart(page)
                }
                .frame(height: 78, alignment: .top)
                clock.padding(.top, 46)
                planned(page, size: 30).padding(.top, 14)
                if let line = page.line { TrainRunStrip(strip: .line(line)).padding(.top, 14) }
            }
            .padding(.top, 16)
        }
    }

    @ViewBuilder
    private func unmeasuredName(_ page: RunNumbers, size: CGFloat) -> some View {
        if page.isLooking {
            Text(page.lookingWords).font(IronroadStyle.gameFont(size: 44)).foregroundStyle(IronroadStyle.figure)
                .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("train.run.looking")
        } else {
            IronroadStyle.wordsText(page.title, size: size).font(IronroadStyle.gameFont(size: size)).foregroundStyle(IronroadStyle.cream)
                .accessibilityIdentifier("train.run.title")
        }
    }

    @ViewBuilder
    private func planned(_ page: RunNumbers, size: CGFloat) -> some View {
        if let words = page.planned ?? page.ofTime {
            IronroadStyle.numberText(words, size: size).font(IronroadStyle.gameFont(size: size)).foregroundStyle(IronroadStyle.muted)
                .accessibilityIdentifier(page.isTimed ? "train.run.of-time" : "train.run.planned")
        }
    }

    /// Seconds a kilometre, from START, without the pauses.
    static func average(_ reading: RunReading) -> Double? {
        reading.body.metres.flatMap { $0 >= 50 ? reading.body.clock.activeSeconds(at: reading.now) / $0 * 1_000 : nil }
    }
}

/// The time, or the distance under a clock that leads, your pace and the last
/// kilometre: green when it was as quick as the ghost's own average, whoever is in front.
/// On a machine that says them, the strokes a minute or the turns of the pedals have the place of the kilometre.
struct RaceFigures: View {
    let page: RunNumbers
    var size: CGFloat = 36, caption: CGFloat = 17

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if page.isTimed, let far = page.distance {
                figure(far, page.distanceHead, IronroadStyle.cream, "train.run.distance")
            } else {
                figure(page.clock, page.paused == nil ? RunCopy.time : RunCopy.pausedHead, IronroadStyle.cream, "train.run.clock")
            }
            if let pace = page.pace { figure(pace, page.paceHead, colour(page.isFast), "train.run.pace") }
            if let cadence = page.cadence {
                // The gap in the name's badge is the one from before the link went.
                figure(cadence, page.isReconnecting ? MachineCopy.reconnecting : page.cadenceHead, IronroadStyle.cream, "train.run.strokes")
            } else if let last = page.splits.last {
                figure(last.time, RaceWords.kilometre(last.kilometre), colour(last.isFast), "train.run.last-split")
            } else if let average = page.average {
                figure(average, RunCopy.average, IronroadStyle.cream, "train.run.average")
            }
        }
    }

    private func colour(_ isFast: Bool) -> Color { isFast ? IronroadStyle.progress : IronroadStyle.lagging }

    private func figure(_ words: String, _ caption: String, _ colour: Color, _ id: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            RunBigFigure(words: words, size: size, id: id).foregroundStyle(colour).frame(height: size * 8 / 9)
            Text(caption).font(IronroadStyle.gameFont(size: self.caption)).foregroundStyle(IronroadStyle.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
