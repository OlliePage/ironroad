import Foundation
import XCTest

/// The production shell and server reads against a disposable loopback QA
/// database. This does not use an app fake-data route or a real account.
@MainActor
final class IronroadSkillHistoryAcceptanceTests: XCTestCase {
    private var app: XCUIApplication!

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
        openSkill("chest")
        let graph = element("phone.skill.training-history")
        XCTAssertTrue(graph.waitForExistence(timeout: 15))
        let total = element("phone.skill.training-week-total")
        let label = element("phone.skill.training-week-label")
        reveal(total)
        waitForDigits("1320", in: total)
        let initialWeek = label.label
        capture("trained")

        let first = app.buttons["phone.skill.training-week.\(weeks[0])"]
        reveal(first)
        first.tap()
        waitForDigits("110", in: total)
        XCTAssertNotEqual(label.label, initialWeek)
        capture("week-tap-first")
        app.buttons["phone.skill.training-week.\(weeks[5])"].tap()
        waitForDigits("0", in: total)
        capture("week-tap-zero")
        app.buttons["phone.skill.training-week.\(weeks[11])"].tap()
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

    private func connect(_ code: String) throws {
        let settings = app.buttons["phone.navigation.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let connection = app.buttons["phone.settings.connection"]
        reveal(connection)
        connection.tap()
        let field = app.textFields["phone.settings.setup-code"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(code + "\n")
        XCTAssertTrue(element("phone.home.screen").waitForExistence(timeout: 15))
    }

    private func openSkill(_ name: String) {
        let tile = app.buttons["phone.skills.\(name)"]
        let back = app.buttons["phone.panel.back"]
        if element("phone.skill.training-history").isHittable && back.isHittable { back.tap() }
        if !tile.isHittable {
            let tab = app.buttons["phone.navigation.skills"]
            XCTAssertTrue(tab.waitForExistence(timeout: 10))
            tab.tap()
        }
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        XCTAssertTrue(tile.isHittable)
        tile.tap()
        XCTAssertTrue(element("phone.skill.\(name).detail").waitForExistence(timeout: 10))
    }

    private func setPause(_ enabled: Bool) {
        app.buttons["phone.navigation.settings"].tap()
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
        for _ in 0..<8 {
            if value.exists && value.isHittable && app.frame.insetBy(dx: 8, dy: 55).contains(value.frame) { return }
            let scroll = app.scrollViews.firstMatch
            if !scroll.exists { break }
            scroll.swipeUp()
        }
        XCTAssertTrue(value.exists)
        XCTAssertTrue(value.isHittable)
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "skill-history-qa-shell-\(name)"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
