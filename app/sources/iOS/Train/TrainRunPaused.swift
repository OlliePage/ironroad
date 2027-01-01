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
                RunHeldRoad(metres: reading.body.metres ?? 0, kit: .kit(for: reading.body.activity), words: page.paused ?? "", size: 34, edge: 22)
                    .frame(height: 318)
                VStack(spacing: 0) {
                    if page.xp != nil { RunXPLine(page: page).padding(.top, 14) }
                    if page.distance != nil {
                        HStack(alignment: .bottom, spacing: 8) {
                            RunLead(page: page)
                            Spacer(minLength: 0)
                            Self.heart(page, isHeld: true)
                        }
                        .frame(height: 78)
                        .padding(.top, 18)
                        RunFigures(page: page).padding(.top, 20)
                        RunSplitBars(splits: page.splits, row: 44).padding(.top, 14)
                    } else {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 4) {
                                RunBigFigure(words: page.clock, size: 92, id: "train.run.clock").foregroundStyle(IronroadStyle.figure).frame(height: 78)
                                Text(page.ofTime ?? RunCopy.time).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.muted)
                            }
                            Spacer(minLength: 0)
                            Self.heart(page, isHeld: true)
                        }
                        .padding(.top, 34)
                        if let line = page.line { TrainRunStrip(strip: .line(line)).padding(.top, 24) }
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

    /// The beats over five small bars: larger beside a race (board `Run`) than on this page (board `RunHeld`).
    static func heart(_ page: RunNumbers, isHeld: Bool = false) -> some View {
        HeartOrGone { beats(page, isHeld: isHeld) }
    }

    static func pulse(_ now: String, isHeld: Bool = false) -> some View {
        let across: CGFloat = isHeld ? 38 : 46, size: CGFloat = isHeld ? 52 : 62
        return HStack(spacing: 8) {
            // The board's heart fills its frame, and an icon is drawn a little smaller than its own.
            SkillIcon(skill: .conditioning).scaleEffect(1 / Skill.conditioning.iconScale).frame(width: across, height: across)
            RunBigFigure(words: now, size: size, id: "train.run.beats").foregroundStyle(IronroadStyle.cream)
                .frame(minWidth: size * 1.3125, alignment: .leading)
        }
        .frame(height: isHeld ? 42 : 50)
    }

    @ViewBuilder
    private static func beats(_ page: RunNumbers, isHeld: Bool) -> some View {
        if let now = page.beats {
            // Over the first of the zones, as on the boards, and with room for three figures whatever it says:
            // the heart does not step aside from 99 to 100.
            VStack(alignment: .leading, spacing: 6) {
                pulse(now, isHeld: isHeld)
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
            // The row is 78 high with the bars at its foot, and the larger beats rise above it.
            .frame(height: page.zones.isEmpty ? nil : 78, alignment: .bottom)
        }
    }
}

/// The road as it looks while a run is held, with how long that has been.
struct RunHeldRoad: View {
    let metres: Double
    var kit = JourneyKit.running
    let words: String
    let size: CGFloat, edge: CGFloat

    var body: some View {
        RunRoad(metres: metres, kit: kit, isHeld: true)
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
