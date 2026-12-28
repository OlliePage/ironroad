#if DEBUG
import IronroadCore
import SwiftUI

/// The climb by itself, with made-up runs, until a run's finish is there to
/// play it: `--ironroad-demo-medal-climb <bronze|silver|gold|first|half>`.
/// `--ironroad-train-moment <milliseconds>` holds it at that time.
struct MedalClimbReview: View {
    static let argument = "--ironroad-demo-medal-climb"

    private static func value(after name: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
    }

    /// Seconds a kilometre over 6 km, the newest of them last. Today's is 5:35.
    private static let paces: [String: [Double]] = [
        "bronze": [321, 330, 337, 350, 351, 352, 353, 354, 340],
        "silver": [333, 336, 350, 351, 352, 353, 354, 355, 338],
        "gold": [336, 341, 350, 351, 352, 353, 354, 355, 338],
        "first": [350],
        // Bronze at the longest name there is.
        "half": [321, 330, 337, 350, 351, 352, 353, 354, 340],
    ]

    private static var win: MedalWin? {
        let name = value(after: argument) ?? "silver"
        let metres = name == "half" ? 21_097.5 : 6_000
        let runs = ((paces[name] ?? []) + [335]).enumerated().map { day, pace in
            MedalEffort(id: "\(day)", workoutID: "\(day)", startedAt: Date(timeIntervalSince1970: Double(day) * 86_400),
                        raceSeconds: pace * metres / 1_000, metres: metres)
        }
        return Medals(runs, kind: .running).win(ofWorkout: "\(runs.count - 1)")
    }

    @State private var plays = 0
    @State private var isOver = false

    var body: some View {
        ZStack {
            IronroadStyle.background.ignoresSafeArea()
            if let win = Self.win {
                MedalClimbView(climb: MedalClimb(win: win), kind: .running) { isOver = true }.id(plays)
            }
            if isOver {
                Button("Play again") {
                    isOver = false
                    plays += 1
                }
                .font(IronroadStyle.gameFont(size: 24)).foregroundStyle(IronroadStyle.figure)
                .accessibilityIdentifier("train.medal.again")
            }
        }
        .environment(\.workoutMoment, Self.value(after: "--ironroad-train-moment").flatMap(Double.init).map { $0 / 1_000 })
        .preferredColorScheme(.dark)
    }
}
#endif
