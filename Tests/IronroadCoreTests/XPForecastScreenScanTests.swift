import Foundation
import Testing

/// Two things about the XP forecast that only the app's own source can show,
/// because the Core test target cannot run its screens: when the plan is read
/// again, and how a session with no estimate is drawn.
@Suite("XP forecast screens")
struct XPForecastScreenScanTests {
    private static let rootScreen = "Apps/iOS/PhoneRootScreen.swift"

    /// Each moment the plan has to be read again, as the root screen asks for it.
    /// Miss one and a day already trained goes on being shown as planned.
    private static let rereads = [
        "a workout lands": "xpForecast.follow(workoutCoordinator)",
        "the player comes back to the app": "if runsLiveRefreshes, old == .background { Task { await xpForecast.refreshShown() } }",
        "the day changes": """
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) { _ in
                guard runsLiveRefreshes, scenePhase != .background else { return }
                Task { await xpForecast.refreshShown() }
            }
            """,
        "Home is pulled down": """
            refreshWorkoutProgress: {
                async let forecast: Void = xpForecast.refreshShown()
                await workoutCoordinator.refresh()
                await forecast
            }
            """
    ]

    /// The code alone: no comments, no strings, no spacing.
    private static func bare(_ source: String) -> String {
        String(decoding: SwiftLiteralMask.mask(source), as: UTF8.self).filter { !$0.isWhitespace }
    }

    private static func missing(fromBare code: String) -> [String] {
        rereads.filter { !code.contains(bare($0.value)) }.map(\.key).sorted()
    }

    @Test("The plan is read again whenever it may have changed")
    func theRootScreenReadsThePlanAgain() throws {
        #expect(Self.missing(fromBare: Self.bare(try SwiftLiteralMask.source(Self.rootScreen))) == [])
    }

    @Test("A screen that stops asking is caught")
    func eachMomentIsMissedWhenItsCodeGoes() throws {
        let code = Self.bare(try SwiftLiteralMask.source(Self.rootScreen))
        for (moment, ask) in Self.rereads {
            #expect(Self.missing(fromBare: code.replacingOccurrences(of: Self.bare(ask), with: "")) == [moment])
        }
    }

    /// `XPForecastSessionEstimate` says "Not estimated" where the plain badge
    /// would print "≈ 0", a session worth nothing.
    @Test("A session's estimate is drawn by the view that knows when there is none")
    func sessionsAreNotDrawnWithThePlainBadge() throws {
        let plain = try SwiftLiteralMask.swiftFiles(under: "Apps/iOS/XPForecast").flatMap { file in
            SwiftCallChain.calls(named: "XPForecastEstimateBadge", in: file.source)
                .filter { $0.arguments.contains("session.xp") }.map { _ in file.path }
        }
        #expect(plain == ["Apps/iOS/XPForecast/XPForecastComponents.swift"])
    }
}
