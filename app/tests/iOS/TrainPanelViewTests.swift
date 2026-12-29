import IronroadCore
import SwiftUI
import Testing

@testable import Ironroad

/// The Lock Screen's panel, drawn by the app from the same views as the extension's.
@Suite("Lock Screen panel's look", .serialized)
@MainActor
struct TrainPanelViewTests {
    /// The narrowest that iOS gives a panel on an iPhone, and that of the iPhone it is drawn for.
    private nonisolated static let widths: [CGFloat] = [343, 370]
    private static let longestName = "Single Leg Standing Calf Raise (Dumbbell)"

    private static func rest(_ phase: TrainPanelState.Rest.Phase, left: TimeInterval, of length: TimeInterval = 150) -> TrainPanelState.Rest {
        let end = Date(timeIntervalSinceNow: left)
        return .init(startedAt: end.addingTimeInterval(-length), endsAt: end, phase: phase)
    }

    private static func lift(_ name: String = "Bench Press", _ set: (Int, Int) = (4, 4), load: String? = "80 kg", repetitions: Int? = 8,
                             action: TrainPanelState.NextSet.Action = .log, rest: TrainPanelState.Rest?,
                             answer: TrainPanelState.Answer? = .init(xp: 1_747), picture: String? = nil) -> TrainPanelState.Lift {
        .init(next: .init(rowID: UUID(), name: name, setLabel: WorkoutLogCopy.setNumber(set.0, of: set.1),
                          count: WorkoutLogCopy.count(set.0, of: set.1), load: load, repetitions: repetitions, mostRepetitions: 100, action: action),
              rest: rest, answer: answer, picture: picture)
    }

    private static let record = TrainPanelState.Record(name: "Bench Press", text: "Best one-rep max, 104 kg")

    private static var sheet: [(name: String, lift: TrainPanelState.Lift)] {
        [("LockScreen", lift(rest: rest(.running, left: 96))),
         ("LockRestOver", lift(rest: rest(.over, left: -60))),
         ("LockNoRest", lift("Bench Press", (1, 4), rest: nil, answer: nil)),
         ("LockAllDone", .init(next: nil, rest: nil, answer: .init(xp: 360), picture: nil)),
         ("LockWaiting", lift("Floor Press", (2, 3), load: "60 kg", repetitions: 10, rest: rest(.running, left: 72), answer: .init(xp: nil))),
         ("LockHold", lift("Plank", (3, 3), load: "0:45", repetitions: nil, action: .open, rest: rest(.running, left: 52, of: 90), answer: .init(xp: 853))),
         ("LockLongName", lift(longestName, (2, 3), load: "12 kg", repetitions: 15, rest: rest(.running, left: 41, of: 90), answer: .init(xp: 412))),
         ("LockBodyWeight", lift("Push Up", (2, 3), load: nil, repetitions: 15, rest: rest(.running, left: 62, of: 90), answer: .init(xp: 1_204))),
         ("a hold going on", lift(rest: rest(.running, left: 180))),
         ("a long name with no rest", lift(longestName, (1, 3), load: "12 kg", repetitions: 15, rest: nil, answer: nil)),
         ("LockRecord", lift(rest: rest(.running, left: 96), answer: .init(xp: 1_747, record: record))),
         ("LockRecordNext", lift(longestName, (1, 3), load: "12 kg", repetitions: 15, rest: rest(.running, left: 96), answer: .init(xp: 1_747, record: record))),
         ("a record as the last set of all", .init(next: nil, rest: nil, answer: .init(xp: 360, record: record), picture: nil))]
    }

    private static func run(distance: String? = "4.18", beats: String? = "159", pace: String? = "4:55", gap: String? = "+14 m", name: String = "Last time",
                            paused: TimeInterval? = nil, active: TimeInterval = 1_408, xp: String = "25,377 XP", next: String = "62 in 820 m") -> TrainPanelState.Run {
        let now = Date.now
        return .init(distance: distance, countsFrom: now.addingTimeInterval(-active), pausedAt: paused.map { now.addingTimeInterval(-$0) }, beats: beats,
                     pace: pace, ghost: gap.map { .init(name: name, gap: $0, isInFront: $0.hasPrefix("+")) },
                     strip: distance == nil ? nil : .init(xp: xp, next: next, progress: 0.6967, ghost: gap == nil ? nil : 0.6943, marks: [
                        .init(skill: .calves, at: 0.3833, isReached: true), .init(skill: .endurance, at: 0.8333, isReached: false),
                     ], hasFlag: true), writtenAt: now)
    }

    /// Those of its boards, and the longest that a very long run could make.
    private static var runs: [(name: String, run: TrainPanelState.Run, isStale: Bool)] {
        [("RunLock", run(), false), ("RunLockBehind", run(distance: "3.62", pace: "5:32", gap: "−26 m"), false),
         ("RunLockPlain", run(gap: nil), false), ("RunLockNoHeart", run(beats: nil), false),
         ("RunLockPause", run(beats: nil, pace: nil, gap: nil, paused: 48), false), ("RunLockOld", run(), true),
         ("RunLockClock", run(distance: nil, pace: nil, gap: nil), false),
         ("a marathon", run(distance: "42.19", beats: "188", pace: "12:47", gap: "+1,204 m", name: "Your best half marathon", active: 19_000, xp: "256,163 XP",
                            next: "71 in 12.4 km"), false),
         ("a marathon, stale", run(distance: "42.19", gap: "+1,204 m", active: 19_000, xp: "256,163 XP"), true),
         ("a marathon with no heart", run(distance: "42.19", beats: nil, pace: "12:47", gap: "+1,204 m", active: 38_000), false),
         ("hours by the clock", run(distance: nil, pace: nil, gap: nil, active: 19_000), false)]
    }

    private static func size(_ view: some View, width: CGFloat) -> CGSize {
        UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 1_000))
    }

    /// The panel as it stands, and what it says, a line at a time and in lower case.
    private static func words(_ lift: TrainPanelState.Lift, isStale: Bool = false, width: CGFloat) throws -> String {
        try words(.lift(lift), isStale: isStale, width: width)
    }

    private static func words(_ body: TrainPanelState.Body, isStale: Bool, width: CGFloat) throws -> String {
        let host = try WorkoutViewHost(
            TrainPanelView(state: .init(revision: 1, body: body), isStale: isStale)
                .frame(width: width).background(TrainPanelPalette.panel)
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(.black))
        defer { host.close() }
        return try PageReading(host.window, scale: 3).text
    }

    @Test("Nothing in any state is cut off by the 160 points iOS allows", arguments: widths)
    func height(_ width: CGFloat) {
        for (name, lift) in Self.sheet {
            let view = TrainPanelLiftView(lift: lift, clock: TrainPanelState.clock(lift.rest, isStale: false))
            let needed = Self.size(view.panel(isClose: true), width: width - 2 * TrainPanelLiftView.margin)
            #expect(needed.height <= view.height && view.height <= 160, "\(name) needs \(needed.height)")
            let whole = Self.size(view, width: width).width
            // Words that shrink to fit are rounded up to the next dot, a third of a point.
            #expect(whole <= width + 0.5, "\(name) is \(whole) wide")
        }
    }

    @Test("The longest name is whole, on two lines",
          .notBeforeARelease("reads a long name at every width"), arguments: widths)
    func longestName(_ width: CGFloat) throws {
        for (name, lift) in Self.sheet where lift.next?.name == Self.longestName {
            let words = try Self.words(lift, width: width)
            #expect(words.contains("single leg standing") && words.contains("raise (dumbbell)"), "\(name): \(words)")
            #expect(!words.contains("…") && !words.contains("..."), "\(name): \(words)")
        }
    }

    @Test("Nothing of a run is cut off or too wide", arguments: widths)
    func runHeight(_ width: CGFloat) {
        for (name, run, isStale) in Self.runs {
            let size = Self.size(TrainPanelRunView(run: run, isStale: isStale), width: width)
            #expect(size.height <= 160 && size.width <= width, "\(name): \(size)")
        }
    }

    @Test("No word of a run is cut short, and its distance is there",
          .notBeforeARelease("reads the words of every state of a run at every width"), arguments: widths)
    func runWordsAreWhole(_ width: CGFloat) throws {
        for (name, run, isStale) in Self.runs {
            let words = try Self.words(.run(run), isStale: isStale, width: width)
            #expect(!words.contains("…") && !words.contains("..."), "\(name): \(words)")
            if let distance = run.distance { #expect(words.contains(distance), "\(name): \(words)") }
        }
    }

    @Test("Each state of a run says what is known, and nothing that is old",
          .notBeforeARelease("reads the words of every state of a run"))
    func runWords() throws {
        func words(_ name: String) throws -> String {
            let (_, run, isStale) = try #require(Self.runs.first { $0.name == name })
            return try Self.words(.run(run), isStale: isStale, width: 370)
        }
        let going = try words("RunLock"), paused = try words("RunLockPause"), old = try words("RunLockOld"), clock = try words("RunLockClock")
        for word in ["159", "heart", "4:55", "pace", "14 m", "last time", "25,377 xp", "62 in 820 m"] { #expect(going.contains(word), "\(word): \(going)") }
        #expect(paused.contains("23:28") && paused.contains("paused") && paused.contains("0:4") && !paused.contains("heart"), "\(paused)")
        #expect(old.contains("open ironroad to carry on") && old.contains("23:2") && !old.contains("pace") && !old.contains("heart") && !old.contains("820"), "\(old)")
        #expect(clock.contains("23:2") && clock.contains("159") && !clock.contains("km") && !clock.contains("open"), "\(clock)")
    }

    @Test("A record is said with its lift's name, and the set, its XP and the clock stay",
          .notBeforeARelease("reads the words of a record at every width"), arguments: widths)
    func recordWords(_ width: CGFloat) throws {
        for (name, lift) in Self.sheet where lift.answer?.record != nil && lift.next != nil {
            let words = try Self.words(lift, width: width)
            for word in ["bench press", "one-rep max", "104 kg", "1,747 xp", "log set"] { #expect(words.contains(word), "\(name), \(word): \(words)") }
        }
    }

    @Test("A rest that ended with nothing to redraw it says 0:00, and the set can be logged", arguments: [false, true])
    func restOver(isStale: Bool) throws {
        let words = try Self.words(Self.lift(rest: Self.rest(.running, left: -30)), isStale: isStale, width: 370)
        #expect(words.contains("0:00") && words.contains("log set"), "\(words)")
    }

    @Test("Before a hold ends the rest after it stands at its whole length")
    func holdGoingOn() throws {
        let words = try Self.words(Self.lift(rest: Self.rest(.running, left: 180)), width: 370)
        #expect(words.contains("2:30"), "\(words)")
    }

    @Test("Every button is at least 44 points high")
    func buttons() {
        for (name, lift) in Self.sheet {
            let row = TrainPanelButtons(lift: lift, clock: TrainPanelState.clock(lift.rest, isStale: false))
            #expect(Self.size(row, width: 311).height >= 44, "\(name)")
        }
        for (words, width) in [(WorkoutLogCopy.oneRepFewer, 48), (WorkoutLogCopy.fifteenMore, 70), (WorkoutLogCopy.logSet, nil)] as [(String, CGFloat?)] {
            #expect(Self.size(TrainPanelButtonFace(words: words, width: width), width: 100).height >= 44, "\(words)")
        }
    }
}
