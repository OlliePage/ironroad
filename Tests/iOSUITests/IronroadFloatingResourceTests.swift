import XCTest

@MainActor
final class IronroadFloatingResourceTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws { continueAfterFailure = false }
    override func tearDownWithError() throws { app?.terminate() }

    private func launch(connected: Bool = true, resetPosition: Bool = true) {
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-world"]
        if connected { app.launchArguments.append("--ironroad-demo-activity-receipts") }
        app.launch()
        XCTAssertTrue(element("phone.resources.island").waitForExistence(timeout: 15))
        if resetPosition {
            element("phone.resources.island").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo: element("phone.shell.resource-boundary")
                    .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1)))
        }
    }

    func testEveryTabKeepsFourFactsAndPanelHeight() {
        launch()
        for tab in ["map", "home", "skills", "adventure-log", "quests", "inventory", "worn-equipment", "wiki", "settings"] {
            app.buttons["phone.navigation.\(tab)"].tap()
            for icon in ["WatchHitPoints", "EquipmentWeapon", "RecoveryEnergyBoot", "KineticCoin"] {
                XCTAssertTrue(app.buttons["phone.resources.\(icon)"].isHittable, "\(tab) lost \(icon)")
            }
            let panel = element("phone.shell.overlay").frame
            let island = element("phone.resources.island").frame
            XCTAssertGreaterThan(panel.maxY, island.maxY - 16, "\(tab) still reserves the old bar row")
            if ["home", "skills", "worn-equipment"].contains(tab) { capture("PC5-\(tab)") }
        }
    }

    func testDraggingClampsToAllFourCornersAndRetainsPositionAcrossTabs() {
        launch()
        let well = element("phone.shell.resource-boundary").frame
        for corner in [CGVector(dx: 0.01, dy: 0.01), CGVector(dx: 0.99, dy: 0.01),
                       CGVector(dx: 0.01, dy: 0.99), CGVector(dx: 0.99, dy: 0.99)] {
            let island = element("phone.resources.island")
            let start = island.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let end = app.windows.firstMatch.coordinate(withNormalizedOffset: corner)
            start.press(forDuration: 0.1, thenDragTo: end)
            XCTAssertTrue(well.insetBy(dx: -1, dy: -1).contains(island.frame), "Pill left the stone frame: \(island.frame), \(well)")
            let dropped = island.frame
            app.buttons["phone.navigation.home"].tap()
            XCTAssertEqual(island.frame.minX, dropped.minX, accuracy: 1)
            XCTAssertEqual(island.frame.minY, dropped.minY, accuracy: 1)
            app.buttons["phone.navigation.skills"].tap()
        }
        movePillToTop()
        app.buttons["phone.navigation.home"].tap()
        capture("PC5-home-pill-top")
    }

    func testDroppedPositionSurvivesRelaunchAndResourceTapsKeepTheirRoutes() {
        launch(resetPosition: false)
        movePillToTop()
        let dropped = element("phone.resources.island").frame
        app.terminate()
        app.launch()
        XCTAssertTrue(element("phone.resources.island").waitForExistence(timeout: 15))
        XCTAssertEqual(element("phone.resources.island").frame.minX, dropped.minX, accuracy: 1)
        XCTAssertEqual(element("phone.resources.island").frame.minY, dropped.minY, accuracy: 1)
        app.buttons["phone.resources.WatchHitPoints"].tap()
        XCTAssertTrue(element("phone.home.screen").waitForExistence(timeout: 5))
        app.buttons["phone.resources.EquipmentWeapon"].tap()
        XCTAssertTrue(element("phone.fitness.guide").waitForExistence(timeout: 5))
        let well = element("phone.shell.resource-boundary").frame
        XCTAssertTrue(well.contains(element("phone.fitness.guide").frame))
        element("phone.shell.resource-boundary").coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.98)).tap()
        app.buttons["phone.resources.KineticCoin"].tap()
        XCTAssertTrue(element("phone.inventory.screen").waitForExistence(timeout: 5))
        app.buttons["phone.resources.RecoveryEnergyBoot"].tap()
        XCTAssertTrue(element("phone.home.screen").waitForExistence(timeout: 5))
    }

    func testDisconnectedPillOpensConnectionWithoutDashes() {
        launch(connected: false)
        capture("PC5-gate")
        let prompt = app.buttons["phone.resources.connect"]
        XCTAssertTrue(prompt.isHittable)
        XCTAssertTrue(prompt.label.contains("NOT CONNECTED"))
        XCTAssertFalse(prompt.label.contains("—"))
        prompt.tap()
        XCTAssertTrue(element("phone.settings.connection.screen").waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["phone.settings.setup-code"].isHittable)
    }

    func testKeyboardLeavesRailsAndPanelFixedAndFocusedFieldVisible() {
        launch(connected: false)
        app.buttons["phone.resources.connect"].tap()
        XCTAssertTrue(element("phone.settings.connection.screen").waitForExistence(timeout: 5))
        let top = app.buttons["phone.navigation.skills"].frame
        let bottom = app.buttons["phone.navigation.settings"].frame
        let panel = element("phone.shell.overlay").frame
        let field = app.textFields["phone.settings.setup-code"]
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["phone.navigation.skills"].frame, top)
        XCTAssertEqual(app.buttons["phone.navigation.settings"].frame, bottom)
        XCTAssertEqual(element("phone.shell.overlay").frame, panel)
        XCTAssertLessThanOrEqual(field.frame.maxY, app.keyboards.firstMatch.frame.minY)
        XCTAssertTrue(field.isHittable)
        capture("PC5-settings-keyboard")
    }

    func testLowerDeveloperFieldScrollsAboveTheKeyboard() {
        launch(connected: false)
        app.buttons["phone.resources.connect"].tap()
        let page = element("phone.settings.connection.screen")
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        movePillToTop()
        let developer = app.buttons["phone.settings.developer-disclosure"]
        reveal(developer, on: page)
        developer.tap()
        let field = app.textFields["phone.settings.server-url"]
        reveal(field, on: page)
        let topRail = app.buttons["phone.navigation.skills"].frame
        let bottomRail = app.buttons["phone.navigation.settings"].frame
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        let visible = NSPredicate { _, _ in
            field.frame.maxY <= self.app.keyboards.firstMatch.frame.minY && field.isHittable
        }
        expectation(for: visible, evaluatedWith: nil)
        waitForExpectations(timeout: 5)
        XCTAssertEqual(app.buttons["phone.navigation.skills"].frame, topRail)
        XCTAssertEqual(app.buttons["phone.navigation.settings"].frame, bottomRail)
        capture("PC5-settings-lower-field-keyboard")
    }

    func testRepeatedSettingsSwipesScrollWithoutClosingPanel() {
        launch()
        app.buttons["phone.navigation.settings"].tap()
        app.buttons["phone.settings.whats-new"].tap()
        let page = element("phone.settings.whats-new.screen")
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        for _ in 0..<5 {
            let start = page.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.8))
            let end = page.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.3))
            start.press(forDuration: 0.1, thenDragTo: end)
            XCTAssertTrue(element("phone.shell.overlay").exists)
        }
        for _ in 0..<5 { page.swipeUp(); XCTAssertTrue(element("phone.shell.overlay").exists) }
        capture("PC5-settings-after-swipes")
    }

    func testFinalHomeAndLogHeadingsCanScrollClearOfTheFadedEdge() {
        launch()
        movePillToTop()
        for (tab, heading) in [("adventure-log", "Morning walk"), ("home", "LATEST WORKOUT")] {
            app.buttons["phone.navigation.\(tab)"].tap()
            let panel = element("phone.shell.overlay")
            for _ in 0..<6 {
                panel.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.8)).press(forDuration: 0.1,
                    thenDragTo: panel.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.3)))
            }
            let text = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", heading)).firstMatch
            XCTAssertTrue(text.exists && text.isHittable, "\(heading) must remain reachable at the end of \(tab)")
            XCTAssertLessThanOrEqual(text.frame.maxY, element("phone.shell.viewport-fade").frame.minY)
            XCTAssertTrue(panel.frame.contains(text.frame), "The final heading must be drawn whole")
            capture("PC5-\(tab)-final-heading")
        }
    }

    private func movePillToTop() {
        let island = element("phone.resources.island")
        island.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1,
            thenDragTo: element("phone.shell.resource-boundary").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)))
    }

    private func reveal(_ target: XCUIElement, on page: XCUIElement) {
        for _ in 0..<8 where !target.isHittable {
            page.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.8)).press(forDuration: 0.1,
                thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.45)))
        }
        XCTAssertTrue(target.isHittable)
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
