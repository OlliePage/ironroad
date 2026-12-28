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
         ("a long name with no rest", lift(longestName, (1, 3), load: "12 kg", repetitions: 15, rest: nil, answer: nil))]
    }

    private static func size(_ view: some View, width: CGFloat) -> CGSize {
        UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 1_000))
    }

    /// The panel as it stands, and what it says, a line at a time and in lower case.
    private static func words(_ lift: TrainPanelState.Lift, isStale: Bool = false, width: CGFloat) throws -> String {
        let host = try WorkoutViewHost(
            TrainPanelView(state: .init(revision: 1, body: .lift(lift)), isStale: isStale)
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
            #expect(Self.size(view, width: width).width <= width, "\(name) is too wide")
        }
    }

    @Test("The longest name is whole, on two lines", arguments: widths)
    func longestName(_ width: CGFloat) throws {
        for (name, lift) in Self.sheet where lift.next?.name == Self.longestName {
            let words = try Self.words(lift, width: width)
            #expect(words.contains("single leg standing") && words.contains("raise (dumbbell)"), "\(name): \(words)")
            #expect(!words.contains("…") && !words.contains("..."), "\(name): \(words)")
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
