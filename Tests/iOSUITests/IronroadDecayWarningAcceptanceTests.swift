import Foundation
import XCTest

/// The live decay-risk marker (`nt-decay-warnings`) on the real phone UI
/// against a disposable HTTPS loopback QA server started with
/// `DECAY_DIGEST_ENABLED=true`. The runner seeds one skill whose level the
/// server forecasts to fall within 48 hours, without moving the QA clock (a
/// forecast stamped ahead of the Simulator's wall clock is correctly
/// refused); the recipe is in docs/operations/2026-09-16-weekly-decay-digest.md.
///
/// The test proves, in order: the Stats tile shows the marker and VoiceOver
/// reads the registered warning for that skill alone; pausing decay in
/// Settings retires it; ending the pause lets the next fresh forecast
/// restore it. Use a dedicated disposable Simulator with no personal
/// Ironroad profile. Prefix these with TEST_RUNNER_ when invoking xcodebuild:
/// IRONROAD_DECAY_ACCEPTANCE_URL, _READ_KEY, _SETUP_CODE and _SKILL.
@MainActor
final class IronroadDecayWarningAcceptanceTests: XCTestCase {
    // `nt-decay-warning-ux` decision D1: no hedge word — the tile reads as
    // a fact, not a maybe.
    private static let warning = "Drops a level within 48 hours unless you practise"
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

    override func tearDown() async throws {
        // No XCUI calls here: after a stopping failure, terminating or capturing
        // the app from this async teardown hung the runner on Xcode 27. XCTest
        // attaches its own failure snapshot and ends the app with the run.
        app = nil
        // The test ends its own pause through Settings. A run that fails while
        // paused leaves the rig paused, and the next setUp refuses it loudly.
        configuration = nil
    }

    func testMarkerAppearsForTheForecastSkillAndPauseRetiresIt() async throws {
        openSkills()
        let tile = button("phone.skills.\(configuration.skill)")
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        XCTAssertTrue(wait(for: tile, valueContains: Self.warning, timeout: 20),
                      "The forecast skill's tile should carry the risk wording: \(tile.value ?? "nil")")
        XCTAssertEqual(tilesWithWarning(), ["phone.skills.\(configuration.skill)"],
                       "Only the forecast skill is marked")
        XCTAssertFalse((tile.value as? String ?? "").contains("decaying in"),
                       "Upcoming risk must not read as active decay")
        record("VoiceOver reading with the marker", tile)
        capture("Stats with the 48-hour decay risk marker")

        try setPause(true)
        openSkills()
        XCTAssertTrue(wait(for: tile, valueLacks: Self.warning, timeout: 10),
                      "Pausing decay should retire the marker: \(tile.value ?? "nil")")
        XCTAssertEqual(tilesWithWarning(), [])
        let pausedForecast = try await forecastSkills()
        XCTAssertEqual(pausedForecast, [], "A paused rig forecasts no level drop")
        record("VoiceOver reading while paused", tile)
        capture("Stats after pausing decay")

        try setPause(false)
        openSkills()
        XCTAssertTrue(wait(for: tile, valueContains: Self.warning, timeout: 20),
                      "Ending the pause should let a fresh forecast restore the marker: \(tile.value ?? "nil")")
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
        let page = element("phone.settings.decay.screen")
        // Settings reopens on the page it last showed, so a second visit may land on Atrophy.
        if !(page.waitForExistence(timeout: 2) && page.isHittable) {
            let overview = element("phone.settings.screen")
            XCTAssertTrue(overview.waitForExistence(timeout: 5))
            let link = button("phone.settings.decay")
            try reveal(link, in: overview)
            link.tap()
        }
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        let toggle = app.switches["phone.settings.decay.toggle"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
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
            XCTAssertTrue(element("phone.settings.decay.since").waitForExistence(timeout: 5))
        }
        // Switching destination swaps the overlay straight to Stats.
        openSkills()
    }

    private func tilesWithWarning() -> [String] {
        let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'phone.skills.' AND value CONTAINS %@",
                                                     Self.warning))
        return tiles.allElementsBoundByIndex.map(\.identifier).sorted()
    }

    private func wait(for element: XCUIElement, valueContains text: String, timeout: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", text),
                                                    object: element)
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }

    private func wait(for element: XCUIElement, valueLacks text: String, timeout: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "NOT (value CONTAINS %@)", text),
                                                    object: element)
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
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
        let connection = button("phone.settings.connection")
        try reveal(connection, in: overview)
        connection.tap()
        let screen = element("phone.settings.connection.screen")
        guard screen.waitForExistence(timeout: 5) else {
            throw AcceptanceFailure.requiredConnectionControlUnavailable
        }
        // Only disposable local credentials are typed; Settings is never captured.
        // A build without keys leads with the setup code; the address it
        // fills in sits under Developer settings, below it. This launch is
        // not isolated, so a build carrying keys folds the code under
        // Developer settings too: open it first in that case, once.
        let code = app.textFields["phone.settings.setup-code"].firstMatch
        let disclosure = button("phone.settings.keys-disclosure")
        let leadsWithSetupCode = code.waitForExistence(timeout: 2)
        if !leadsWithSetupCode {
            try reveal(disclosure, in: screen)
            disclosure.tap()
        }
        try reveal(code, in: screen)
        code.tap()
        code.typeText(configuration.setupCode + "\n")
        if leadsWithSetupCode {
            try reveal(disclosure, in: screen)
            disclosure.tap()
        }
        let server = app.textFields["phone.settings.server-url"].firstMatch
        try reveal(server, in: screen)
        let exactURL = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", configuration.baseURL.absoluteString), object: server)
        guard XCTWaiter.wait(for: [exactURL], timeout: 5) == .completed else {
            throw AcceptanceFailure.setupCodeDidNotFillExpectedServer
        }
        let save = button("phone.settings.save")
        try reveal(save, in: screen)
        save.tap()
        guard element("phone.shell.overlay").waitForNonExistence(timeout: 5), !screen.isHittable else {
            throw AcceptanceFailure.connectionProfileDidNotSave
        }
        isConfiguringConnection = false
    }

    private func reveal(_ control: XCUIElement, in form: XCUIElement, scrollUp: Bool = true) throws {
        for _ in 0..<10 where !control.exists || !control.isHittable {
            let start = form.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: scrollUp ? 0.80 : 0.45))
            let end = form.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: scrollUp ? 0.45 : 0.80))
            start.press(forDuration: 0.1, thenDragTo: end)
        }
        guard control.exists && control.isHittable else {
            throw AcceptanceFailure.requiredConnectionControlUnavailable
        }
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

    private func record(_ name: String, _ tile: XCUIElement) {
        let reading = XCTAttachment(string: "\(tile.label): \(tile.value as? String ?? "")")
        reading.name = name
        reading.lifetime = .keepAlways
        add(reading)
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
        case setupCodeDidNotFillExpectedServer
        case connectionProfileDidNotSave
        case requestRejected
    }
}
