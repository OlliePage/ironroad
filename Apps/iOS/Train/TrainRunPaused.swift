import IronroadCore
import SwiftUI

/// A run that is held: the road in the dark with the runner standing, board
/// `RunPause` without its ghost. The kilometres are where the ghost's buttons will be.
struct TrainRunPaused: View {
    let read: (Date) -> RunReading
    let isPad: Bool
    let actions: RunActions

    var body: some View {
        RunTimeline(read: read) { reading in
            let page = RunNumbers(reading)
            VStack(spacing: 0) {
                RunHeldRoad(metres: reading.body.metres ?? 0, words: page.paused ?? "", size: 34, edge: 22)
                    .frame(height: 318)
                VStack(spacing: 0) {
                    if page.xp != nil { RunXPLine(page: page).padding(.top, 14) }
                    if page.distance != nil {
                        HStack(alignment: .bottom, spacing: 8) {
                            HStack(alignment: .lastTextBaseline, spacing: 10) {
                                RunBigFigure(words: page.distance ?? "", size: 92, id: "train.run.distance").foregroundStyle(IronroadStyle.figure)
                                Text(RunCopy.kilometresHead).font(IronroadStyle.gameFont(size: 24)).foregroundStyle(IronroadStyle.muted).fixedSize()
                            }
                            Spacer(minLength: 0)
                            Self.heart(page)
                        }
                        .frame(height: 78)
                        .padding(.top, 18)
                        RunFigures(page: page).padding(.top, 20)
                        RunSplitBars(splits: page.splits, row: 44).padding(.top, 14)
                    } else {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 4) {
                                RunBigFigure(words: page.clock, size: 92, id: "train.run.clock").foregroundStyle(IronroadStyle.figure).frame(height: 78)
                                Text(RunCopy.time).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.muted)
                            }
                            Spacer(minLength: 0)
                            Self.heart(page)
                        }
                        .padding(.top, 34)
                        Spacer(minLength: 0)
                    }
                }
                .padding(.horizontal, isPad ? 28 : 22)
            }
            .ignoresSafeArea(edges: .top)
        }
        .safeAreaInset(edge: .bottom, spacing: 8) {
            RunButtons(isPaused: true, height: 60, text: 24, gap: 12, actions: actions)
                .padding(.horizontal, isPad ? 28 : 16)
                .padding(.bottom, isPad ? 24 : 18)
        }
        .background(IronroadStyle.background.ignoresSafeArea())
        .containerIdentifier("train.run.paused")
    }

    /// The beats over five small bars.
    @ViewBuilder
    static func heart(_ page: RunNumbers) -> some View {
        if let now = page.beats {
            VStack(alignment: .trailing, spacing: 6) {
                HStack(spacing: 8) {
                    SkillIcon(skill: .conditioning).frame(width: 38, height: 38)
                    RunBigFigure(words: now, size: 52, id: "train.run.beats").foregroundStyle(IronroadStyle.cream)
                }
                .frame(height: 42)
                if !page.zones.isEmpty {
                    HStack(alignment: .bottom, spacing: 4) {
                        ForEach(page.zones, id: \.number) { zone in
                            let colour = zone.isEmpty ? TrainPalette.line : RunZoneBars.colours[(zone.number - 1) % 5]
                            RoundedRectangle(cornerRadius: 2).fill(colour.opacity(zone.isNow || zone.isEmpty ? 1 : 0.45))
                                .frame(width: 25, height: max(4, 30 * zone.share))
                        }
                    }
                    .frame(height: 30, alignment: .bottom)
                }
            }
        }
    }
}

/// The road as it looks while a run is held, with how long that has been.
struct RunHeldRoad: View {
    let metres: Double
    let words: String
    let size: CGFloat, edge: CGFloat

    var body: some View {
        RunRoad(metres: metres, isHeld: true)
            .overlay(alignment: .top) {
                LinearGradient(colors: [Color(hex: 0x141109).opacity(0.8), Color(hex: 0x141109).opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 110)
            }
            .overlay(alignment: .topLeading) {
                Text(words).font(IronroadStyle.gameFont(size: size)).foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 3, y: 3)
                    .padding(.leading, edge)
                    .padding(.top, 66)
                    .accessibilityIdentifier("train.run.paused-for")
            }
            .overlay(alignment: .bottom) { IronroadStyle.phoneBronze.frame(height: 4) }
    }
}
