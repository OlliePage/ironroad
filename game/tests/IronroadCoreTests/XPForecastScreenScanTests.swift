import Foundation
import Testing

/// What only the app's own source can show about the XP forecast, because the
/// Core test target cannot run its screens: when the plan is read again, and
/// how training with no estimate is drawn.
@Suite("XP forecast screens")
struct XPForecastScreenScanTests {
    private static let rootScreen = "app/sources/iOS/PhoneRootScreen.swift"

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

    /// `XPForecastEstimate` says "Not estimated" where the plain badge would
    /// print "≈ 0", a session or a week worth nothing. Only a figure already
    /// known to be one goes straight to the badge: a day with an estimate, and
    /// an exercise that has one.
    @Test("An estimate is drawn by the view that knows when there is none")
    func onlyKnownFiguresUseThePlainBadge() throws {
        let plain = try SwiftLiteralMask.swiftFiles(under: "app/sources/iOS/XPForecast").flatMap { file in
            // The badge's own declaration is found too, without arguments.
            SwiftCallChain.calls(named: "XPForecastEstimateBadge", in: file.source).filter { !$0.arguments.isEmpty }.map { call in
                "\(file.path.split(separator: "/").last!): \(call.arguments.filter { !$0.isWhitespace })"
            }
        }
        #expect(plain.sorted() == [
            "XPForecastComponents.swift: xp:xp,size:size",
            "XPForecastPlanScreen.swift: xp:tile.xp",
            "XPForecastRoutineScreen.swift: xp:xp,size:15"
        ])
    }

    /// `plan.xpEarned` runs from now, so for a later week it also holds the
    /// sessions before it, and it is 0 when nothing could be estimated.
    @Test("The screens take a period's XP from the payload, which knows what it covers")
    func noScreenReadsThePlansOwnXP() throws {
        let readers = try SwiftLiteralMask.swiftFiles(under: "app/sources").filter { Self.bare($0.source).contains(".xpEarned") }
        #expect(readers.map(\.path) == [])
    }

    /// `plan.kineticsForged` runs from now in the same way. Plan vs rest does
    /// too, and its line of differences is the only one to read it.
    @Test("The screens take a period's Kinetics from the payload as well")
    func onlyPlanAgainstRestReadsThePlansOwnKinetics() throws {
        let readers = try SwiftLiteralMask.swiftFiles(under: "app/sources").flatMap { file in
            Array(repeating: file.path, count: Self.bare(file.source).components(separatedBy: ".plan.kineticsForged").count - 1)
        }
        #expect(readers == ["app/sources/iOS/XPForecast/XPForecastRoutineScreen.swift"])
    }

    @Test("The reveal lights up the days of the week that was planned")
    func theRevealShowsItsOwnWeek() throws {
        let screen = Self.bare(try SwiftLiteralMask.source("app/sources/iOS/XPForecast/XPForecastRoutineScreen.swift"))
        #expect(screen.contains("XPForecastWeekModel(payload:payload,calendar:calendar)"))
    }
}
