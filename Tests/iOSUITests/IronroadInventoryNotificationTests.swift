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
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Slot ' AND label CONTAINS 'Kinetics' AND NOT label CONTAINS 'artwork sample'" )).firstMatch
    }

    func testDragPersistsThroughRelaunchAndPouchStageChange() {
        var app = app()
        defer { app.terminate() }
        XCTAssertTrue(coins(in: app).waitForExistence(timeout: 10))
        let destination = slot(15, in: app)
        XCTAssertTrue(destination.exists)
        if !destination.label.contains("Kinetics") {
            coins(in: app).press(forDuration: 0.01, thenDragTo: destination)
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

    func testImmediateFingerDragMovesVerticallySwapsAndCancelsOutsideGrid() {
        let app = app()
        defer { app.terminate() }
        XCTAssertTrue(coins(in: app).waitForExistence(timeout: 10))
        let frame = slot(0, in: app).frame.union(slot(27, in: app).frame)
        if !slot(0, in: app).label.contains("8 Kinetics") || slot(0, in: app).label.contains("artwork sample") {
            coins(in: app).press(forDuration: 0.01, thenDragTo: slot(0, in: app))
        }
        slot(0, in: app).press(forDuration: 0.01, thenDragTo: slot(4, in: app))
        XCTAssertTrue(slot(4, in: app).label.contains("8 Kinetics"), app.debugDescription)
        XCTAssertFalse(slot(4, in: app).label.contains("artwork sample"))
        XCTAssertEqual(slot(0, in: app).frame.union(slot(27, in: app).frame), frame,
                       "A vertical item drag must not scroll or pull the panel down")

        let samples = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Slot ' AND label CONTAINS 'artwork sample'"))
        XCTAssertEqual(samples.count, 0)
        let realStacks = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Slot ' AND label CONTAINS 'Kinetics'"))
        XCTAssertEqual(realStacks.count, 1, "Only the real currency stack occupies a slot")
        let weapon = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Slot ' AND label CONTAINS 'Barbell'" )).firstMatch
        XCTAssertTrue(weapon.exists)
        let weaponSlot = weapon.identifier
        weapon.press(forDuration: 0.01, thenDragTo: slot(4, in: app))
        XCTAssertTrue(slot(4, in: app).label.contains("Barbell"))
        let movedCoins = app.descendants(matching: .any).matching(identifier: weaponSlot).firstMatch
        XCTAssertTrue(movedCoins.label.contains("8 Kinetics"))

        movedCoins.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.01, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)))
        XCTAssertTrue(movedCoins.label.contains("8 Kinetics"))
        XCTAssertFalse(movedCoins.label.contains("artwork sample"))
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "Inventory — real coins swap with owned equipment"; capture.lifetime = .keepAlways; add(capture)
    }

    func testItemMenuRemainsAvailableInInventoryOnlyGrid() {
        let app = app()
        defer { app.terminate() }
        let weapon = app.descendants(matching: .any).matching(
            NSPredicate(format: "label BEGINSWITH 'Slot ' AND label CONTAINS 'Barbell'")
        ).firstMatch
        XCTAssertTrue(weapon.waitForExistence(timeout: 10))
        weapon.tap()
        for action in ["equip", "drop", "examine", "cancel"] {
            XCTAssertTrue(app.buttons["phone.inventory.menu.\(action)"].isHittable)
        }
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "Inventory — item actions after collection relocation"
        capture.lifetime = .keepAlways
        add(capture)
        app.buttons["phone.inventory.menu.cancel"].tap()
        XCTAssertTrue(app.buttons["phone.inventory.menu.cancel"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(weapon.isHittable)
    }

    func testZeroBalanceLeavesNoFakeCurrencySlots() {
        let app = app(balance: 0, equipped: true)
        defer { app.terminate() }
        XCTAssertTrue(slot(27, in: app).waitForExistence(timeout: 10))
        XCTAssertFalse(coins(in: app).exists)
        let samples = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'artwork sample'"))
        XCTAssertEqual(samples.count, 0)
        XCTAssertTrue(app.staticTexts["0 OF 28 SLOTS USED"].exists)
    }

    func testReturningToSkillsTabOpensOverviewAfterVisitingAnotherTab() {
        let app = app()
        defer { app.terminate() }
        XCTAssertTrue(coins(in: app).waitForExistence(timeout: 10))
        app.buttons["phone.navigation.skills"].tap()
        let chest = app.buttons["phone.skills.chest"]
        XCTAssertTrue(chest.waitForExistence(timeout: 5))
        chest.tap()
        let detail = app.descendants(matching: .any).matching(identifier: "phone.skill.chest.detail").firstMatch
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        app.buttons["phone.navigation.inventory"].tap()
        XCTAssertTrue(coins(in: app).waitForExistence(timeout: 5))
        app.buttons["phone.navigation.skills"].tap()
        XCTAssertTrue(chest.waitForExistence(timeout: 5))
        XCTAssertTrue(chest.isHittable)
        XCTAssertFalse(detail.exists)
        // Repeatedly closing and reopening Skills also starts at the overview.
        chest.tap()
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        app.buttons["phone.navigation.skills"].tap()
        app.buttons["phone.navigation.skills"].tap()
        XCTAssertTrue(chest.waitForExistence(timeout: 5))
        XCTAssertTrue(chest.isHittable)
        XCTAssertFalse(detail.exists)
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
