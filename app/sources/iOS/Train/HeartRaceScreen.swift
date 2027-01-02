import IronroadCore
import SwiftUI

/// A workout run on heart rate, going or held (`HeartRace`): the road or the river, your heart and its zones, and under them your
/// average. In a race the gap in seconds stands on the road, and how far in front you are and its average beside yours. It has no
/// distance anywhere.
struct HeartRaceScreen: View {
    let read: (Date) -> RunReading
    let actions: RunActions

    var body: some View {
        RunTimeline(read: read) { reading in
            if let race = reading.heartRace {
                let page = RunNumbers(reading), isPaused = reading.body.clock.isPaused
                VStack(spacing: 0) {
                    TrainRunRoad(race: race.state, clock: reading.body.clock, turns: nil)
                        .frame(minHeight: 260, maxHeight: 352)
                    IronroadStyle.phoneBronze.frame(height: 4)
                    VStack(spacing: 0) {
                        if let line = page.line { TrainRunStrip(strip: .line(line)).padding(.top, 8) }
                        lead(page, race).frame(height: 78).padding(.top, 8)
                        zones(page, reading).frame(minHeight: 72, maxHeight: 154).padding(.top, 8)
                        figures(race, reading).padding(.top, 20)
                    }
                    .padding(.horizontal, 22)
                    Spacer(minLength: 14)
                }
                .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea(edges: .top)
                .safeAreaInset(edge: .bottom, spacing: 8) {
                    RunButtons(isPaused: isPaused, height: 60, text: 24, gap: 12, actions: actions).padding(.horizontal, 16).padding(.bottom, 18)
                }
            }
        }
        .background(IronroadStyle.background.ignoresSafeArea())
        .containerIdentifier("train.run.heart-race")
    }

    /// The clock leads, for there is nothing else to count.
    private func lead(_ page: RunNumbers, _ race: HeartRace) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                RunBigFigure(words: page.clock, size: 84, id: "train.run.clock").foregroundStyle(IronroadStyle.figure).frame(height: 62)
                if let words = page.ofTime {
                    IronroadStyle.numberText(words, size: 20).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.muted)
                }
            }
            Spacer(minLength: 0)
            if let beats = page.beats {
                VStack(spacing: 0) {
                    TrainRunPaused.pulse(beats)
                    if let now = page.zones.first(where: \.isNow) {
                        Text("Zone \(now.number)").font(IronroadStyle.gameFont(size: 22)).foregroundStyle(RiverZoneBars.colour(now))
                            .accessibilityIdentifier("train.run.zone.current")
                    }
                }
            } else {
                IronroadStyle.wordsText(race.isHeard ? HeartWords.noHeart : HeartWords.listening, size: 22)
                    .foregroundStyle(IronroadStyle.lagging).multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 150)
                    .accessibilityIdentifier("train.run.heart-race.silent")
            }
        }
    }

    /// While no heart is heard they stay as they were, with none of them lit.
    private func zones(_ page: RunNumbers, _ reading: RunReading) -> some View {
        RiverZoneBars(zones: page.zones.isEmpty ? RunNumbers.zones(reading.body.zones.seconds, now: 0) : page.zones, label: 17, time: 22)
    }

    private func figures(_ race: HeartRace, _ reading: RunReading) -> some View {
        let needs = race.winsAt(reading.body.clock.raceSeconds(at: reading.now)), gap = race.gapSeconds, its = race.itsAverage
        // Green is a win as it stands, and amber is behind. Between them it is a tie, which is the ghost's.
        let colour = gap >= needs ? IronroadStyle.progress : gap <= -1 ? IronroadStyle.lagging : IronroadStyle.cream
        return HStack(alignment: .top, spacing: 0) {
            if its != nil { figure(race.isHeard ? HeartWords.gap(gap) : " ", HeartWords.win(at: needs), colour, "train.run.heart-race.gap") }
            figure(race.yourAverage.map(whole) ?? " ", HeartWords.yourAverage, IronroadStyle.cream, "train.run.heart-race.yours")
            if let its { figure(whole(its), HeartWords.itsAverage, IronroadStyle.cream, "train.run.heart-race.its") }
        }
    }

    private func whole(_ beats: Double) -> String { String(Int(beats.rounded())) }

    private func figure(_ words: String, _ caption: String, _ colour: Color, _ id: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            RunBigFigure(words: words, size: 36, id: id).foregroundStyle(colour).frame(height: 32)
            IronroadStyle.numberText(caption, size: 17).font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
