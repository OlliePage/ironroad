import Foundation
import XCTest

/// The live decay-risk marker (`nt-decay-warnings`) on the real phone UI
/// against a disposable HTTPS loopback QA server started with
/// `DECAY_DIGEST_ENABLED=true`. The runner seeds one skill whose level the
/// server forecasts to fall within 48 hours, without moving the QA clock (a
/// forecast stamped ahead of the Simulator's wall clock is correctly
/// refused); the recipe is in docs/operations/2026-09-16-weekly-decay-digest.md.
///
/// The test proves, in order: the Stats tile shows the marker for that skill
/// alone; pausing decay in
/// Settings retires it; ending the pause lets the next fresh forecast
/// restore it. Use a dedicated disposable Simulator with no personal
/// Ironroad profile. Prefix these with TEST_RUNNER_ when invoking xcodebuild:
/// IRONROAD_DECAY_ACCEPTANCE_URL, _READ_KEY, _SETUP_CODE and _SKILL.
@MainActor
final class IronroadDecayWarningAcceptanceTests: XCTestCase {
    private var app: XCUIApplication!
    private var configuration: Configuration!
    private var isConfiguringConnection = true

    override func setUp() async throws {
        continueAfterFailure = false
        configuration = try Configuration(environment: ProcessInfo.processInfo.environment)
        guard try await pauseIsActive() == false else { throw AcceptanceFailure.requiresUnpausedRig }
        guard try await forecastSkills() == [configuration.skill] else {
            throw AcceptanceFailure.requiresSeededForecast
        }
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-demo-skills"]
        app.launch()
        try pointAppAtLocalServer()
    }

    /// Not `async`: a stopping failure runs this at once, on the main thread
    /// that the failed test still holds. An `async` one waits for that same
    /// thread, for ever. XCTest keeps its own picture of the failure.
    override func tearDownWithError() throws {
        app?.terminate()
        app = nil
        // The test ends its own pause through Settings. A run that fails while
        // paused leaves the rig paused, and the next setUp refuses it loudly.
        configuration = nil
    }

    func testMarkerAppearsForTheForecastSkillAndPauseRetiresIt() async throws {
        openSkills()
        let tile = button("phone.skills.\(configuration.skill)")
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        let marker = element("phone.skills.\(configuration.skill).decay-marker")
        XCTAssertTrue(marker.waitForExistence(timeout: 20), "The forecast skill's tile should carry the risk marker")
        XCTAssertEqual(tilesWithWarning(), ["phone.skills.\(configuration.skill).decay-marker"],
                       "Only the forecast skill is marked")
        capture("Stats with the 48-hour decay risk marker")

        try setPause(true)
        openSkills()
        XCTAssertTrue(marker.waitForNonExistence(timeout: 10), "Pausing decay should retire the marker")
        XCTAssertEqual(tilesWithWarning(), [])
        let pausedForecast = try await forecastSkills()
        XCTAssertEqual(pausedForecast, [], "A paused rig forecasts no level drop")
        capture("Stats after pausing decay")

        try setPause(false)
        openSkills()
        XCTAssertTrue(marker.waitForExistence(timeout: 20),
                      "Ending the pause should let a fresh forecast restore the marker")
        capture("Stats after ending the pause")
    }

    // MARK: Steps

    /// Stats stays in the hierarchy offscreen after its overlay closes, so
    /// only an on-screen tile proves the grid is what the player sees.
    private func openSkills() {
        let tile = button("phone.skills.\(configuration.skill)")
        if element("phone.shell.overlay").exists && tile.exists && tile.isHittable { return }
        button("phone.navigation.skills").tap()
        XCTAssertTrue(element("phone.shell.overlay").waitForExistence(timeout: 5))
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        XCTAssertTrue(tile.isHittable, "The \(configuration.skill) tile should be on screen")
    }

    private func setPause(_ paused: Bool) throws {
        button("phone.navigation.settings").tap()
        let overview = element("phone.settings.screen")
        XCTAssertTrue(overview.waitForExistence(timeout: 5))
        let toggle = app.switches["phone.settings.decay.toggle"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        try reveal(toggle, in: overview)
        XCTAssertFalse(button("phone.settings.decay").exists)
        let target = paused ? "1" : "0"
        if toggle.value as? String != target {
            // The switch knob, not the label, is the control on iOS 26.
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        }
        let saved = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@ AND isEnabled == true", target), object: toggle)
        XCTAssertEqual(XCTWaiter.wait(for: [saved], timeout: 10), .completed,
                       "The pause toggle should settle at \(target)")
        if paused {
            XCTAssertTrue(toggle.label.contains("Paused until"))
        }
        // Switching destination swaps the overlay straight to Stats.
        openSkills()
    }

    private func tilesWithWarning() -> [String] {
        let markers = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH 'phone.skills.' AND identifier ENDSWITH '.decay-marker'"))
        return markers.allElementsBoundByIndex.map(\.identifier).sorted()
    }

    private func pointAppAtLocalServer() throws {
        let settings = button("phone.navigation.settings")
        guard settings.waitForExistence(timeout: 10) else {
            throw AcceptanceFailure.requiredConnectionControlUnavailable
        }
        settings.tap()
        let overview = element("phone.settings.screen")
        guard overview.waitForExistence(timeout: 5) else {
            throw AcceptanceFailure.requiredConnectionControlUnavailable
        }
        let connectors = button("phone.settings.connectors")
        try reveal(connectors, in: overview)
        connectors.tap()
        button("phone.settings.connection").tap()
        let screen = element("phone.settings.connection.screen")
        guard screen.waitForExistence(timeout: 5) else {
            throw AcceptanceFailure.requiredConnectionControlUnavailable
        }
        // Only disposable local credentials are typed; Settings is never captured.
        // The setup code is under Developer settings and connects on Return; a
        // full code then moves on to Home with no Save step.
        let developer = element("phone.settings.developer-disclosure")
        try reveal(developer, in: screen)
        developer.tap()
        let code = app.textFields["phone.settings.setup-code"].firstMatch
        try reveal(code, in: screen)
        code.tap()
        code.typeText(configuration.setupCode + "\n")
        guard element("phone.home.screen").waitForExistence(timeout: 10), !screen.isHittable else {
            throw AcceptanceFailure.connectionProfileDidNotSave
        }
        isConfiguringConnection = false
        // Begin from a fresh start with the saved connection, on Home as before.
        // Once Return has connected, XCTest sometimes waits a minute at every
        // further step for an animation that has ended (iOS 27.2).
        app.terminate()
        app.launchArguments = ["--ironroad-home-first"]
        app.launch()
        // Home opens without a connection as well; the pill then offers one.
        guard element("phone.home.screen").waitForExistence(timeout: 15),
              !button("phone.resources.connect").exists else {
            throw AcceptanceFailure.connectionProfileDidNotSave
        }
        // The award that sets this rig up is news. The app opens its result by
        // itself, and after that the diary task it finished, over every tab.
        let result = element("phone.outcome.detail")
        if result.waitForExistence(timeout: 10) {
            result.buttons["Close"].firstMatch.tap()
            XCTAssertTrue(result.waitForNonExistence(timeout: 10))
        }
        let task = button("phone.diary.celebration.close")
        if task.waitForExistence(timeout: 10) {
            task.tap()
            XCTAssertTrue(task.waitForNonExistence(timeout: 10))
        }
    }

    /// Scrolls until a touch reaches the control. The pill floats over the foot
    /// of the page and takes the touch there; `isHittable` does not say so.
    private func reveal(_ control: XCUIElement, in form: XCUIElement, scrollUp: Bool = true) throws {
        let pill = element("phone.resources.island")
        for _ in 0..<10 {
            if control.exists, control.isHittable, !pill.exists || !control.frame.intersects(pill.frame) { return }
            let start = form.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: scrollUp ? 0.80 : 0.45))
            let end = form.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: scrollUp ? 0.45 : 0.80))
            start.press(forDuration: 0.1, thenDragTo: end)
        }
        throw AcceptanceFailure.requiredConnectionControlUnavailable
    }

    // MARK: Server reads

    private func forecastSkills() async throws -> [String] {
        var request = URLRequest(url: endpoint("/skills"))
        request.setValue(configuration.readKey, forHTTPHeaderField: "Authorization")
        request.setValue("1", forHTTPHeaderField: "X-Ironroad-Decay-Forecast")
        let skills = try JSONDecoder().decode(SkillsRead.self, from: await data(for: request))
        guard let forecast = skills.decayForecast else { throw AcceptanceFailure.forecastDisabled }
        return forecast.skills.map(\.skill)
    }

    private func pauseIsActive() async throws -> Bool {
        var request = URLRequest(url: endpoint("/decay/pause"))
        request.setValue(configuration.readKey, forHTTPHeaderField: "Authorization")
        let state = try JSONSerialization.jsonObject(with: await data(for: request)) as? [String: Any]
        guard let state else { throw AcceptanceFailure.requestRejected }
        return !(state["active"] is NSNull || state["active"] == nil)
    }

    private func data(for request: URLRequest) async throws -> Data {
        var request = request
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
            throw AcceptanceFailure.requestRejected
        }
        return data
    }

    private func endpoint(_ path: String) -> URL {
        var components = URLComponents(url: configuration.baseURL, resolvingAgainstBaseURL: false)!
        components.path = path
        return components.url!
    }

    private func capture(_ name: String) {
        // Connection setup carries credentials; never attach that screen or its hierarchy.
        guard !isConfiguringConnection, let app, let configuration else { return }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
        var hierarchy = app.debugDescription
        for credential in configuration.credentials {
            hierarchy = hierarchy.replacingOccurrences(of: credential, with: "<redacted>")
        }
        let tree = XCTAttachment(string: hierarchy)
        tree.name = name + " hierarchy"
        tree.lifetime = .keepAlways
        add(tree)
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func button(_ identifier: String) -> XCUIElement {
        app.buttons.matching(identifier: identifier).firstMatch
    }

    private struct Configuration {
        let baseURL: URL
        let readKey: String
        let setupCode: String
        let skill: String
        var credentials: [String] { [readKey, setupCode] }

        init(environment: [String: String]) throws {
            let prefix = "IRONROAD_DECAY_ACCEPTANCE_"
            let required = ["URL", "READ_KEY", "SETUP_CODE", "SKILL"]
            if required.allSatisfy({ environment[prefix + $0] == nil }) {
                throw XCTSkip("Set the IRONROAD_DECAY_ACCEPTANCE_* local QA variables to run decay warning acceptance.")
            }
            guard required.allSatisfy({ !(environment[prefix + $0] ?? "").isEmpty }),
                  let url = URL(string: environment[prefix + "URL"]!), url.scheme == "https",
                  ["localhost", "127.0.0.1", "[::1]", "::1"].contains(url.host ?? "") else {
                throw AcceptanceFailure.requiresCompleteLocalConfiguration
            }
            baseURL = url
            readKey = environment[prefix + "READ_KEY"]!
            setupCode = environment[prefix + "SETUP_CODE"]!
            skill = environment[prefix + "SKILL"]!
        }
    }

    private struct SkillsRead: Decodable {
        struct Forecast: Decodable {
            struct Row: Decodable { let skill: String }
            let skills: [Row]
        }
        let decayForecast: Forecast?
    }

    private enum AcceptanceFailure: Error {
        case requiresCompleteLocalConfiguration
        case requiresUnpausedRig
        case requiresSeededForecast
        case forecastDisabled
        case requiredConnectionControlUnavailable
        case connectionProfileDidNotSave
        case requestRejected
    }
}
