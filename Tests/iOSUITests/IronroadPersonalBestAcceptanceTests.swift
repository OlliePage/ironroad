import Foundation
import XCTest

/// Normal app/model reads from an externally seeded, disposable HTTPS QA server.
/// Runner variables: IRONROAD_BEST_ACCEPTANCE_{URL,SETUP_CODE,WORKOUT_ID}.
/// No fixture payload, network override, candidate image or award write in the app.
@MainActor
final class IronroadPersonalBestAcceptanceTests: XCTestCase {
    private var app: XCUIApplication?

    override func setUp() { continueAfterFailure = false }

    override func tearDown() { app?.terminate(); app = nil }

    func testNormalLogShowsCanonicalBestAndSurvivesColdReentry() async throws {
        let config = try Configuration(ProcessInfo.processInfo.environment)
        let page: Page = try await read("workouts", config)
        let row = try XCTUnwrap(page.workouts.first { $0.id == config.workoutID })
        let detail: Detail = try await read("workouts/" + config.workoutID, config)
        let best = try XCTUnwrap(detail.newBests?.only)
        let exercise = try XCTUnwrap(detail.exercises.first { $0.index == best.exerciseIndex })
        let source = try XCTUnwrap(exercise.sets.first { $0.index == best.setIndex })
        XCTAssertEqual(row.hasNewBest, true)
        XCTAssertEqual(detail.id, config.workoutID)
        XCTAssertEqual(row.title, detail.title)
        XCTAssertTrue(detail.detailsAvailable)
        XCTAssertNotEqual(detail.frozenOriginal, true)
        XCTAssertNotEqual(detail.sourceRemoved, true)
        XCTAssertEqual(best.ruleVersion, 1)
        XCTAssertEqual(best.provenance, "computedFromCompleteHistory")
        XCTAssertEqual(best.templateID, exercise.templateID)
        // A custom exercise's sets are never scored, and its best is a best all the same.
        XCTAssertNotEqual(source.type, "warmup")
        XCTAssertEqual(source.weightKilograms, best.weightKilograms)
        XCTAssertEqual(source.repetitions, best.repetitions)
        XCTAssertTrue([best.previousEstimatedOneRepMaxKilograms, best.estimatedOneRepMaxKilograms,
                       best.weightKilograms, best.repetitions, row.totalXP].allSatisfy { $0.isFinite && $0 > 0 })
        XCTAssertGreaterThan((best.estimatedOneRepMaxKilograms * 10).rounded(),
                             (best.previousEstimatedOneRepMaxKilograms * 10).rounded())
        // Fixture excludes Memory/activity credit: both real displayed totals must agree.
        XCTAssertTrue(row.bonusAttributions?.isEmpty != false && detail.bonusAttributions?.isEmpty != false)
        XCTAssertEqual(row.totalXP, detail.totalXP)
        guard row.totalXP.isFinite, row.totalXP > 0, row.totalXP < Double(Int.max),
              detail.activities?.isEmpty != false else { throw InputFailure.requiresNeutralFixture }
        let estimate = { (value: Double) in value.formatted(.number.precision(.fractionLength(0...1))) }
        let copy = "New best · \(estimate(best.previousEstimatedOneRepMaxKilograms)) → \(estimate(best.estimatedOneRepMaxKilograms)) kg estimated 1RM"
        let xp = Int(row.totalXP.rounded(.toNearestOrEven)).formatted(.number.locale(Locale(identifier: "en_GB")))

        let app = XCUIApplication(); self.app = app
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-home-first"]
        app.launch()
        let settings = app.buttons["phone.navigation.settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        tapVisible(settings, in: app)
        let connectionLink = app.buttons["phone.settings.connection"].firstMatch
        XCTAssertTrue(connectionLink.waitForExistence(timeout: 5))
        reveal(connectionLink, in: app); tapVisible(connectionLink, in: app)
        let connection = element("phone.settings.connection.screen", in: app)
        XCTAssertTrue(connection.waitForExistence(timeout: 5))
        let field = app.textFields["phone.settings.setup-code"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        reveal(field, in: app)
        // Private runner logs must redact typeText events. No connection screenshots/tree dumps.
        tapVisible(field, in: app); field.typeText(config.setupCode + "\n")
        // A shared QA phone may retain another local profile, even in smoke setup.
        let replacement = app.buttons["phone.settings.setup-code.confirm-replacement"].firstMatch
        if replacement.waitForExistence(timeout: 3) {
            reveal(replacement, in: app)
            tapVisible(replacement, in: app)
        }
        XCTAssertTrue(element("phone.home.screen", in: app).waitForExistence(timeout: 10))
        XCTAssertFalse(connection.isHittable)
        app.terminate()

        // Normal relaunch must load the saved Keychain profile.
        app.launchArguments = ["--ironroad-demo-log", "-AppleLanguages", "(en-GB)", "-AppleLocale", "en_GB"]
        app.launch()
        try showRow(row, xp: xp, in: app, capture: "Normal HTTPS Log list with approved rosette")
        tapVisible(app.buttons["phone.workout.row." + config.workoutID].firstMatch, in: app)
        // The page names the lift before any scrolling, and opens the set that made it.
        let named = app.buttons["phone.workout.new-best.\(best.exerciseIndex)"].firstMatch
        XCTAssertTrue(named.waitForExistence(timeout: 10))
        XCTAssertTrue(element("phone.shell.overlay", in: app).frame.contains(named.frame))
        XCTAssertTrue(named.label.contains(exercise.title), named.label)
        capture("Normal HTTPS Log detail names the best lift", in: app)
        tapVisible(named, in: app)
        reveal(element("phone.workout.set.\(best.setIndex).new-best", in: app), in: app)
        capture("Normal HTTPS exercise marks the set that made the best", in: app)
        tapVisible(app.buttons["phone.panel.back"].firstMatch, in: app)
        let evidence = app.staticTexts["phone.personal-best.evidence"].firstMatch
        reveal(evidence, in: app)
        XCTAssertTrue(evidence.waitForExistence(timeout: 10))
        XCTAssertEqual(evidence.label, copy)
        XCTAssertTrue(element("phone.personal-best.rosette", in: app).exists)
        capture("Normal HTTPS Log detail with canonical best estimate", in: app)

        app.terminate(); app.launch()
        try showRow(row, xp: xp, in: app, capture: "Normal HTTPS Log cold re-entry")
        let after: Detail = try await read("workouts/" + config.workoutID, config)
        XCTAssertEqual(after.totalXP, detail.totalXP, "Viewing a best must not award XP")
        XCTAssertEqual(after.newBests, detail.newBests)
    }

    private func showRow(_ row: Row, xp: String, in app: XCUIApplication, capture name: String) throws {
        let log = element("phone.adventure-log.screen", in: app)
        XCTAssertTrue(log.waitForExistence(timeout: 15))
        let link = app.buttons["phone.workout.row." + row.id].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        reveal(link, in: app)
        XCTAssertTrue(link.label.contains(row.title))
        // The comma in a figure is a picture, so its label reads without one.
        let figures = link.label.filter { !"\u{2060}\u{FFFC},".contains($0) }
        XCTAssertTrue(figures.contains(xp.filter { $0 != "," }), link.label)
        XCTAssertTrue(link.descendants(matching: .any)["phone.personal-best.rosette"].firstMatch.exists,
                      "The canonical list flag must produce the approved badge")
        capture(name, in: app)
    }
    private func reveal(_ target: XCUIElement, in app: XCUIApplication) {
        // Masked shell content has XCTest hit-test false negatives. Use the
        // proven normal-history viewport checks; actual navigation proves taps.
        for _ in 0..<8 {
            let scroll = target.exists ? app.scrollViews.containing(.any, identifier: target.identifier).firstMatch : nil
            let overlay = element("phone.shell.overlay", in: app)
            var frame = overlay.exists ? overlay.frame : app.frame
            frame.origin.y += 64; frame.size.height = max(0, frame.height - 64)
            var viewport = (scroll?.exists == true ? scroll!.frame : frame).intersection(app.frame).insetBy(dx: 8, dy: 24)
            let capsule = element("phone.resources.island", in: app)
            if capsule.exists, capsule.frame.minY > viewport.minY {
                viewport.size.height = max(0, min(viewport.maxY, capsule.frame.minY - 12) - viewport.minY)
            }
            if target.exists && !target.frame.isEmpty && viewport.contains(target.frame) { return }
            let movement = target.exists ? (target.frame.maxY > viewport.maxY
                ? target.frame.maxY - viewport.maxY + 12 : target.frame.minY - viewport.minY - 12) : 100
            let limit = viewport.height * 0.45
            let delta = max(-limit, min(limit, movement > 0 ? max(20, movement) : min(-20, movement)))
            let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: viewport.midX, dy: viewport.midY))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -delta)))
        }
        XCTFail("Control did not clear the visible shell viewport")
    }
    private func tapVisible(_ control: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(control.exists && !control.frame.isEmpty && app.frame.contains(control.frame))
        control.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }
    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }
    private func capture(_ name: String, in app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }
    private func read<T: Decodable>(_ path: String, _ config: Configuration) async throws -> T {
        var request = URLRequest(url: config.url.appendingPathComponent(path))
        request.setValue(config.readKey, forHTTPHeaderField: "Authorization")
        let session = URLSession(configuration: .ephemeral, delegate: RefuseRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.host == config.url.host, http.url?.port == config.url.port,
              http.url?.scheme == "https" else { throw InputFailure.localReadFailed }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private struct Configuration {
        let url: URL; let setupCode: String; let readKey: String; let workoutID: String
        init(_ env: [String: String]) throws {
            let prefix = "IRONROAD_BEST_ACCEPTANCE_"
            guard let rawURL = env[prefix + "URL"], let code = env[prefix + "SETUP_CODE"],
                  let id = env[prefix + "WORKOUT_ID"] else {
                throw XCTSkip("Requires an isolated loopback QA fixture and private runner configuration.")
            }
            guard let url = URL(string: rawURL), url.scheme == "https", url.port != nil,
                  ["localhost", "127.0.0.1", "::1", "[::1]"].contains(url.host ?? ""),
                  url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
                  ["", "/"].contains(url.path), code.hasPrefix("IRONROAD1."), code.count <= 8192,
                  !id.isEmpty, id.utf8.count <= 256,
                  id.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_")).contains($0) })
            else { throw InputFailure.requiresLocalConfiguration }
            var encoded = String(code.dropFirst("IRONROAD1.".count)).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            encoded += String(repeating: "=", count: (4 - encoded.count % 4) % 4)
            guard let data = Data(base64Encoded: encoded),
                  let payload = try? JSONDecoder().decode(Code.self, from: data), payload.v == 1,
                  URL(string: payload.u) == url, !payload.r.isEmpty,
                  payload.a?.isEmpty == false, payload.n?.isEmpty == false else {
                throw InputFailure.requiresLocalConfiguration
            }
            self.url = url; setupCode = code; readKey = payload.r; workoutID = id
        }
    }
    private struct Code: Decodable { let v: Int; let u: String; let r: String; let a: String?; let n: String? }
    private struct Page: Decodable { let workouts: [Row] }
    private struct Row: Decodable {
        let id: String; let title: String; let totalXP: Double; let hasNewBest: Bool?
        let bonusAttributions: [Attribution]?
    }
    private struct Attribution: Decodable { let xp: Double }
    private struct Detail: Decodable {
        let id: String; let title: String; let totalXP: Double; let detailsAvailable: Bool
        let frozenOriginal: Bool?; let sourceRemoved: Bool?; let newBests: [Best]?
        let exercises: [Exercise]; let bonusAttributions: [Attribution]?; let activities: [Activity]?
    }
    private struct Activity: Decodable {}
    private struct Best: Decodable, Equatable {
        let exerciseIndex: Int; let setIndex: Int; let templateID: String
        let weightKilograms: Double; let repetitions: Double
        let previousEstimatedOneRepMaxKilograms: Double; let estimatedOneRepMaxKilograms: Double
        let ruleVersion: Int; let provenance: String
    }
    private struct Exercise: Decodable { let index: Int; let title: String; let templateID: String?; let sets: [SetLine] }
    private struct SetLine: Decodable {
        let index: Int; let type: String; let weightKilograms: Double?; let repetitions: Double?
    }
    private enum InputFailure: Error { case requiresLocalConfiguration, localReadFailed, requiresNeutralFixture }
}

private final class RefuseRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
private extension Array {
    var only: Element? { count == 1 ? first : nil }
}
