import Foundation
import IronroadCore

/// The words of a guided stretch. They register with the run's (`RunCopy.all`), whose recorder it has.
public enum StretchCopy {
    public static let stretch = "Stretch", stretching = "Stretching", gold = "STRETCH"
    public static let leftSide = "Left side", rightSide = "Right side", held = "Held", inAll = "In all"

    public static func side(_ side: StretchSession.Side) -> String { side == .left ? leftSide : rightSide }
    /// "0:45 each side".
    public static func each(_ time: String) -> String { "\(time) each side" }
    /// "4 of 8".
    public static func place(_ number: Int, of all: Int) -> String { "\(number) of \(all)" }
    /// "8 holds, about 7 min".
    public static func sum(holds: Int, seconds: Double) -> String {
        "\(holds) \(holds == 1 ? "hold" : "holds"), about \(max(1, Int((seconds / 60).rounded()))) min"
    }
    /// The notice for the end of one, with the app away.
    public static func done(_ hold: StretchSession.Hold) -> String { RunCopy.done(hold.stretch.name) }
    public static func after(_ next: StretchSession.Hold?) -> String { next.map { "\(WorkoutLogCopy.then) \(called($0).lowercasedFirst)" } ?? wasLast }
    static let wasLast = "That was the last one."

    /// "Right side" of the one in hand, or the next one's name.
    static func called(_ hold: StretchSession.Hold) -> String { hold.side == .right ? rightSide : hold.stretch.name }

    static var all: [String] {
        let holds = StretchSession().holds, words: [String] = [stretch, stretching, gold, leftSide, rightSide, held, inAll, wasLast, each("0:45"), place(4, of: 8)]
        let sums: [String] = [sum(holds: 8, seconds: 400), sum(holds: 1, seconds: 45), RunCopy.discard(.stretching)]
        let theirs: [String] = holds.flatMap { [$0.stretch.name, done($0), after($0)] }
        return words + sums + theirs
    }
}

private extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

/// One stretch in the list before START, with both its sides in it.
struct StretchListRow: Equatable, Identifiable {
    /// How far the player is with it, in the list beside a hold on iPad.
    enum Standing: Equatable { case toCome, inHand, done }

    let stretch: Stretch
    /// "0:45 each side", or the side in hand.
    let detail: String
    let standing: Standing
    var id: Stretch { stretch }

    /// None is in hand before START, so none says which side it is on.
    static func rows(_ session: StretchSession, isBegun: Bool = true) -> [StretchListRow] {
        let current = isBegun ? session.current : nil
        return Stretch.allCases.compactMap { stretch -> StretchListRow? in
            let holds = session.holds.enumerated().filter { $0.element.stretch == stretch }
            guard let first = holds.first, let last = holds.last else { return nil }
            let isInHand = current?.stretch == stretch, time = WorkoutLogCopy.clock(first.element.seconds)
            let side = isInHand ? current?.side.map(StretchCopy.side) : nil
            return StretchListRow(stretch: stretch, detail: side ?? (stretch.hasSides ? StretchCopy.each(time) : time),
                         standing: isInHand ? .inHand : isBegun && last.offset < session.index ? .done : .toCome)
        }
    }
}

/// A guided stretch at one instant, as its screen has it.
struct StretchNumbers: Equatable {
    /// Under the ring.
    enum Under: Equatable {
        case getIntoPlace
        /// What this hold has paid so far. Nil while nobody can say.
        case earned(String?)
        case paused(String)
    }

    let hold: StretchSession.Hold
    let side: String?
    /// "4 of 8".
    let place: String
    /// The seconds to get into place, and then the time left.
    let timeLeft: String
    let under: Under
    /// HOLD LONGER is there.
    let isCounting: Bool
    let isPaused: Bool
    /// Nil until the player's figures are here.
    let level: LiveWorkoutPresentation.HoldLevel?
    let next: (title: String, detail: String?)
    let rows: [StretchListRow]

    static func == (one: StretchNumbers, other: StretchNumbers) -> Bool {
        one.hold == other.hold && one.place == other.place && one.timeLeft == other.timeLeft && one.under == other.under && one.isCounting == other.isCounting
            && one.level == other.level && one.next == other.next && one.rows == other.rows
    }

    /// Nil for a workout that is no stretch.
    init?(_ reading: RunReading) {
        let body = reading.body, active = body.clock.activeSeconds(at: body.end(at: reading.now))
        guard let session = body.stretches?.settled(at: active), let hold = session.current ?? session.holds.last else { return nil }
        self.hold = hold
        side = hold.side.map(StretchCopy.side)
        place = StretchCopy.place(min(session.index + 1, session.holds.count), of: session.holds.count)
        isPaused = body.clock.isPaused
        let before = session.holds.compactMap(\.held).reduce(0, +), elapsed: Int
        switch session.phase(at: active) {
        case .gettingReady(let seconds):
            (timeLeft, elapsed, isCounting) = (String(seconds), 0, false)
        case .holding(let held, let left, _):
            (timeLeft, elapsed, isCounting) = (WorkoutLogCopy.clock(Double(left)), held, true)
        case .done:
            (timeLeft, elapsed, isCounting) = (WorkoutLogCopy.clock(0), 0, false)
        }
        let paid = RunPreview.held(body, seconds: before + Double(elapsed))
        under = if let paused = body.clock.pausedFor(at: reading.now) {
            .paused(RunCopy.paused(WorkoutLogCopy.clock(paused)))
        } else if isCounting {
            // Nothing until there is a figure.
            .earned(elapsed == 0 ? nil : paid.flatMap { all in RunPreview.held(body, seconds: before).map { XPFormat.signed(max(0, all - $0)) } })
        } else {
            .getIntoPlace
        }
        level = body.figures.map { LiveWorkoutPresentation.level(.flexibility, of: $0, earning: paid ?? 0) }
        next = if let after = session.next { (StretchCopy.called(after), WorkoutLogCopy.clock(after.seconds)) } else { (WorkoutLogCopy.finish, nil) }
        rows = StretchListRow.rows(session)
    }

    /// "+130 XP" of the hold just over, and how long ago that was. Nil at any other moment.
    static func justPaid(_ body: RunBody, at now: Date) -> (words: String, since: Double)? {
        let active = body.clock.activeSeconds(at: now)
        guard !body.clock.isPaused, let session = body.stretches?.settled(at: active), session.index > 0, let last = session.holds[session.index - 1].held,
              (0..<StretchMotion.paidFor).contains(active - session.turnedAt) else { return nil }
        let all = session.holds.compactMap(\.held).reduce(0, +)
        guard let after = RunPreview.held(body, seconds: all), let before = RunPreview.held(body, seconds: all - last),
              (after - before).rounded(.toNearestOrEven) > 0 else { return nil }
        return (RunCopy.xp(XPFormat.signed(after - before)), active - session.turnedAt)
    }

    /// How full the ring is, between one second and the next too.
    static func fill(_ body: RunBody, at now: Date) -> Double {
        let active = body.clock.activeSeconds(at: now)
        return body.stretches?.settled(at: active).fill(at: active) ?? 0
    }
}

/// How the XP of a hold comes up and goes, as its board has it.
enum StretchMotion {
    static let paidFor = 1.5

    /// Large at first, and faded away over the last third of a second.
    static func paid(_ since: Double) -> (scale: Double, opacity: Double) {
        let up = min(1, max(0, since / 0.18)), left = min(1, max(0, (paidFor - since) / 0.35))
        return (1.4 - 0.4 * up, min(1, 0.3 + up) * left)
    }
}
