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

    /// A slot's artwork carries `phone.inventory.slot.<n>.content.<what it holds>`.
    private func content(containing fragment: String, in app: XCUIApplication) -> XCUIElement {
        contents(containing: fragment, in: app).firstMatch
    }

    private func contents(containing fragment: String, in app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH 'phone.inventory.slot.' AND identifier CONTAINS '.content.' AND identifier CONTAINS %@", fragment))
    }

    private func coins(in app: XCUIApplication) -> XCUIElement {
        content(containing: ".content.kinetics", in: app)
    }

    private func contentID(at index: Int, in app: XCUIApplication) -> String {
        let held = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@", "phone.inventory.slot.\(index).content.")).firstMatch
        return held.exists ? held.identifier : "empty"
    }

    private func slotsUsed(in app: XCUIApplication) -> Int {
        let summary = app.staticTexts["phone.inventory.summary"].label
        XCTAssertTrue(summary.hasSuffix(" OF 28 SLOTS USED"), summary)
        return summary.split(separator: " ").first.flatMap { Int($0) } ?? -1
    }

    private func slotIndex(of element: XCUIElement) -> Int {
        Int(element.identifier.split(separator: ".")[3]) ?? -1
    }

    func testDragPersistsThroughRelaunchAndPouchStageChange() {
        var app = app()
        defer { app.terminate() }
        XCTAssertTrue(coins(in: app).waitForExistence(timeout: 10))
        let destination = slot(15, in: app)
        XCTAssertTrue(destination.exists)
        if !contentID(at: 15, in: app).contains("kinetics") {
            coins(in: app).press(forDuration: 0.01, thenDragTo: destination)
        }
        XCTAssertTrue(contentID(at: 15, in: app).hasSuffix("kinetics.8"), contentID(at: 15, in: app))
        app.terminate()
        app = self.app(balance: 60)
        XCTAssertTrue(slot(15, in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(contentID(at: 15, in: app).hasSuffix("kinetics.60"), contentID(at: 15, in: app))
        XCTAssertFalse(app.buttons["phone.notifications.bell"].exists)
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "Inventory — full pouch in player slot"; capture.lifetime = .keepAlways; add(capture)
    }

    func testImmediateFingerDragMovesVerticallySwapsAndCancelsOutsideGrid() {
        let app = app()
        defer { app.terminate() }
        XCTAssertTrue(coins(in: app).waitForExistence(timeout: 10))
        let frame = slot(0, in: app).frame.union(slot(27, in: app).frame)
        if !contentID(at: 0, in: app).hasSuffix("kinetics.8") {
            coins(in: app).press(forDuration: 0.01, thenDragTo: slot(0, in: app))
        }
        slot(0, in: app).press(forDuration: 0.01, thenDragTo: slot(4, in: app))
        XCTAssertTrue(contentID(at: 4, in: app).hasSuffix("kinetics.8"), app.debugDescription)
        XCTAssertEqual(slot(0, in: app).frame.union(slot(27, in: app).frame), frame,
                       "A vertical item drag must not scroll or pull the panel down")

        XCTAssertEqual(Set(contents(containing: ".content.kinetics", in: app).allElementsBoundByIndex.map(\.identifier)).count, 1,
                       "Only the real currency stack occupies a slot")
        let weapon = content(containing: "barbell", in: app)
        XCTAssertTrue(weapon.exists)
        let weaponSlot = slotIndex(of: weapon)
        weapon.press(forDuration: 0.01, thenDragTo: slot(4, in: app))
        XCTAssertTrue(contentID(at: 4, in: app).contains("barbell"))
        XCTAssertTrue(contentID(at: weaponSlot, in: app).hasSuffix("kinetics.8"))

        slot(weaponSlot, in: app).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.01, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)))
        XCTAssertTrue(contentID(at: weaponSlot, in: app).hasSuffix("kinetics.8"))
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "Inventory — real coins swap with owned equipment"; capture.lifetime = .keepAlways; add(capture)
    }

    func testItemMenuRemainsAvailableInInventoryOnlyGrid() {
        let app = app()
        defer { app.terminate() }
        let weapon = content(containing: "barbell", in: app)
        XCTAssertTrue(weapon.waitForExistence(timeout: 10))
        let weaponSlot = slotIndex(of: weapon)
        weapon.tap()
        for action in ["equip", "drop", "examine", "cancel"] {
            XCTAssertTrue(app.buttons["phone.inventory.menu.\(action)"].waitForExistence(timeout: 5), action)
        }
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "Inventory — item actions after collection relocation"
        capture.lifetime = .keepAlways
        add(capture)
        press("examine", in: app)
        XCTAssertTrue(app.descendants(matching: .any)["phone.equipment.weapon.panel"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["phone.panel.back"].tap()
        XCTAssertTrue(app.buttons["phone.panel.back"].waitForNonExistence(timeout: 10))
        weapon.tap()
        XCTAssertTrue(app.buttons["phone.inventory.menu.cancel"].waitForExistence(timeout: 5))
        press("cancel", in: app)
        XCTAssertTrue(app.buttons["phone.inventory.menu.cancel"].waitForNonExistence(timeout: 5))
        // Cancel hands the bag back: the item keeps its slot and the next tap
        // reaches it rather than a dismiss layer left behind.
        XCTAssertTrue(contentID(at: weaponSlot, in: app).contains("barbell"), contentID(at: weaponSlot, in: app))
        weapon.tap()
        XCTAssertTrue(app.buttons["phone.inventory.menu.equip"].waitForExistence(timeout: 5))
        press("drop", in: app)
        XCTAssertTrue(app.staticTexts["Drop the Ironbound Barbell?"].waitForExistence(timeout: 10))
    }

    /// Presses a row of the item's menu where it is drawn. `isHittable` cannot stand
    /// in for that: since 4 October it is often false here for what a touch reaches.
    private func press(_ action: String, in app: XCUIApplication) {
        app.buttons["phone.inventory.menu.\(action)"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

}
