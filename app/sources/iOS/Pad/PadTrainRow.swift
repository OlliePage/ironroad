import IronroadCore
import SwiftUI

/// Anything that a machine measures, on a wide iPad: the river or the road over
/// the figures, or the figures alone, going and held (boards `PadRow`, `PadRun`
/// and `PadRide`, each with its `Pause` and `Plain`). A narrower window has the
/// iPhone's column.
struct PadTrainRow: View {
    /// The whole of it, under the bars as well.
    let window: CGSize
    let read: (Date) -> RunReading
    /// Who can be changed to while it is held.
    let offers: [GhostOffer]
    let ghost: (GhostOffer) -> Ghost?
    @Binding var showsRoad: Bool
    let actions: RunActions
    let race: RaceActions

    /// Any narrower, and the ghost's buttons have no room between the figures and the zones.
    static let narrowest: CGFloat = 1_100
    private static let edge: CGFloat = 76

    /// Nil where there is no map.
    @Environment(RunDesk.self) private var desk: RunDesk?

    @Environment(\.watchBeside) private var beside

    /// The third way to see it, which is a page of its own (`PadTrainMap`).
    private var showsMap: Bool { desk?.view == .map }
    /// The square stands over the road, which is too low for it in a low window.
    private var hasSquare: Bool { desk != nil && showsRoad && window.height >= 720 && read(.now).rowOpponent == nil }
    /// Of the whole map, which the square shows a part of. Both have the one picture.
    private var map: CGSize { CGSize(width: window.width - PadTrainMap.beside, height: window.height - PadTrainMap.beneath) }

    var body: some View {
        RunTimeline(read: read) { reading in
            let page = RunNumbers(reading), times = roadTimes(reading)
            ZStack(alignment: .top) {
                if let desk, showsMap {
                    PadTrainMap(reading: reading, desk: desk, taken: hasSquare ? 298 : 84, offers: offers, ghost: ghost, actions: actions, race: race)
                } else {
                    figures(reading, page)
                        .environment(\.listedRoadMedals, Set(times.map(\.id)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // In one place, whichever of them it shows.
            .overlay(alignment: .topTrailing) {
                VStack(spacing: 10) {
                    if times.isEmpty, hasSquare, let desk { InkedMapCorner(run: reading.body, desk: desk, map: map) }
                    TrainRunViewSwitch(showsRoad: $showsRoad, ground: reading.body.ground, isFaint: true)
                    if !times.isEmpty { medalTimes(times, activity: reading.body.activity) }
                }
                .padding(.top, hasSquare ? 12 : 16)
                .padding(.trailing, hasSquare || showsMap ? 22 : Self.edge)
            }
            .modifier(FollowsMap(run: reading.body, desk: hasSquare || showsMap ? desk : nil, size: map))
        }
        .background(IronroadStyle.background.ignoresSafeArea())
        .containerIdentifier(showsRoad ? "train.run.race" : "train.run.numbers")
    }

    private func figures(_ reading: RunReading, _ page: RunNumbers) -> some View {
        VStack(spacing: 0) {
            if showsRoad { river(reading, page) } else { numbers(reading, page) }
            Spacer(minLength: 0)
        }
        // Never taller than its room, or the buttons would move when it is held (`TrainRunRace`).
        .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea(edges: showsRoad ? .top : [])
        .safeAreaInset(edge: .bottom, spacing: 8) {
            RunButtons(isPaused: reading.body.clock.isPaused, height: 66, text: 28, gap: 16, actions: actions)
                .padding(.horizontal, Self.edge)
                .padding(.bottom, 14)
        }
    }

    // MARK: - On the river

    /// Only replace the small map. The switch still opens the full map, which
    /// keeps its road preview and can return to the same live encounter.
    private func roadTimes(_ reading: RunReading) -> [RoadMedalTime] {
        guard hasSquare, !showsMap, window.height >= 754, !reading.body.clock.isPaused,
              let race = reading.body.race else { return [] }
        return RoadMedalTime.rows(race, at: reading.body.clock.raceSeconds(at: reading.now))
    }

    private func medalTimes(_ times: [RoadMedalTime], activity: ActivityType) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: activity == .cycling ? "Your best rides" : activity == .walking ? "Your best walks" : "Your best runs")
                .font(IronroadStyle.gameFont(size: 21))
            ForEach(times) { time in
                HStack(spacing: 6) {
                    MedalMark(medal: time.id, isCoin: true, size: 26)
                    IronroadStyle.numberText(RaceWords.time(time.seconds), size: 22)
                        .font(IronroadStyle.gameFont(size: 22))
                    Spacer(minLength: 0)
                    if time.isMain {
                        Text("Your ghost").font(IronroadStyle.gameFont(size: 18))
                            .foregroundStyle(JourneyScene.ghostName)
                    } else {
                        IronroadStyle.numberText(RoadRook.gap(time.gap), size: 18)
                            .font(IronroadStyle.gameFont(size: 18))
                            .foregroundStyle(time.gap.rounded() < 0 ? IronroadStyle.lagging : IronroadStyle.progress)
                    }
                }
            }
        }
        .foregroundStyle(IronroadStyle.cream)
        .lineLimit(1).minimumScaleFactor(0.7)
        .padding(12)
        .frame(width: InkedMapCorner.side)
        .background(IronroadStyle.background.opacity(0.87), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(hex: 0x9A7D48)))
    }

    /// The machine or outdoor activity, the target and the active clock from this reading.
    private func roadTitle(_ reading: RunReading, _ page: RunNumbers) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: reading.body.kind.name)
                    .font(IronroadStyle.gameFont(size: 24)).foregroundStyle(IronroadStyle.cream)
                if let planned = page.planned {
                    IronroadStyle.numberText(planned, size: 23)
                        .font(IronroadStyle.gameFont(size: 23)).foregroundStyle(IronroadStyle.figure)
                }
            }
            Spacer(minLength: 0)
            IronroadStyle.numberText(page.clock, size: 35)
                .font(IronroadStyle.gameFont(size: 35)).foregroundStyle(IronroadStyle.cream)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .padding(.horizontal, 16)
        .frame(width: 308, height: 76)
        .background(IronroadStyle.background.opacity(0.87), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(hex: 0x9A7D48)))
        .padding(.leading, 25).padding(.top, 49)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func river(_ reading: RunReading, _ page: RunNumbers) -> some View {
        if let race = reading.body.race {
            // What is under it takes 404, with the room for the home bar.
            RiverRaceView(race: race, reading: reading, wide: true,
                          corner: hasSquare ? CGSize(width: InkedMapCorner.side + 22, height: 312) : .zero)
                .frame(height: min(430, max(180, window.height - 404)))
                .overlay(alignment: .topLeading) {
                    if window.width >= Self.narrowest, window.height >= 754,
                       race.kit.figure != .boat, !reading.body.clock.isPaused,
                       race.instant(atRaceSeconds: reading.body.clock.raceSeconds(at: reading.now)).rival != nil {
                        roadTitle(reading, page)
                    }
                }
        }
        IronroadStyle.phoneBronze.frame(height: 5)
        VStack(spacing: 0) {
            let liveZones = reading.rowOpponent != nil && !page.zones.isEmpty && beside?.isGone != true
            RunXPLine(page: page, size: liveZones ? 40 : 36, next: 26).padding(.top, liveZones ? 11 : 15)
            strip(reading).padding(.top, 10)
            // On foot it is larger (`PadRun`, `MedalPad`), up to the 10 km that would run into the heart.
            let isLarge = JourneyKit.kit(for: reading.body.activity).figure.isOnFoot && !page.isTimed && (page.distance ?? "").count <= 4
            HStack(alignment: .top, spacing: liveZones ? 30 : 44) {
                VStack(spacing: isLarge ? 16 : 14) {
                    HStack(alignment: .bottom, spacing: 12) {
                        distance(page, size: isLarge ? 116 : 100, unit: 26)
                        Spacer(minLength: 0)
                        if liveZones, let current = page.zones.first(where: \.isNow) {
                            VStack(spacing: 3) {
                                heart(page, picture: 46, size: 62)
                                Text("Zone \(current.number)").font(IronroadStyle.gameFont(size: 24))
                                    .foregroundStyle(RiverZoneBars.colour(current))
                                    .accessibilityIdentifier("train.run.zone.current")
                            }
                        } else {
                            heart(page, picture: 50, size: 66).padding(.bottom, 4)
                        }
                    }
                    .frame(height: isLarge ? 92 : 84, alignment: .bottom)
                    RaceFigures(page: page, size: 50, caption: 20)
                }
                .frame(width: 390)
                if liveZones {
                    RiverZoneBars(zones: page.zones, label: 20, time: 25)
                        .frame(width: (window.width - 2 * Self.edge - 450) * 0.58)
                }
                Group {
                    if reading.body.clock.isPaused { controls(reading) } else { chart(reading) }
                }
                .frame(maxWidth: .infinity)
                if !liveZones, !page.zones.isEmpty { PadZoneBars(zones: page.zones).frame(width: 156) }
            }
            .frame(height: 168, alignment: .top)
            .padding(.top, 18)
        }
        .padding(.horizontal, Self.edge)
    }

    @ViewBuilder
    private func chart(_ reading: RunReading) -> some View {
        let run = reading.body
        if let points = run.raceChart(at: reading.now) {
            TrainGapChart(points: points,
                          caption: RaceWords.caption(ghost: run.race?.race.ghost, average: TrainRunRace.average(reading),
                                                     unit: JourneyKit.kit(for: run.activity).pace),
                          reaches: run.reached(at: reading.now) ?? 1, medals: run.medalLines(at: reading.now),
                          isPace: run.chartIsPace, text: 20)
        }
    }

    // MARK: - In numbers

    @ViewBuilder
    private func numbers(_ reading: RunReading, _ page: RunNumbers) -> some View {
        VStack(spacing: 0) {
            RunXPLine(page: page, size: 36, next: 26).padding(.top, 84)
            strip(reading).padding(.top, 10)
            ZStack(alignment: .topLeading) {
                if !page.zones.isEmpty { RunZoneBars(zones: page.zones, height: 220, gap: 8, label: 22, time: 20) }
                HStack(spacing: 24) {
                    distance(page, size: 236, unit: 44)
                    Spacer(minLength: 0)
                    heart(page, picture: 96, size: 150)
                        .padding(.trailing, 90)
                }
                .darkEdge(3)
                .frame(height: 220)
            }
            .frame(height: 250, alignment: .top)
            .padding(.top, 10)
            RunFigures(page: page, size: 66, caption: 26).padding(.top, 14)
            if reading.body.clock.isPaused {
                controls(reading).frame(width: 620).padding(.top, 22)
            } else {
                RunSplitBars(splits: page.splits, row: 33).padding(.top, 14)
            }
        }
        .padding(.horizontal, Self.edge)
    }

    // MARK: - In both

    @ViewBuilder
    private func strip(_ reading: RunReading) -> some View {
        if let strip = reading.body.strip(at: reading.now) { TrainRunStrip(strip: strip, isLarge: true) }
    }

    /// The clock in its place where a time was set, as on iPhone (`RunLead`).
    private func distance(_ page: RunNumbers, size: CGFloat, unit: CGFloat) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: unit / 3) {
            if page.isTimed {
                RunBigFigure(words: page.clock, size: size, id: "train.run.clock").foregroundStyle(IronroadStyle.figure)
                if let whole = page.ofTime { RunOfTime(words: whole, size: unit) }
            } else {
                RunBigFigure(words: page.distance ?? "", size: size, id: "train.run.distance").foregroundStyle(IronroadStyle.figure)
                Text(page.distanceHead).font(IronroadStyle.gameFont(size: unit)).foregroundStyle(size > 200 ? IronroadStyle.cream : IronroadStyle.muted).fixedSize()
            }
        }
        .frame(height: size * 0.8)
    }

    @ViewBuilder
    private func heart(_ page: RunNumbers, picture: CGFloat, size: CGFloat) -> some View {
        if let beats = page.beats {
            HStack(spacing: picture / 6) {
                // As large as it is drawn, without the shrinking that makes the skills' icons all one size.
                SkillIcon(skill: .conditioning).scaleEffect(1 / Skill.conditioning.iconScale).frame(width: picture, height: picture)
                RunBigFigure(words: beats, size: size, id: "train.run.beats").foregroundStyle(IronroadStyle.cream).frame(height: size * 0.8)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
    }

    private func controls(_ reading: RunReading) -> some View {
        let run = reading.body, kit = JourneyKit.kit(for: run.activity)
        return TrainGhostControls(ghost: run.race?.race.ghost, kit: kit, offers: offers, isLarge: true, step: race.step,
                                  choose: { ghost($0).map(race.choose) }, stayAhead: { race.choose(.justAhead(kit: kit)) })
    }
}

/// How long the heart has been in each zone, solid, with the one it is in now in full colour.
struct PadZoneBars: View {
    let zones: [RunNumbers.Zone]
    var tall: CGFloat = 112, gap: CGFloat = 8
    /// The bars alone, beside the map.
    var isBare = false

    var body: some View {
        HStack(alignment: .bottom, spacing: gap) {
            ForEach(zones, id: \.number) { zone in
                let colour = RunZoneBars.colours[(zone.number - 1) % 5]
                VStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 2).fill(zone.isEmpty ? TrainPalette.line : colour.opacity(zone.isNow ? 1 : 0.45))
                        .frame(height: max(4, tall * zone.share))
                    if !isBare {
                        Text(String(zone.number)).font(IronroadStyle.gameFont(size: 20))
                        // Ten minutes are set smaller, and the bar over them stands level with the rest.
                        Text(zone.time).font(IronroadStyle.gameFont(size: 17)).lineLimit(1).minimumScaleFactor(0.6).frame(height: 17, alignment: .bottom)
                    }
                }
                .foregroundStyle(zone.isNow ? colour : IronroadStyle.muted)
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: isBare ? tall : tall + 52, alignment: .bottom)
        .containerIdentifier("train.run.zones")
    }
}
