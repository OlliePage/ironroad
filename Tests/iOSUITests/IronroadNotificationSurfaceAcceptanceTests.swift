import Foundation
import XCTest

/// Native SpringBoard presentation from a locally injected notification. The
/// external runner owns a disposable QA Simulator and HTTPS injection bridge.
/// This test proves system UI and native routing, never APNs transport.
@MainActor
final class IronroadNotificationSurfaceAcceptanceTests: XCTestCase {
    func testSeparateSkillBannersExpandParchmentAndOpenApp() async throws {
        let environment = ProcessInfo.processInfo.environment
        let prefix = "IRONROAD_NOTIFICATION_ACCEPTANCE_"
        guard let address = environment[prefix + "URL"] else {
            throw XCTSkip("Run tools/qa/check_notification_surfaces.py on a dedicated QA Simulator.")
        }
        let url = try XCTUnwrap(URL(string: address))
        XCTAssertEqual(url.scheme, "https")
        XCTAssertEqual(url.host, "localhost")
        let title = try XCTUnwrap(environment[prefix + "TITLE"])
        let bodies = try [0, 1].map { index in
            try XCTUnwrap(environment[prefix + "BODY_" + String(index)])
        }
        XCTAssertNotEqual(bodies[0], bodies[1])
        let token = try XCTUnwrap(environment[prefix + "TOKEN"])
        continueAfterFailure = false

        let app = XCUIApplication()
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.launchArguments = ["--ironroad-demo-skills"]
        app.launch()
        defer { app.terminate() }
        let settings = app.buttons["phone.navigation.settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let form = app.descendants(matching: .any)["phone.settings.screen"].firstMatch
        XCTAssertTrue(form.waitForExistence(timeout: 10))
        // Notifications has a page of its own since the overview of 13 September.
        let page = app.buttons["phone.settings.notifications"].firstMatch
        for _ in 0..<8 where !page.isHittable { form.swipeUp() }
        page.tap()
        let enable = app.buttons["phone.settings.notifications.enable"].firstMatch
        XCTAssertTrue(enable.waitForExistence(timeout: 10),
                      "Use a fresh dedicated app installation with undecided notification permission.")
        enable.tap()
        let allow = system.buttons["Allow"].firstMatch
        XCTAssertTrue(allow.waitForExistence(timeout: 10))
        allow.tap()
        XCTAssertTrue(enable.waitForNonExistence(timeout: 5))
        app.buttons["phone.navigation.home"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["phone.home.screen"].firstMatch.waitForExistence(timeout: 10))

        for (index, body) in bodies.enumerated() {
            XCUIDevice.shared.press(.home)
            guard app.wait(for: .runningBackground, timeout: 5)
                || app.wait(for: .runningBackgroundSuspended, timeout: 5) else {
                XCTFail("Ironroad must leave the foreground before injecting a system notification.")
                return
            }
            var request = URLRequest(url: url.appendingPathComponent("deliver/" + String(index)))
            request.httpMethod = "POST"
            request.setValue(token, forHTTPHeaderField: "Authorization")
            request.timeoutInterval = 15
            let (_, response) = try await URLSession.shared.data(for: request)
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)

            // iOS gives the app's service extension up to 30 seconds with the
            // notice before it shows a banner, and a busy Mac needs some of them.
            let alert = system.staticTexts[body].firstMatch
            guard alert.waitForExistence(timeout: 40) else {
                capture(system, name: "Missing native skill " + String(index + 1) + " banner")
                XCTFail("The system must display this skill's final-level alert while Ironroad is backgrounded.")
                return
            }
            XCTAssertTrue(system.staticTexts[title].firstMatch.exists)
            capture(system, name: "Native skill " + String(index + 1) + " congratulations banner")
            alert.press(forDuration: 1.2)
            // The parchment's name reaches each of its parts, the icon first,
            // so ask for the part that says the sentence.
            let content = system.descendants(matching: .any)
                .matching(identifier: "notification.level-up.content")
                .matching(NSPredicate(format: "label CONTAINS %@", body)).firstMatch
            guard content.waitForExistence(timeout: 20) else {
                capture(system, name: "Missing native skill " + String(index + 1) + " extension")
                XCTFail("The installed notification content extension must show this skill's final-level sentence.")
                return
            }
            capture(system, name: "Expanded native skill " + String(index + 1) + " congratulations")

            XCTAssertFalse(system.buttons["Continue"].exists)
            XCTAssertFalse(system.buttons["Skip"].exists)
            // The extension's text is deliberately noninteractive. Its AX
            // element cannot synthesize a tap; touch the visible card at its
            // actual screen position and let the system handle the default.
            guard !content.frame.isEmpty, system.frame.contains(content.frame) else {
                XCTFail("The native parchment must be visible inside the screen.")
                return
            }
            content.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            guard app.wait(for: .runningForeground, timeout: 10) else {
                capture(system, name: "Native skill " + String(index + 1) + " tap did not open Ironroad")
                XCTFail("The system's default notification tap must open Ironroad.")
                return
            }
            let detail = app.descendants(matching: .any)["phone.outcome.detail"].firstMatch
            XCTAssertTrue(detail.waitForExistence(timeout: 20))
            XCTAssertTrue(detail.staticTexts[body].firstMatch.waitForExistence(timeout: 10),
                          "Each tap must open this skill's preview, even when both notices share one workout.")
            if index > 0 {
                XCTAssertFalse(detail.staticTexts[bodies[index - 1]].firstMatch.exists,
                               "The preceding skill's preview must not remain after a distinct notification tap.")
            }
            XCTAssertTrue(app.staticTexts["Connect to view the full result"].firstMatch.exists,
                          "A notification preview cannot substitute for the missing canonical connection.")
            XCTAssertFalse(app.descendants(matching: .any)["phone.outcome.level-up.dialog"].firstMatch.exists)
            capture(app, name: "Native skill " + String(index + 1) + " tap opened truthful app fallback")
        }
    }

    private func capture(_ application: XCUIApplication, name: String) {
        let capture = XCTAttachment(screenshot: application.screenshot())
        capture.name = name
        capture.lifetime = .keepAlways
        add(capture)
        let hierarchy = XCTAttachment(string: application.debugDescription)
        hierarchy.name = name + " hierarchy"
        hierarchy.lifetime = .keepAlways
        add(hierarchy)
    }
}
