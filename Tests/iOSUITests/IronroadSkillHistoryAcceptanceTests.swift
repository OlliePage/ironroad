import Foundation
import XCTest

/// The production shell and server reads against a disposable loopback QA
/// database. This does not use an app fake-data route or a real account.
@MainActor
final class IronroadSkillHistoryAcceptanceTests: XCTestCase {
    private var app: XCUIApplication!
    private var location = "home"

    func testWeeklyTapAndFourStandingStatesThroughTheRealSkillPage() throws {
        let env = ProcessInfo.processInfo.environment
        guard let raw = env["IRONROAD_HISTORY_ACCEPTANCE_URL"],
              let code = env["IRONROAD_HISTORY_ACCEPTANCE_SETUP_CODE"],
              let rawWeeks = env["IRONROAD_HISTORY_ACCEPTANCE_WEEKS"] else {
            throw XCTSkip("Requires the task-owned loopback skill-history fixture.")
        }
        let url = try XCTUnwrap(URL(string: raw))
        XCTAssertEqual(url.scheme, "https")
        XCTAssertTrue(["localhost", "127.0.0.1", "::1"].contains(url.host ?? ""))
        let weeks = try JSONDecoder().decode([Int].self, from: Data(rawWeeks.utf8))
        XCTAssertEqual(weeks.count, 12)
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-skills"]
        app.launch()
        defer { app.terminate() }
        try connect(code)
        // Setup uses the isolated launch. The normal lifecycle must own real
        // server refreshes for the actual standing states; the saved account
        // is this test's disposable loopback fixture only.
        app.terminate()
        app.launchArguments = ["--ironroad-demo-skills"]
        app.launch()
        location = "skills"
        openSkill("chest")
        let graph = element("phone.skill.training-history")
        XCTAssertTrue(graph.waitForExistence(timeout: 15))
        let total = element("phone.skill.training-week-total")
        let label = element("phone.skill.training-week-label")
        XCTAssertTrue(total.waitForExistence(timeout: 20), "Expected authoritative twelve-week server history")
        XCTAssertTrue(app.staticTexts["Safe"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["At peak"].exists)
        XCTAssertTrue(app.staticTexts["None"].exists)
        reveal(total)
        waitForDigits("1320", in: total)
        let initialWeek = label.label
        capture("trained")

        let first = app.buttons["phone.skill.training-week.\(weeks[0])"]
        reveal(first)
        tapVisible(first)
        waitForDigits("110", in: total)
        XCTAssertNotEqual(label.label, initialWeek)
        capture("week-tap-first")
        tapVisible(app.buttons["phone.skill.training-week.\(weeks[5])"])
        waitForDigits("0", in: total)
        capture("week-tap-zero")
        tapVisible(app.buttons["phone.skill.training-week.\(weeks[11])"])
        waitForDigits("1320", in: total)
        XCTAssertEqual(label.label, initialWeek)

        openSkill("endurance")
        XCTAssertTrue(app.staticTexts["Decaying"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Active"].exists)
        reveal(element("phone.skill.training-week-total"))
        capture("decaying")

        openSkill("prayer")
        XCTAssertTrue(app.staticTexts["No training yet"].waitForExistence(timeout: 15))
        waitForDigits("0", in: element("phone.skill.training-week-total"))
        capture("new")

        setPause(true)
        defer { setPause(false) }
        openSkill("chest")
        XCTAssertTrue(app.staticTexts["Paused"].waitForExistence(timeout: 15))
        reveal(element("phone.skill.training-week-total"))
        capture("paused")
    }

    /// Supplements the already captured weekly/trained/decaying/new proof
    /// without repeating those interactions when pause scrolling changes.
    func testPauseStateThroughSettingsAndRealSkillPage() throws {
        let env = ProcessInfo.processInfo.environment
        guard let raw = env["IRONROAD_HISTORY_ACCEPTANCE_URL"],
              let code = env["IRONROAD_HISTORY_ACCEPTANCE_SETUP_CODE"] else {
            throw XCTSkip("Requires the task-owned loopback skill-history fixture.")
        }
        let url = try XCTUnwrap(URL(string: raw))
        XCTAssertEqual(url.scheme, "https")
        XCTAssertTrue(["localhost", "127.0.0.1", "::1"].contains(url.host ?? ""))
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-skills"]
        app.launch()
        defer { app.terminate() }
        try connect(code)
        app.terminate()
        app.launchArguments = ["--ironroad-demo-skills"]
        app.launch()
        location = "skills"
        setPause(true)
        defer { setPause(false) }
        openSkill("chest")
        XCTAssertTrue(app.staticTexts["Paused"].waitForExistence(timeout: 15))
        let total = element("phone.skill.training-week-total")
        XCTAssertTrue(total.waitForExistence(timeout: 20))
        waitForDigits("1320", in: total)
        capture("paused")
    }

    private func connect(_ code: String) throws {
        let settings = app.buttons["phone.navigation.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let connection = app.buttons["phone.settings.connection"]
        reveal(connection)
        tapVisible(connection)
        let field = app.textFields["phone.settings.setup-code"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        tapVisible(field)
        field.typeText(code + "\n")
        // Keep existing simulator data. A different saved connection uses
        // Settings' normal version-bound replacement confirmation.
        let replacement = app.buttons["phone.settings.setup-code.confirm-replacement"]
        if replacement.waitForExistence(timeout: 3) {
            reveal(replacement)
            tapVisible(replacement)
        }
        let home = element("phone.home.screen")
        let connected = home.waitForExistence(timeout: 15)
        let message = element("phone.settings.setup-code.message")
        XCTAssertTrue(connected, message.exists ? message.label : "Setup did not return to Home")
    }

    private func openSkill(_ name: String) {
        if location == "detail" {
            tapVisible(app.buttons["phone.panel.back"])
            location = "skills"
        }
        if location != "skills" {
            let tab = app.buttons["phone.navigation.skills"]
            XCTAssertTrue(tab.waitForExistence(timeout: 10))
            tapVisible(tab)
        }
        let tile = app.buttons["phone.skills.\(name)"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        reveal(tile)
        tapVisible(tile)
        XCTAssertTrue(element("phone.skill.\(name).detail").waitForExistence(timeout: 10))
        location = "detail"
    }

    private func setPause(_ enabled: Bool) {
        tapVisible(app.buttons["phone.navigation.settings"])
        location = "settings"
        let toggle = app.switches["phone.settings.decay.toggle"]
        reveal(toggle)
        XCTAssertTrue(toggle.isEnabled)
        let target = enabled ? "1" : "0"
        if toggle.value as? String != target {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        }
        let saved = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@ AND isEnabled == true", target), object: toggle)
        XCTAssertEqual(XCTWaiter.wait(for: [saved], timeout: 15), .completed)
    }

    private func waitForDigits(_ expected: String, in value: XCUIElement) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            value.exists && value.label.filter(\.isNumber) == expected
        }, object: value)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed,
            "Expected exact weekly digits \(expected); received \(value.label)")
    }

    private func reveal(_ value: XCUIElement) {
        // Hidden destination scroll views remain in the shell hierarchy.
        // Scope scrolling to the control's ancestor; isHittable has known
        // false negatives here, so actual navigation/value changes prove taps.
        let scroll = app.scrollViews.containing(.any, identifier: value.identifier).firstMatch
        for _ in 0..<8 {
            var viewport = (scroll.exists ? scroll.frame : app.frame).intersection(app.frame).insetBy(dx: 8, dy: 24)
            let capsule = element("phone.resources.island")
            if capsule.exists, capsule.frame.minY > viewport.minY {
                viewport.size.height = max(0, min(viewport.maxY, capsule.frame.minY - 12) - viewport.minY)
            }
            let frame = value.frame
            if value.exists && frame.width > 0 && frame.height > 0
                && frame.minY >= viewport.minY && frame.maxY <= viewport.maxY
                && frame.midX >= viewport.minX && frame.midX <= viewport.maxX { return }
            if !scroll.exists { break }
            // Move only far enough to clear an edge. Full swipes overshoot
            // the pause row and can leave it underneath the floating rail.
            let movement = frame.maxY > viewport.maxY
                ? frame.maxY - viewport.maxY + 12 : frame.minY - viewport.minY - 12
            let limit = viewport.height * 0.45
            let delta = max(-limit, min(limit, movement > 0 ? max(20, movement) : min(-20, movement)))
            let start = app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: viewport.midX, dy: viewport.midY))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -delta)))
        }
        XCTFail("Control did not clear the actual shell viewport: \(value.identifier)")
    }

    private func tapVisible(_ control: XCUIElement) {
        XCTAssertTrue(control.exists)
        XCTAssertGreaterThan(control.frame.width, 0)
        XCTAssertGreaterThan(control.frame.height, 0)
        XCTAssertTrue(app.frame.contains(CGPoint(x: control.frame.midX, y: control.frame.midY)))
        control.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func capture(_ name: String) {
        // Include the entire graph above the actual floating capsule.
        reveal(app.staticTexts["This week"])
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "skill-history-qa-shell-\(name)"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
