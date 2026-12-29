#if DEBUG
import IronroadCore
import SwiftUI

/// The whole first run with stand-ins for Apple, Hevy and the server, for
/// review and `IronroadJourneyTests`. It sends nothing and asks for no
/// permission. Launched with `--ironroad-first-run`, and
/// `--ironroad-first-run-step=<step>` to start on one screen. Add `/done` to
/// arrive with its part played: three sets lifted, a night slept, Hevy
/// connected or two Health sources chosen.
///
/// `--ironroad-first-run-window=1133x744` draws it as a window of that size
/// would, so one simulator can show every iPad and iPhone.
///
/// The stand-ins behave as the real things would for a friend: the first
/// sign-in waits, the second is let in, and any key connects.
struct PhoneFirstRunReviewScreen: View {
    static let stepPrefix = "--ironroad-first-run-step="
    static let windowPrefix = "--ironroad-first-run-window="
    static var isRequested: Bool {
        ProcessInfo.processInfo.arguments.contains(FirstRunLaunchPolicy.forceArgument)
    }

    @State private var model = Model()
    @State private var isFinished = false

    var body: some View {
        if let window = Self.window {
            GeometryReader { proxy in
                run
                    .frame(width: window.width, height: window.height)
                    .clipped()
                    .border(.gray)
                    .scaleEffect(min(1, proxy.size.width / window.width, proxy.size.height / window.height))
                    .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            }
            .background(Color.black)
        } else {
            run
        }
    }

    @ViewBuilder private var run: some View {
        if isFinished {
            Text("The game opens here")
                .font(IronroadStyle.gameFont(size: 24)).foregroundStyle(IronroadStyle.cream)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(IronroadStyle.background)
                .accessibilityIdentifier("phone.firstRun.finished")
        } else {
            PhoneFirstRunScreen(startingAt: Self.start, progress: Self.progress, services: model.services) { _, _ in
                isFinished = true
            }
        }
    }

    static var window: CGSize? {
        let sides = ProcessInfo.processInfo.arguments.first { $0.hasPrefix(windowPrefix) }?
            .dropFirst(windowPrefix.count).split(separator: "x").compactMap { Double($0) }
        return sides.flatMap { $0.count == 2 ? CGSize(width: $0[0], height: $0[1]) : nil }
    }

    private static var asked: [Substring] {
        ProcessInfo.processInfo.arguments.first { $0.hasPrefix(stepPrefix) }?
            .dropFirst(stepPrefix.count).split(separator: "/") ?? []
    }

    static var start: FirstRunStep { asked.first.flatMap { FirstRunStep(rawValue: String($0)) } ?? .gate }

    private static var progress: FirstRunProgress {
        var progress = FirstRunProgress()
        guard asked.last == "done" else { return progress }
        for _ in 0..<FirstRunLift.sets { progress.lift.lift() }
        progress.hasSlept = true
        progress.hevy = connection
        progress.health.set(.activity, on: true)
        progress.health.set(.sleep, on: true)
        return progress
    }

    private static let connection = FirstRunHevyConnection(title: "Full Body", day: "Yesterday")

    @MainActor
    private final class Model {
        private var signIns = 0
        /// Starting on a later screen means signing in is behind us.
        private var isConnected = !(FirstRunStep.tour + [.signIn, .waiting]).contains(PhoneFirstRunReviewScreen.start)
        private var hasHevy = false

        var services: FirstRunServices {
            FirstRunServices(
                facts: { [self] in
                    FirstRunFacts(isConnected: isConnected, offersSignIn: true, needsName: true, needsWeight: true, offersHevy: true,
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
                suggestedName: { "Sam" },
                saveName: { _ in nil },
                saveWeight: { _ in nil },
                connectHevy: { [self] _ in
                    hasHevy = true
                    return .connected(PhoneFirstRunReviewScreen.connection)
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
