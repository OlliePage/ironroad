import IronroadCore
import SwiftUI

/// The figures over the five heart zones, for a hard stretch when no picture is wanted.
struct WatchRunNumbers: View {
    let run: WatchRun
    let scale: WatchBoardScale

    var body: some View {
        TimelineView(.periodic(from: run.live.body?.clock.startedAt ?? .now, by: 1)) { moment in
            if let reading = run.reading(at: run.time(moment.date)) {
                WatchRunFigures(numbers: RunNumbers(reading), strip: reading.strip, hasZones: run.live.knowsZones, isPauseUp: run.showsPause, scale: scale)
            }
        }
    }
}

/// That page, from figures of any device's making.
struct WatchRunFigures: View {
    let numbers: RunNumbers
    let strip: RunStrip?
    /// The player's own figures for the heart are known.
    let hasZones: Bool
    /// It stands over the lowest of them.
    var isPauseUp = false
    let scale: WatchBoardScale

    private static let zones: [UInt32] = [0x6F8FAE, 0x5FAE7A, 0xE8C33D, 0xE8853D, 0xD8432E]

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            bars(numbers.zones)
            if let ofTime = numbers.ofTime {
                WatchRunClock(clock: numbers.clock, ofTime: ofTime, scale: scale)
                    .outlined(scale(2))
                    .placed(scale, 16, 30, 178, 64, alignment: .leading)
            } else if let distance = numbers.distance {
                WatchRunDistance(distance: distance, head: numbers.distanceHead, size: numbers.sizes.page, unit: 18, unitColour: WatchTrainColour.cream, scale: scale)
                    .outlined(scale(2))
                    .placed(scale, 16, 30, 178, 64, alignment: .leading)
            }
            if let beats = numbers.beats {
                HStack(spacing: scale(6)) {
                    WatchRunHeart(size: scale(36))
                    Text(beats).font(IronroadStyle.gameFont(size: scale(50))).foregroundStyle(WatchTrainColour.cream).outlined(scale(2))
                }
                .placed(scale, 16, 98, 178, 44, alignment: .leading)
                .accessibilityIdentifier("watch.run.heart")
            }
            if !isPauseUp {
                HStack(alignment: .top, spacing: 0) {
                    if !numbers.isTimed {
                        figure(numbers.clock, RunCopy.time, WatchTrainColour.cream)
                    } else if let distance = numbers.distance {
                        figure(distance, numbers.distanceHead, WatchTrainColour.cream)
                    }
                    if let pace = numbers.pace { figure(pace, numbers.paceMark, numbers.paceColour) }
                    if let gap = numbers.gap { figure(gap.words, RunCopy.ghost, gap.isInFront ? WatchTrainColour.done : WatchTrainColour.amber) }
                }
                .placed(scale, 16, 174, 180, 36, alignment: .topLeading)
                WatchRunStrip(strip: strip, scale: scale)
            }
        }
    }

    private func figure(_ value: String, _ caption: String, _ colour: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            IronroadStyle.numberText(value, size: scale(21)).font(IronroadStyle.gameFont(size: scale(21))).foregroundStyle(colour)
            Text(caption).font(IronroadStyle.gameFont(size: scale(13))).foregroundStyle(WatchTrainColour.quiet)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Nothing without a fresh heart rate, or without the figures the iPhone sends.
    @ViewBuilder
    private func bars(_ zones: [RunNumbers.Zone]) -> some View {
        if !zones.isEmpty, hasZones {
            HStack(alignment: .bottom, spacing: scale(3)) {
                ForEach(zones, id: \.number) { zone in
                    let colour = Color(hex: Self.zones[zone.number - 1])
                    VStack(spacing: scale(3)) {
                        Rectangle()
                            .fill(zone.isEmpty ? AnyShapeStyle(Color(hex: 0x2F281C))
                                : AnyShapeStyle(LinearGradient(colors: [colour, colour.opacity(0.45)], startPoint: .top, endPoint: .bottom)))
                            .overlay(alignment: .top) { if !zone.isEmpty { colour.brightness(0.15).frame(height: scale(2)) } }
                            .opacity(zone.isNow || zone.isEmpty ? 1 : 0.4)
                            .frame(height: max(scale(4), scale(126) * zone.share))
                        Text(zone.time).font(IronroadStyle.gameFont(size: scale(14)))
                            .foregroundStyle(zone.isNow ? colour : WatchTrainColour.quiet)
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .frame(height: scale(14))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .placed(scale, 13, 28, 182, 143, alignment: .bottom)
            .accessibilityIdentifier("watch.run.zones")
        }
    }
}
