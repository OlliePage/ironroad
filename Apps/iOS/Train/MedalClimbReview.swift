#if DEBUG
import IronroadCore
import SwiftUI

/// The climb by itself, with made-up runs:
/// `--ironroad-demo-medal-climb <bronze|silver|gold|first|half>`.
/// A run that goes by itself wins the medal after `--ironroad-train-medal`.
/// `--ironroad-train-moment <milliseconds>` holds it at that time.
struct MedalClimbReview: View {
    static let argument = "--ironroad-demo-medal-climb"

    static func value(after name: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
    }

    /// Seconds a kilometre over 6 km, the newest of them last. Today's is 5:35.
    nonisolated private static let paces: [String: [Double]] = [
        "bronze": [321, 330, 337, 350, 351, 352, 353, 354, 340],
        "silver": [333, 336, 350, 351, 352, 353, 354, 355, 338],
        "gold": [336, 341, 350, 351, 352, 353, 354, 355, 338],
        "first": [350],
        // Bronze at the longest name there is.
        "half": [321, 330, 337, 350, 351, 352, 353, 354, 340],
    ]

    nonisolated static func win(_ name: String) -> MedalWin? {
        let metres = name == "half" ? 21_097.5 : 6_000
        let paces = (Self.paces[name] ?? []) + [335], runs = paces.count - 1
        let efforts = paces.enumerated().map { day, pace in
            MedalEffort(id: "\(day)", workoutID: "\(day)", startedAt: TrainFixture.instant.addingTimeInterval(Double(day - runs) * 86_400 * 3),
                        raceSeconds: pace * metres / 1_000, metres: metres)
        }
        return Medals(efforts, kind: .running).win(ofWorkout: "\(runs)")
    }

    @State private var plays = 0
    @State private var isOver = false

    var body: some View {
        ZStack {
            IronroadStyle.background.ignoresSafeArea()
            if let win = Self.win(Self.value(after: Self.argument) ?? "silver") {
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
