import IronroadCore
import SwiftUI

/// A run on iPad while it goes and while it is held. A wide window has pages of
/// its own (board `PadRunPlain`); a tall or a narrow one has the iPhone's column.
struct PadTrainRun: View {
    let isPaused: Bool
    let read: (Date) -> RunReading
    let actions: RunActions
    /// The switch to the road. Nil where there is none to show.
    var showsRoad: Binding<Bool>?

    static let widest: CGFloat = 900

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width >= Self.widest {
                if isPaused {
                    PadRunPaused(road: (proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom) / 2, read: read, actions: actions)
                } else {
                    PadRunNumbers(read: read, actions: actions).overlay(alignment: .topTrailing) {
                        if let showsRoad {
                            TrainRunViewSwitch(showsRoad: showsRoad, ground: read(.now).body.ground, isFaint: true).padding(.top, 16).padding(.trailing, 76)
                        }
                    }
                }
            } else if isPaused {
                TrainRunPaused(read: read, isPad: true, actions: actions)
            } else {
                TrainRunNumbers(read: read, isPad: true, actions: actions, showsRoad: showsRoad)
            }
        }
    }
}

/// The clock large across the window, over the five zones with the heart beside
/// it while there is a reading. An iPad measures no distance, so nothing says one.
private struct PadRunNumbers: View {
    let read: (Date) -> RunReading
    let actions: RunActions

    var body: some View {
        RunTimeline(read: read) { reading in
            let page = RunNumbers(reading)
            VStack(spacing: 0) {
                IronroadStyle.wordsText(page.title, size: 40).font(IronroadStyle.gameFont(size: 40)).foregroundStyle(IronroadStyle.figure)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("train.run.title")
                Spacer(minLength: 0)
                if let now = page.beats {
                    ZStack(alignment: .bottom) {
                        if !page.zones.isEmpty { RunZoneBars(zones: page.zones, height: 400, gap: 8, label: 32, time: 28) }
                        HStack(alignment: .bottom, spacing: 24) {
                            clock(page, size: 250, height: 200)
                            Spacer(minLength: 0)
                            HStack(spacing: 18) {
                                PadRunHeart()
                                RunBigFigure(words: now, size: 150, id: "train.run.beats").foregroundStyle(IronroadStyle.cream)
                            }
                            .darkEdge(3)
                            .frame(height: 120)
                            .padding(.bottom, 44)
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 90)
                    }
                } else {
                    clock(page, size: 440, height: 340)
                }
                if let line = page.line { TrainRunStrip(strip: .line(line)).padding(.top, 24) }
                Spacer(minLength: 0)
                RunButtons(isPaused: false, height: 66, text: 28, gap: 16, actions: actions)
            }
            .padding(.horizontal, 76)
            .padding(.top, 20)
            .padding(.bottom, 14)
        }
        .background(IronroadStyle.background.ignoresSafeArea())
        .containerIdentifier("train.run.numbers")
    }

    private func clock(_ page: RunNumbers, size: CGFloat, height: CGFloat) -> some View {
        VStack(spacing: size / 20) {
            RunBigFigure(words: page.clock, size: size, id: "train.run.clock").foregroundStyle(IronroadStyle.figure)
                .darkEdge(4)
                .frame(height: height)
            Text(page.ofTime ?? RunCopy.time).font(IronroadStyle.gameFont(size: size > 300 ? 44 : 32)).foregroundStyle(IronroadStyle.muted)
        }
    }
}

/// As large as it is drawn beside the figure, without the shrinking that makes the skills' icons all one size.
private struct PadRunHeart: View {
    var body: some View { SkillIcon(skill: .conditioning).scaleEffect(1 / Skill.conditioning.iconScale).frame(width: 96, height: 96) }
}

/// Held: the road in the dark over the clock as it stopped.
private struct PadRunPaused: View {
    /// Half the window.
    let road: CGFloat
    let read: (Date) -> RunReading
    let actions: RunActions

    var body: some View {
        RunTimeline(read: read) { reading in
            let page = RunNumbers(reading)
            VStack(spacing: 0) {
                RunHeldRoad(metres: reading.body.metres ?? 0, kit: .kit(for: reading.body.activity), words: page.paused ?? "", size: 52, edge: 76)
                    // The line has its room from the road, and the buttons stay where they are.
                    .frame(height: page.line == nil ? road : road - 56)
                HStack(alignment: .bottom, spacing: 24) {
                    VStack(alignment: .leading, spacing: 18) {
                        RunBigFigure(words: page.clock, size: 200, id: "train.run.clock").foregroundStyle(IronroadStyle.figure).frame(height: 156)
                        Text(page.ofTime ?? RunCopy.time).font(IronroadStyle.gameFont(size: 32)).foregroundStyle(IronroadStyle.muted)
                    }
                    Spacer(minLength: 0)
                    if let now = page.beats {
                        HStack(spacing: 18) {
                            PadRunHeart()
                            RunBigFigure(words: now, size: 150, id: "train.run.beats").foregroundStyle(IronroadStyle.cream)
                        }
                        .frame(height: 120)
                    }
                }
                .padding(.horizontal, 76)
                .padding(.top, 42)
                if let line = page.line { TrainRunStrip(strip: .line(line)).padding(.horizontal, 76).padding(.top, 24) }
                Spacer(minLength: 24)
                RunButtons(isPaused: true, height: 66, text: 28, gap: 16, actions: actions)
                    .padding(.horizontal, 76)
                    .padding(.bottom, 14)
            }
            .ignoresSafeArea(edges: .top)
        }
        .background(IronroadStyle.background.ignoresSafeArea())
        .containerIdentifier("train.run.paused")
    }
}

/// The finish on a wide iPad: the road with what the run was beneath it, and at
/// the right what it is worth with the buttons (board `PadRunDone`).
struct PadRunFinishColumns<Picture: View, Facts: View, Paid: View>: View {
    let size: CGSize
    @ViewBuilder let picture: Picture
    @ViewBuilder let facts: Facts
    @ViewBuilder let paid: Paid

    /// The board's right column, with the bar between the two.
    private static var right: CGFloat { 494 }
    /// Under the picture.
    private static var under: CGFloat { 280 }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                picture.frame(height: max(200, size.height - Self.under)).clipped()
                TrainPalette.line.frame(height: 2)
                facts
                    .padding(.horizontal, 44)
                    .padding(.top, 24)
                Spacer(minLength: 0)
            }
            .frame(width: size.width - Self.right)
            IronroadStyle.phoneBronze.frame(width: 4)
            paid.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
