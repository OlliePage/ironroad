import AppIntents
import IronroadCore
import SwiftUI

/// The browns of TRAIN, as the Lock Screen's boards have them.
enum TrainPanelPalette {
    static let panel = Color(hex: 0x17130D).opacity(0.95)
    static let words = Color.white
    static let quiet = Color(hex: 0xBDB29A)
    static let button = Color(hex: 0x3A3226)
    static let clock = Color(hex: 0xFFB347)
    static let gold = Color(hex: 0xFFE93F)
    static let onGold = Color(hex: 0x241F16)
}

/// The panel on the Lock Screen. It takes a state and the system's word that it
/// has gone stale, and nothing else, so a test can draw all that a player sees.
struct TrainPanelView: View {
    let state: TrainPanelState
    let isStale: Bool

    var body: some View {
        switch state.body {
        case .lift(let lift): TrainPanelLiftView(lift: lift, clock: TrainPanelState.clock(lift.rest, isStale: isStale))
        case .run(let run): TrainPanelRunView(run: run, isStale: isStale)
        }
    }
}

struct TrainPanelLiftView: View {
    let lift: TrainPanelState.Lift
    let clock: TrainPanelState.Clock

    private var hasClock: Bool { clock != .none }
    private var record: TrainPanelState.Record? { lift.answer?.record }

    var body: some View {
        // The system cuts off what is over 160 points, and a name on two lines needs the closer one.
        ViewThatFits(in: .vertical) {
            panel(isClose: false).padding(.vertical, 13)
            panel(isClose: true)
        }
        .padding(.horizontal, Self.margin)
        .frame(height: height)
    }

    static let margin: CGFloat = 16
    var height: CGFloat { hasClock || record != nil ? 160 : 148 }

    private func spacing(_ isClose: Bool) -> CGFloat {
        if record != nil { return isClose ? 6 : 10 }
        return !hasClock ? 14 : isClose ? 8 : 10
    }

    func panel(isClose: Bool) -> some View {
        VStack(spacing: spacing(isClose)) {
            HStack(spacing: 12) {
                TrainPanelPicture(asset: lift.picture, side: 64)
                TrainPanelWords(lift: lift, isClose: isClose)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if hasClock { TrainPanelRest(clock: clock) }
            }
            .frame(minHeight: 64)
            // The clock still says how long is left.
            if let record { TrainPanelRecord(record: record) } else if hasClock { TrainPanelBar(clock: clock) }
            TrainPanelButtons(lift: lift, clock: clock)
        }
    }
}

/// The gold line of the app's own pop-up, with the lift's name for its rosette.
struct TrainPanelRecord: View {
    let record: TrainPanelState.Record

    var body: some View {
        HStack(spacing: 6) {
            // A long name gives way: what was beaten is read first.
            Text(record.name).foregroundStyle(TrainPanelPalette.words).truncationMode(.tail)
            Text(record.text).foregroundStyle(TrainPanelPalette.gold).fontWeight(.semibold).layoutPriority(1)
        }
        .font(.system(size: 13))
        .lineLimit(1).minimumScaleFactor(0.8)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .frame(height: 20)
        .background { Capsule().fill(TrainPanelPalette.gold.opacity(0.1)) }
        .overlay { Capsule().strokeBorder(TrainPanelPalette.gold, lineWidth: 1) }
    }
}

/// What comes next and what the last set paid.
struct TrainPanelWords: View {
    let lift: TrainPanelState.Lift
    let isClose: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let next = lift.next {
                Text(next.name)
                    .font(.system(size: 15).leading(.tight)).foregroundStyle(TrainPanelPalette.quiet)
                    .lineLimit(2).minimumScaleFactor(0.75)
                    .fixedSize(horizontal: false, vertical: true)
                (Text(next.setLabel).foregroundStyle(TrainPanelPalette.quiet)
                    + Text(lift.answer.map { "  " + WorkoutLogCopy.earned($0.xp) } ?? "").foregroundStyle(TrainPanelPalette.gold))
                    .font(.system(size: 15)).lineLimit(1).minimumScaleFactor(0.7)
                    .line(isClose ? 15 : 17)
                if let aim = WorkoutLogCopy.aim(load: next.load, repetitions: next.repetitions) {
                    Text(aim)
                        .font(.system(size: isClose ? 24 : 25, weight: .bold)).foregroundStyle(TrainPanelPalette.words)
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .line(isClose ? 24 : 27)
                }
            } else {
                Text(WorkoutLogCopy.allSetsDone)
                    .font(.system(size: 25, weight: .bold)).foregroundStyle(TrainPanelPalette.words)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .line(30)
                if let answer = lift.answer {
                    Text(WorkoutLogCopy.earned(answer.xp))
                        .font(.system(size: 15)).foregroundStyle(TrainPanelPalette.gold)
                        .line(17)
                }
            }
        }
    }
}

private extension View {
    /// A line as high as the drawing has it, which is less than the font's own.
    /// Held to that height the words would shrink instead of standing a little over it.
    func line(_ height: CGFloat) -> some View { fixedSize(horizontal: false, vertical: true).frame(height: height) }
}

/// An exercise's picture, or the plain icon. A picture is drawn on a grid of 64
/// and the icon on one of 50, and at every size used each of their dots covers a
/// whole number of the screen's.
struct TrainPanelPicture: View {
    /// On a screen of three to the point: a dot is three, two and one of its own.
    static let whole: CGFloat = 64, inIsland: CGFloat = 128 / 3, compact: CGFloat = 64 / 3

    let asset: String?
    let side: CGFloat
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        // The icon may stand a little outside its room, as `WholePixelImage` lets it.
        let drawn = asset == nil ? (side * displayScale / 50).rounded() * 50 / displayScale : side
        Image(asset ?? "NavTrain")
            .resizable().interpolation(.none)
            .frame(width: drawn, height: drawn)
            .frame(width: side, height: side)
    }
}

/// The time left. It runs by itself while the app is asleep.
struct TrainPanelClock: View {
    let clock: TrainPanelState.Clock
    let size: CGFloat
    let weight: Font.Weight

    var body: some View {
        Group {
            switch clock {
            case .none: EmptyView()
            case .counting(let range): Text(timerInterval: range, countsDown: true, showsHours: false)
            case .over: Text(WorkoutLogCopy.clock(0))
            }
        }
        .font(.system(size: isLong ? size * 0.78 : size, weight: weight).monospacedDigit())
        .foregroundStyle(TrainPanelPalette.clock)
        .lineLimit(1)
        .multilineTextAlignment(.trailing)
        // A clock that runs takes all the width it is offered.
        .frame(width: size * 2.35, alignment: .trailing)
    }

    /// "10:00" is a figure wider than "9:59", and has the same room.
    private var isLong: Bool {
        switch clock {
        case .none, .over: false
        case .counting(let range): range.upperBound.timeIntervalSince(range.lowerBound) >= 600
        }
    }
}

struct TrainPanelRest: View {
    let clock: TrainPanelState.Clock
    var size: CGFloat = 42

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(WorkoutLogCopy.restHead)
                .font(.system(size: 13)).foregroundStyle(TrainPanelPalette.quiet)
                .frame(height: 13)
            TrainPanelClock(clock: clock, size: size, weight: .bold).frame(height: size + 2)
        }
    }
}

/// The system's own bar: one with a style of the app's does not move by itself.
struct TrainPanelBar: View {
    let clock: TrainPanelState.Clock

    var body: some View {
        Group {
            switch clock {
            case .counting(let range):
                ProgressView(timerInterval: range, countsDown: true, label: { EmptyView() }, currentValueLabel: { EmptyView() })
            case .none, .over: ProgressView(value: 0)
            }
        }
        .progressViewStyle(.linear)
        .tint(TrainPanelPalette.clock)
        .frame(height: 6)
    }
}

struct TrainPanelButtons: View {
    static let height: CGFloat = 44

    let lift: TrainPanelState.Lift
    let clock: TrainPanelState.Clock

    var body: some View {
        HStack(spacing: 8) {
            if clock != .none {
                Button(intent: AddRestIntent(seconds: 15)) { TrainPanelButtonFace(words: WorkoutLogCopy.fifteenMore, width: 70) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("train.panel.rest")
            }
            if let next = lift.next, next.action == .log, let repetitions = next.repetitions {
                TrainPanelRepButtons(rowID: next.rowID)
                Button(intent: LogSetIntent(rowID: next.rowID, repetitions: repetitions)) {
                    TrainPanelButtonFace(words: WorkoutLogCopy.logSet, width: nil)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("train.panel.log")
            } else {
                Link(destination: TrainPanelLink.url) {
                    TrainPanelButtonFace(words: lift.next == nil ? WorkoutLogCopy.finish : WorkoutLogCopy.open, width: nil)
                }
                .accessibilityIdentifier("train.panel.open")
            }
        }
    }
}

struct TrainPanelRepButtons: View {
    let rowID: UUID

    var body: some View {
        Button(intent: ChangeRepetitionsIntent(rowID: rowID, by: -1)) { TrainPanelButtonFace(words: WorkoutLogCopy.oneRepFewer, width: 48) }
            .buttonStyle(.plain)
            .accessibilityIdentifier("train.panel.fewer")
        Button(intent: ChangeRepetitionsIntent(rowID: rowID, by: 1)) { TrainPanelButtonFace(words: WorkoutLogCopy.oneRepMore, width: 48) }
            .buttonStyle(.plain)
            .accessibilityIdentifier("train.panel.more")
    }
}

/// The one with no width of its own is the panel's main button, in gold.
struct TrainPanelButtonFace: View {
    let words: String
    let width: CGFloat?

    var body: some View {
        Text(words)
            .font(.system(size: width == nil ? 18 : 17, weight: width == nil ? .bold : .semibold))
            .foregroundStyle(width == nil ? TrainPanelPalette.onGold : TrainPanelPalette.words)
            .lineLimit(1)
            .frame(width: width, height: TrainPanelButtons.height)
            .frame(maxWidth: width == nil ? .infinity : nil)
            .background(width == nil ? TrainPanelPalette.gold : TrainPanelPalette.button, in: Capsule())
            .contentShape(Capsule())
    }
}
