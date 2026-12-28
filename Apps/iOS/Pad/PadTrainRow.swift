import IronroadCore
import SwiftUI

/// Anything that a machine measures, on a wide iPad: the river or the road over
/// the figures, or the figures alone, going and held (boards `PadRow`, `PadRun`
/// and `PadRide`, each with its `Pause` and `Plain`). A narrower window has the
/// iPhone's column.
struct PadTrainRow: View {
    /// Of the whole window.
    let height: CGFloat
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

    var body: some View {
        RunTimeline(read: read) { reading in
            let page = RunNumbers(reading)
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
            // In one place, whichever of the two it shows.
            .overlay(alignment: .topTrailing) {
                TrainRunViewSwitch(showsRoad: $showsRoad, ground: reading.body.ground, isFaint: true).padding(.top, 16).padding(.trailing, Self.edge)
            }
        }
        .background(IronroadStyle.background.ignoresSafeArea())
        .containerIdentifier(showsRoad ? "train.run.race" : "train.run.numbers")
    }

    // MARK: - On the river

    @ViewBuilder
    private func river(_ reading: RunReading, _ page: RunNumbers) -> some View {
        if let race = reading.body.race {
            // What is under it takes 404, with the room for the home bar.
            TrainRunRoad(race: race, clock: reading.body.clock, turns: reading.body.turns, isWide: true).frame(height: min(430, max(180, height - 404)))
        }
        IronroadStyle.phoneBronze.frame(height: 5)
        VStack(spacing: 0) {
            RunXPLine(page: page, size: 36, next: 26).padding(.top, 15)
            strip(reading).padding(.top, 10)
            HStack(alignment: .top, spacing: 44) {
                VStack(spacing: 14) {
                    HStack(alignment: .bottom, spacing: 12) {
                        distance(page, size: 100, unit: 26)
                        Spacer(minLength: 0)
                        heart(page, picture: 50, size: 66).padding(.bottom, 4)
                    }
                    .frame(height: 84, alignment: .bottom)
                    RaceFigures(page: page, size: 50, caption: 20)
                }
                .frame(width: 390)
                Group {
                    if reading.body.clock.isPaused { controls(reading) } else { chart(reading) }
                }
                .frame(maxWidth: .infinity)
                if !page.zones.isEmpty { PadZoneBars(zones: page.zones).frame(width: 156) }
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
                          isPace: run.chartIsPace)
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
        if let strip = reading.body.strip(at: reading.now) { TrainRunStrip(strip: strip) }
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
private struct PadZoneBars: View {
    let zones: [RunNumbers.Zone]

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            ForEach(zones, id: \.number) { zone in
                let colour = RunZoneBars.colours[(zone.number - 1) % 5]
                VStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 2).fill(zone.isEmpty ? TrainPalette.line : colour.opacity(zone.isNow ? 1 : 0.45))
                        .frame(height: max(4, 112 * zone.share))
                    Text(String(zone.number)).font(IronroadStyle.gameFont(size: 20))
                    Text(zone.time).font(IronroadStyle.gameFont(size: 17)).lineLimit(1).minimumScaleFactor(0.6)
                }
                .foregroundStyle(zone.isNow ? colour : IronroadStyle.muted)
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 164, alignment: .bottom)
        .containerIdentifier("train.run.zones")
    }
}
