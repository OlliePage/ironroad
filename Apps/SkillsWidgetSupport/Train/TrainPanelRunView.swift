import IronroadCore
import SwiftUI

/// A run on the Lock Screen: board `RunLock`. It has no buttons, and nothing
/// on it moves by itself but a clock.
struct TrainPanelRunView: View {
    static let margin: CGFloat = 18

    let run: TrainPanelState.Run
    let isStale: Bool

    var body: some View {
        let shown = run.shown(isStale: isStale)
        VStack(spacing: 0) {
            TrainPanelRunFigures(run: shown)
            if let strip = shown.strip { TrainPanelRunStrip(strip: strip).padding(.top, 15).padding(.bottom, 3) }
            TrainPanelRunFoot(strip: shown.strip, asksToOpen: run.asksToOpen(isStale: isStale))
        }
        .padding(.horizontal, Self.margin)
        .padding(.vertical, 14)
        .frame(height: shown.strip == nil ? nil : 160)
    }
}

/// How far, and up to three more beside it.
struct TrainPanelRunFigures: View {
    let run: TrainPanelState.Run
    var large: CGFloat = 42
    var small: CGFloat = 23

    var body: some View {
        // Hours of running, or hundreds of metres between you, need a smaller row, and all of it goes together.
        ViewThatFits(in: .horizontal) {
            row(1)
            row(0.88)
            row(0.76)
            row(0.76, breaksName: true)
            row(0.64)
            row(0.64, breaksName: true)
        }
    }

    /// The ghost's name is the longest word here, and a smaller row has the height for two lines of it.
    private func row(_ scale: CGFloat, breaksName: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 0) {
            TrainPanelRunDistance(run: run, size: large * scale)
            if run.figures.isEmpty { Spacer(minLength: 0) }
            ForEach(run.figures, id: \.self) { figure in
                Spacer(minLength: scale < 0.7 ? 8 : 10)
                TrainPanelRunFigure(figure: figure, run: run, size: small * scale, breaksName: breaksName)
            }
        }
    }
}

/// The largest figure. Where nothing measures the run it is the clock.
struct TrainPanelRunDistance: View {
    let run: TrainPanelState.Run
    let size: CGFloat

    var body: some View {
        Group {
            if let distance = run.distance {
                (Text(distance) + unit).lineLimit(1).fixedSize()
            } else {
                TrainPanelRunClock(run: run)
            }
        }
        .font(.system(size: size, weight: .bold).monospacedDigit())
        .foregroundStyle(TrainPanelPalette.gold)
        .frame(height: size)
    }

    private var unit: Text {
        Text(" " + RunPanelCopy.unit(run)).font(.system(size: size * 18 / 42, weight: .bold)).foregroundStyle(TrainPanelPalette.quiet)
    }
}

/// The time that is counted, which stands while the run is paused.
struct TrainPanelRunClock: View {
    let run: TrainPanelState.Run

    var body: some View {
        if run.pausedAt == nil {
            TrainPanelUpClock(from: run.countsFrom, asOf: run.writtenAt)
        } else {
            Text(WorkoutLogCopy.clock(run.writtenAt.timeIntervalSince(run.countsFrom))).lineLimit(1).fixedSize()
        }
    }
}

/// It counts up while the app is asleep. A clock that runs takes all the width
/// it is offered, so it stands in the room of the longest it may come to say.
struct TrainPanelUpClock: View {
    let from: Date
    let asOf: Date

    var body: some View {
        // Ten minutes and more before it comes to need another figure.
        let hours = (asOf.timeIntervalSince(from) + 600) / 3_600
        Text(hours < 1 ? "00:00" : hours < 10 ? "0:00:00" : "00:00:00").lineLimit(1).fixedSize().hidden()
            .overlay(alignment: .leading) {
                Text(timerInterval: from...max(from, asOf).addingTimeInterval(86_400), countsDown: false)
                    .lineLimit(1).minimumScaleFactor(0.6).multilineTextAlignment(.leading)
            }
    }
}

/// One figure above its word.
struct TrainPanelRunFigure: View {
    let figure: TrainPanelState.Run.Figure
    let run: TrainPanelState.Run
    let size: CGFloat
    var breaksName = false

    var body: some View {
        let words = breaksName ? Self.onTwoLines(word) : word, lines = words.contains("\n") ? 2 : 1
        VStack(alignment: .leading, spacing: 0) {
            value
                .font(.system(size: size, weight: .bold).monospacedDigit())
                .foregroundStyle(colour)
                .lineLimit(1).fixedSize()
                .frame(height: size * 28 / 23)
            Text(words).font(.system(size: 13).leading(.tight)).foregroundStyle(TrainPanelPalette.quiet)
                .lineLimit(lines).fixedSize().frame(height: lines == 1 ? 17 : 30)
        }
    }

    /// Broken where the longer half is shortest: "Your best" over "half marathon".
    static func onTwoLines(_ words: String) -> String {
        let parts = words.split(separator: " ")
        let halves = parts.indices.dropFirst().map { (parts[..<$0].joined(separator: " "), parts[$0...].joined(separator: " ")) }
        guard let best = halves.min(by: { max($0.0.count, $0.1.count) < max($1.0.count, $1.1.count) }) else { return words }
        return best.0 + "\n" + best.1
    }

    @ViewBuilder
    private var value: some View {
        switch figure {
        case .heart(let words), .pace(let words): Text(words)
        case .gap(let ghost): Text(ghost.gap)
        case .time: TrainPanelRunClock(run: run)
        case .paused(let since): TrainPanelUpClock(from: since, asOf: run.writtenAt)
        }
    }

    private var word: String {
        switch figure {
        case .heart: RunPanelCopy.heart
        case .pace: run.isRow ? RunPanelCopy.rowPace : run.isRide ? RunPanelCopy.speed : RunPanelCopy.pace
        case .gap(let ghost): ghost.name
        case .time: RunPanelCopy.time
        case .paused: RunPanelCopy.paused
        }
    }

    private var colour: Color {
        if case .gap(let ghost) = figure { ghost.isInFront ? IronroadStyle.progress : IronroadStyle.lagging } else { TrainPanelPalette.words }
    }
}

/// The strip of the run's own page, `TrainRunStrip`, as the Lock Screen's board has it.
struct TrainPanelRunStrip: View {
    let strip: TrainPanelState.Run.Strip

    var body: some View {
        // The flag stands past the end of the line.
        GeometryReader { proxy in line(width: proxy.size.width - 16) }.frame(height: 32)
    }

    private func line(width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Capsule().fill(TrainPanelPalette.button).frame(width: width, height: 6).offset(y: 13)
            Capsule().fill(TrainPanelPalette.gold).frame(width: max(6, width * strip.progress), height: 6).offset(y: 13)
            if let ghost = strip.ghost {
                RoundedRectangle(cornerRadius: 2).fill(Color(hex: 0x9FB4C9)).frame(width: 4, height: 20).offset(x: width * ghost - 2, y: 6)
            }
            ForEach(strip.marks, id: \.self) { mark in
                SkillIcon(skill: mark.skill).frame(width: 24, height: 24).frame(width: 32, height: 32)
                    .background { Circle().fill(IronroadStyle.background) }
                    .overlay { Circle().strokeBorder(mark.isReached ? IronroadStyle.progress : Color(hex: 0x6D5A38), lineWidth: 2) }
                    .offset(x: width * mark.at - 16)
            }
            if strip.hasFlag { RunFlag().frame(width: 18, height: 20).offset(x: width - 4) }
            Rectangle().fill(TrainPanelPalette.gold).frame(width: 12, height: 12).padding(3).background(Color(hex: 0x17130D))
                .offset(x: width * strip.progress - 9, y: 7)
        }
    }
}

/// The end that was chosen, on a run's strip.
struct RunFlag: View {
    var body: some View {
        Canvas { context, _ in
            context.fill(Path(CGRect(x: 1.5, y: 1, width: 3, height: 18)), with: .color(IronroadStyle.cream))
            context.fill(Path { path in
                path.addLines([CGPoint(x: 4, y: 2), CGPoint(x: 16, y: 2), CGPoint(x: 12, y: 7), CGPoint(x: 16, y: 12), CGPoint(x: 4, y: 12)])
            }, with: .color(IronroadStyle.lagging))
        }
    }
}

/// The XP and the next level, or that the app has gone.
struct TrainPanelRunFoot: View {
    let strip: TrainPanelState.Run.Strip?
    let asksToOpen: Bool

    var body: some View {
        if strip != nil || asksToOpen {
            HStack(spacing: 8) {
                if let strip { Text(strip.xp).foregroundStyle(TrainPanelPalette.quiet).fixedSize() }
                Spacer(minLength: 0)
                if asksToOpen {
                    Text(RunPanelCopy.openToCarryOn).foregroundStyle(TrainPanelPalette.words)
                } else if let next = strip?.next {
                    Text(next).foregroundStyle(IronroadStyle.progress)
                }
            }
            .font(.system(size: 15))
            .lineLimit(1).minimumScaleFactor(0.7)
            .frame(height: 18)
        }
    }
}

/// Small enough for the Dynamic Island: how far, or how long.
struct TrainPanelRunBrief: View {
    let run: TrainPanelState.Run
    let size: CGFloat
    let hasUnit: Bool

    var body: some View {
        Group {
            if let distance = run.distance {
                Text(hasUnit ? "\(distance) \(RunPanelCopy.unit(run))" : distance).lineLimit(1).minimumScaleFactor(0.7)
            } else {
                TrainPanelRunClock(run: run)
            }
        }
        .font(.system(size: size, weight: .semibold).monospacedDigit())
        .foregroundStyle(TrainPanelPalette.gold)
    }
}
