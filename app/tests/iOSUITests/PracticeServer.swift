import Foundation
import XCTest

/// The practice server a screen test plays against, and how the real app is
/// pointed at it. `tools/qa/check_train.py phone` starts and fills the server,
/// then hands these over with Xcode's `TEST_RUNNER_` prefix:
/// IRONROAD_PRACTICE_SETUP_CODE, _CONTROL and _CONTROL_KEY.
struct PracticeServer {
    let setupCode: String
    /// The runner's own listener. It answers while the server itself is stopped.
    private let control: (address: URL, key: String)?

    enum Failure: Error {
        case incompleteSettings
        case connectionControlUnavailable
        case connectionWasNotSaved
        case controlRefused(path: String, status: Int)
    }

    /// Skips the test when nothing is set: an ordinary run has no practice server.
    init(environment: [String: String] = ProcessInfo.processInfo.environment) throws {
        let names = ["SETUP_CODE", "CONTROL", "CONTROL_KEY"]
        let values = names.compactMap { environment["IRONROAD_PRACTICE_" + $0] }.filter { !$0.isEmpty }
        if values.isEmpty { throw XCTSkip("Run by tools/qa/check_train.py phone, which starts the practice server.") }
        guard values.count == names.count, let address = URL(string: values[1]), address.scheme == "https",
              address.host == "localhost" else { throw Failure.incompleteSettings }
        setupCode = values[0]
        control = (address, values[2])
    }

    /// For a runner that starts a server of its own and offers no control over it.
    init(setupCode: String) {
        self.setupCode = setupCode
        control = nil
    }

    func stop() async throws { try await ask("/server/stop") }
    func start() async throws { try await ask("/server/start") }

    /// Hevy hands over its own copy of the routine, done since the test began.
    func sendHevysCopy() async throws { try await ask("/hevy/copy") }

    /// The app of the release before, on an iPhone that has never had one. Only with the runner's `--before`.
    func installTheAppBefore() async throws { try await ask("/app/before") }
    /// This build over it, as TestFlight does. What the app kept stays.
    func updateTheApp() async throws { try await ask("/app/update") }

    /// That so many workouts have come into the Log since the test began, that
    /// the server's health report is well, and that the skills gained the XP
    /// and stand at the total level the app showed. The runner prints what was wrong.
    func check(ironroad: Int = 0, hevy: Int = 0, outings: Int = 0, shown: Int? = nil, level: Int? = nil,
               chestOpened: Bool? = nil) async throws {
        let asked: [String: Int?] = ["ironroad": ironroad, "hevy": hevy, "outings": outings, "shown": shown, "level": level,
                                    "chestOpened": chestOpened.map { $0 ? 1 : 0 }]
        try await ask("/check", asked.compactMapValues { $0 })
    }

    private func ask(_ path: String, _ values: [String: Int] = [:]) async throws {
        guard let control else { throw Failure.incompleteSettings }
        // Starting answers only once the server is ready, which can take a while on a busy Mac.
        var request = URLRequest(url: control.address.appendingPathComponent(path), timeoutInterval: 150)
        request.httpMethod = "POST"
        request.setValue(control.key, forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(values)
        let (_, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 204 else { throw Failure.controlRefused(path: path, status: status) }
    }

    // MARK: Connecting the app

    /// Settings, Connection, one paste, then a fresh start on Home. The app must
    /// already be running. Nothing is photographed while the code is on screen,
    /// and Xcode's own log of what was typed must stay private.
    @MainActor
    func connect(_ app: XCUIApplication, in test: XCTestCase? = nil) throws {
        let screen = Screen(app: app)
        let settings = screen.button("phone.navigation.settings")
        guard settings.waitForExistence(timeout: 10) else { throw Failure.connectionControlUnavailable }
        settings.tap()
        let overview = screen.element("phone.settings.screen")
        guard overview.waitForExistence(timeout: 15) else { throw Failure.connectionControlUnavailable }
        // The grouped Settings overview (13 September) keeps the connection
        // form on its own page; a full setup code there connects and opens Home.
        let page = screen.element("phone.settings.connection.screen")
        // The setup code is under Developer settings and connects on Return; a
        // full code then moves on to Home with no Save step.
        let developer = screen.element("phone.settings.developer-disclosure")
        let code = app.textFields["phone.settings.setup-code"].firstMatch
        if UIDevice.current.userInterfaceIdiom == .pad {
            // Settings opens beside Connection while there is none.
            guard developer.waitForExistence(timeout: 15) else { throw Failure.connectionControlUnavailable }
            developer.tap()
            guard code.waitForExistence(timeout: 15) else { throw Failure.connectionControlUnavailable }
        } else {
            let connectors = screen.button("phone.settings.connectors")
            try screen.reveal(connectors, in: overview)
            connectors.tap()
            screen.button("phone.settings.connection").tap()
            guard page.waitForExistence(timeout: 15) else { throw Failure.connectionControlUnavailable }
            try screen.reveal(developer, in: page)
            developer.tap()
            try screen.reveal(code, in: page)
        }
        code.tap()
        code.typeText(setupCode + "\n")
        guard screen.element("phone.home.screen").waitForExistence(timeout: 10), !page.isHittable else {
            throw Failure.connectionWasNotSaved
        }
        // Begin from a fresh start with the saved connection, on Home as before.
        // Once Return has connected, XCTest sometimes waits a minute at every
        // further step for an animation that has ended (iOS 27.2).
        app.terminate()
        app.launchArguments = ["--ironroad-home-first"]
        app.launch()
        // Home opens without a connection as well; the pill then offers one.
        guard screen.element("phone.home.screen").waitForExistence(timeout: 15),
              !screen.button("phone.resources.connect").exists else { throw Failure.connectionWasNotSaved }
    }

    /// The few steps connecting takes, kept apart from any one test's helpers.
    @MainActor
    private struct Screen {
        let app: XCUIApplication

        func element(_ identifier: String) -> XCUIElement {
            app.descendants(matching: .any).matching(identifier: identifier).firstMatch
        }

        func button(_ identifier: String) -> XCUIElement {
            app.buttons.matching(identifier: identifier).firstMatch
        }

        /// Dragged by the form's left margin: Settings has its switches down the
        /// right, and a drag begun on one turns it on instead of scrolling.
        func reveal(_ control: XCUIElement, in form: XCUIElement) throws {
            for _ in 0..<10 {
                if isInView(control, on: form), control.isHittable { return }
                let start = form.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.80))
                let end = form.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.45))
                start.press(forDuration: 0.1, thenDragTo: end)
            }
            throw Failure.connectionControlUnavailable
        }

        /// Whether a control's middle is on the page and clear of the pill that floats over it.
        private func isInView(_ control: XCUIElement, on page: XCUIElement) -> Bool {
            guard control.exists, !control.frame.isEmpty else { return false }
            let middle = CGPoint(x: control.frame.midX, y: control.frame.midY)
            let pill = element("phone.resources.island")
            return page.frame.contains(middle) && (!pill.exists || !pill.frame.contains(middle))
        }
    }
}

@MainActor
extension XCUIApplication {
    /// Whether the latest workout on Home has that much XP, as soon as it has been read from the server.
    func homeSays(_ xp: Int) -> Bool {
        let latest = descendants(matching: .any).matching(identifier: "phone.home.latest-workout").firstMatch
        let end = Date().addingTimeInterval(40)
        while Date() < end {
            let words = latest.exists ? latest.label.filter { $0 != "," } : ""
            if words.split(whereSeparator: { !$0.isNumber }).contains(where: { $0 == "\(xp)" }) { return true }
            sleep(1)
        }
        return false
    }

    /// What the Skills page says under its skills: "Total level: 312".
    func totalLevel() throws -> Int {
        buttons["phone.navigation.skills"].firstMatch.tap()
        let line = totalLevelLine()
        XCTAssertTrue(line.waitForExistence(timeout: 20), "The Skills page has no total level")
        let words = line.label
        return try XCTUnwrap(Int(words.dropFirst("Total level: ".count).prefix(while: \.isNumber)), words)
    }

    /// That line, or nothing while it gives another level. It opens the friends' ladder, so it is a button,
    /// and it can go on to what there is to win back: "Total level: 312, 5 to win back".
    func totalLevelLine(_ level: Int? = nil) -> XCUIElement {
        let words = "Total level: \(level.map(String.init) ?? "[0-9]+")([^0-9].*)?"
        return descendants(matching: .any).matching(NSPredicate(format: "label MATCHES %@", words)).firstMatch
    }

    /// Scrolls its page until it lies clear of the tabs. A tap on what they cover lands on a tab instead.
    func bringIntoView(_ identifier: String) {
        func its(_ name: String) -> XCUIElement { descendants(matching: .any).matching(identifier: name).firstMatch }
        let page = scrollViews.containing(NSPredicate(format: "identifier == %@", identifier)).firstMatch
        for _ in 0..<8 where page.exists {
            let whole = page.frame, pill = its("phone.resources.island")
            let foot = pill.exists ? min(pill.frame.minY, whole.maxY) : whole.maxY, away = its(identifier).frame.midY - (whole.minY + foot) / 2
            if abs(away) < (foot - whole.minY) / 2 - 25 { break }
            // By the margin, half of the way on each side of its middle.
            let step = max(-0.3, min(0.3, away / whole.height / 2))
            page.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.45 + step))
                .press(forDuration: 0.05, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.45 - step)))
        }
    }

    /// The row of a routine in the list that planning and TRAIN share, once the folder it is in is open.
    func routineRow(_ id: String) -> XCUIElement {
        let row = buttons["chooser.row.routine.\(id)"].firstMatch
        _ = buttons["chooser.press"].firstMatch.waitForExistence(timeout: 20)
        let folders = buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chooser.folder.'"))
        for index in 0..<folders.count where !row.exists { folders.element(boundBy: index).tap() }
        bringIntoView("chooser.row.routine.\(id)")
        return row
    }

    /// Ticked in TRAIN, which may have ticked it already: a tap then took the tick off, and START waits.
    func tickRoutine(_ id: String) {
        let row = routineRow(id)
        row.tap()
        if !buttons["chooser.press"].firstMatch.isEnabled { row.tap() }
    }
}
