import XCTest

@MainActor
final class IronroadInventoryNotificationTests: XCTestCase {
    private func app(balance: Int = 8, equipped: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-inventory-review", "--ironroad-demo-inventory"]
        if equipped { app.launchArguments.append("--ironroad-review-equipped") }
        app.launchEnvironment["IRONROAD_REVIEW_BALANCE"] = String(balance)
        app.launch()
        return app
    }

    private func slot(_ index: Int, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "phone.inventory.slot.\(index)").firstMatch
    }

    private func coins(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Slot ' AND label CONTAINS 'Kinetics'" )).firstMatch
    }

    func testDragPersistsThroughRelaunchAndPouchStageChange() {
        var app = app()
        defer { app.terminate() }
        XCTAssertTrue(coins(in: app).waitForExistence(timeout: 10))
        let destination = slot(15, in: app)
        XCTAssertTrue(destination.exists)
        if !destination.label.contains("Kinetics") {
            coins(in: app).press(forDuration: 0.7, thenDragTo: destination)
        }
        XCTAssertTrue(destination.label.contains("8 Kinetics"), destination.label)
        app.terminate()
        app = self.app(balance: 60)
        XCTAssertTrue(slot(15, in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(slot(15, in: app).label.contains("60 Kinetics"))
        XCTAssertFalse(app.buttons["phone.notifications.bell"].exists)
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "Inventory — full pouch in player slot"; capture.lifetime = .keepAlways; add(capture)
    }

    func testEquippedWeaponIsAbsentAndBellOnlyLivesOnHomeAndLog() {
        let app = app(balance: 250, equipped: true)
        defer { app.terminate() }
        XCTAssertTrue(coins(in: app).waitForExistence(timeout: 10))
        let weapons = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Slot ' AND label CONTAINS 'Barbell'"))
        XCTAssertEqual(weapons.count, 0)
        XCTAssertFalse(app.buttons["phone.notifications.bell"].exists)
        app.buttons["phone.navigation.home"].tap()
        let bell = app.buttons["phone.notifications.bell"]
        XCTAssertTrue(bell.waitForExistence(timeout: 5))
        bell.tap()
        XCTAssertTrue(app.buttons["phone.notifications.mark-all-read"].waitForExistence(timeout: 5))
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "Notifications — top-right panel"; capture.lifetime = .keepAlways; add(capture)
        bell.tap()
        XCTAssertTrue(app.buttons["phone.notifications.mark-all-read"].waitForNonExistence(timeout: 5))
        app.buttons["phone.navigation.adventure-log"].tap()
        XCTAssertTrue(bell.waitForExistence(timeout: 5))
        app.buttons["phone.navigation.skills"].tap()
        XCTAssertTrue(bell.waitForNonExistence(timeout: 5))
        XCTAssertLessThan(app.buttons["phone.navigation.map"].frame.minX, app.buttons["phone.navigation.home"].frame.minX)
    }
}
