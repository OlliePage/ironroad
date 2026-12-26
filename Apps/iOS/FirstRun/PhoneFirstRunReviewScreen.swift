#if DEBUG
import IronroadCore
import SwiftUI

/// The whole first run with stand-ins for Apple, Hevy and the server, for
/// review and `IronroadFirstRunTests`. It sends nothing and asks for no
/// permission. Launched with `--ironroad-first-run`, and
/// `--ironroad-first-run-step=<step>` to start on one screen.
///
/// The stand-ins behave as the real things would for a friend: the first
/// sign-in waits, the second is let in, and any key connects.
struct PhoneFirstRunReviewScreen: View {
    static let stepPrefix = "--ironroad-first-run-step="
    static var isRequested: Bool {
        ProcessInfo.processInfo.arguments.contains(FirstRunLaunchPolicy.forceArgument)
    }

    @State private var model = Model()
    @State private var isFinished = false

    var body: some View {
        if isFinished {
            Text("The game opens here")
                .font(IronroadStyle.gameFont(size: 24)).foregroundStyle(IronroadStyle.cream)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(IronroadStyle.background)
                .accessibilityIdentifier("phone.firstRun.finished")
        } else {
            PhoneFirstRunScreen(startingAt: Self.start, services: model.services) { isFinished = true }
        }
    }

    static var start: FirstRunStep {
        ProcessInfo.processInfo.arguments.first { $0.hasPrefix(stepPrefix) }
            .flatMap { FirstRunStep(rawValue: String($0.dropFirst(stepPrefix.count))) } ?? .gate
    }

    @MainActor
    private final class Model {
        private var signIns = 0
        /// Starting on a later screen means signing in is behind us.
        private var isConnected = !(FirstRunStep.tour + [.signIn, .waiting]).contains(PhoneFirstRunReviewScreen.start)
        private var hasHevy = false

        var services: FirstRunServices {
            FirstRunServices(
                facts: { [self] in
                    FirstRunFacts(isConnected: isConnected, offersSignIn: true, needsWeight: true, offersHevy: true,
                                  liftsCount: hasHevy, alertsUndecided: true, hasSession: hasHevy)
                },
                waitingWords: { ["amber", "otter"] },
                signIn: { [self] in
                    signIns += 1
                    guard signIns > 1 else { return .waiting(["amber", "otter"]) }
                    isConnected = true
                    return .letIn
                },
                privacyPolicy: URL(string: "https://ironroad.invalid/privacy"),
                saveWeight: { _ in nil },
                connectHevy: { [self] _ in
                    hasHevy = true
                    return .connected(.init(title: "Full Body", day: "Yesterday"))
                },
                copiedKey: { "review-key" },
                turnOnHealth: { _ in },
                turnOnAlerts: {},
                session: { Self.session })
        }

        /// The server's own answer for a real first session, from the test
        /// that scores one (18,303 XP).
        private static let session = FirstRunSession(
            title: "Full Body", endedAt: Date().addingTimeInterval(-86_400), xp: 18_303,
            gains: [(Skill.quads, 18, 0.05), (.chest, 17, 0.07), (.shoulders, 17, 0.83), (.back, 16, 0.68),
                    (.triceps, 13, 0.02), (.glutes, 10, 0.08), (.hamstrings, 10, 0.08), (.biceps, 9, 0.10)]
                .map { .init(skill: $0.0, from: 1, to: $0.1, progress: $0.2) })
    }
}
#endif
