import XCTest

extension XCUIApplication {
    /// The pill stays where it was last dropped, for whichever test is next.
    @MainActor
    func putThePillAtItsUsualPlace() {
        let pill = descendants(matching: .any).matching(identifier: "phone.resources.island").firstMatch
        let edge = descendants(matching: .any).matching(identifier: "phone.shell.resource-boundary").firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 15))
        if abs(pill.frame.maxY - edge.frame.maxY) > 2 {
            pill.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1,
                thenDragTo: windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.99)))
        }
        XCTAssertEqual(pill.frame.maxY, edge.frame.maxY, accuracy: 2)
    }
}

@MainActor
final class IronroadFloatingResourceTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws { continueAfterFailure = false }
    override func tearDownWithError() throws {
        if (testRun?.failureCount ?? 0) > 0, let app {
            let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            screenshot.name = "Floating shell failure"; screenshot.lifetime = .keepAlways; add(screenshot)
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "Floating shell failure hierarchy"; tree.lifetime = .keepAlways; add(tree)
        }
        if app?.state == .runningForeground { app.putThePillAtItsUsualPlace() }
        app?.terminate()
    }

    private func launch(connected: Bool = true, resetPosition: Bool = true) {
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-world"]
        if connected { app.launchArguments.append("--ironroad-demo-activity-receipts") }
        app.launch()
        XCTAssertTrue(element("phone.resources.island").waitForExistence(timeout: 15))
        if resetPosition { movePillToBottom() }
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
            let before = island.frame
            let start = island.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let end = app.windows.firstMatch.coordinate(withNormalizedOffset: corner)
            start.press(forDuration: 0.1, thenDragTo: end)
            XCTAssertTrue(well.insetBy(dx: -1, dy: -1).contains(island.frame), "Pill left the stone frame: \(island.frame), \(well)")
            let dropped = island.frame
            XCTAssertGreaterThan(abs(dropped.midX - before.midX) + abs(dropped.midY - before.midY), 20,
                                 "The gesture must move the pill, not merely leave it inside the well")
            if corner.dx < 0.5 { XCTAssertEqual(dropped.minX, well.minX, accuracy: 2) }
            else { XCTAssertEqual(dropped.maxX, well.maxX, accuracy: 2) }
            if corner.dy < 0.5 { XCTAssertEqual(dropped.minY, well.minY, accuracy: 2) }
            else { XCTAssertEqual(dropped.maxY, well.maxY, accuracy: 2) }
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
        // `isHittable` is false here even though a tap opens the page, below.
        assertVisibleFrame(prompt, in: element("phone.shell.resource-boundary").frame.insetBy(dx: -1, dy: -1))
        XCTAssertTrue(prompt.label.contains("NOT CONNECTED"))
        XCTAssertFalse(prompt.label.contains("—"))
        prompt.tap()
        XCTAssertTrue(element("phone.settings.connection.screen").waitForExistence(timeout: 5))
        let field = app.textFields["phone.settings.setup-code"]
        assertVisibleFrame(field, in: element("phone.settings.connection.screen").frame)
        field.tap()
        field.typeText("EXAMPLE")
        waitForText(in: field) { $0 == "EXAMPLE" }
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
        field.typeText("EXAMPLE")
        waitForText(in: field) { $0 == "EXAMPLE" }
        XCTAssertEqual(app.buttons["phone.navigation.skills"].frame, top)
        XCTAssertEqual(app.buttons["phone.navigation.settings"].frame, bottom)
        XCTAssertEqual(element("phone.shell.overlay").frame, panel)
        XCTAssertLessThanOrEqual(field.frame.maxY, app.keyboards.firstMatch.frame.minY)
        assertVisibleFrame(field, in: element("phone.settings.connection.screen").frame)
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
        let beforeTyping = field.value as? String
        field.typeText("/test")
        // Typing must change the URL at the tapped insertion point.
        waitForText(in: field) { $0 != beforeTyping && $0.contains("/test") }
        let visible = NSPredicate { _, _ in
            field.frame.height > 0 && field.frame.maxY <= self.app.keyboards.firstMatch.frame.minY
        }
        expectation(for: visible, evaluatedWith: nil)
        waitForExpectations(timeout: 5)
        XCTAssertEqual(app.buttons["phone.navigation.skills"].frame, topRail)
        XCTAssertEqual(app.buttons["phone.navigation.settings"].frame, bottomRail)
        capture("PC5-settings-lower-field-keyboard")
    }

    func testBodyWeightKeepsItsFocusedFieldVisibleWithoutChangingRails() {
        launch(connected: false)
        app.buttons["phone.navigation.settings"].tap()
        app.buttons["phone.settings.body-mass"].tap()
        let page = element("phone.body-mass.screen")
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        let field = app.textFields["phone.body-mass.kilograms"]
        reveal(field, on: page)
        let topRail = app.buttons["phone.navigation.skills"].frame
        let bottomRail = app.buttons["phone.navigation.settings"].frame
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        field.typeText("82.4")
        waitForText(in: field) { $0 == "82.4" }
        let done = app.buttons["phone.body-mass.keyboard-done"]
        print("Body weight input=\(field.frame), Done toolbar=\(done.frame)")
        if done.exists {
            XCTAssertFalse(field.frame.intersects(done.frame), "The keyboard toolbar must not cover the typed weight")
        }
        let visible = NSPredicate { _, _ in
            field.frame.height > 0 && field.frame.maxY <= self.app.keyboards.firstMatch.frame.minY
        }
        expectation(for: visible, evaluatedWith: nil)
        waitForExpectations(timeout: 5)
        XCTAssertEqual(app.buttons["phone.navigation.skills"].frame, topRail)
        XCTAssertEqual(app.buttons["phone.navigation.settings"].frame, bottomRail)
        capture("PC5-body-weight-keyboard")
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
        // F49 of the 3 October audit. A swipe can also start on the lit tab, where a tap
        // closes the panel, or on the pill, where a tap opens another page.
        for id in ["phone.navigation.settings", "phone.resources.RecoveryEnergyBoot"] {
            let start = app.buttons[id].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -300)))
            XCTAssertTrue(element("phone.shell.overlay").exists && page.exists,
                          "An upward swipe from \(id) must leave the page open")
            XCTAssertFalse(element("phone.home.screen").exists, "A drag from \(id) is not a tap on it")
        }
        capture("PC5-settings-after-swipes")
    }

    func testFinalHomeAndLogHeadingsCanScrollClearOfTheFadedEdge() {
        launch()
        movePillToTop()
        for (tab, heading) in [("adventure-log", "Walking"), ("home", "LATEST WORKOUT")] {
            app.buttons["phone.navigation.\(tab)"].tap()
            let panel = element("phone.shell.overlay")
            for _ in 0..<6 {
                panel.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.8)).press(forDuration: 0.1,
                    thenDragTo: panel.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.3)))
            }
            let text = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", heading)).firstMatch
            XCTAssertTrue(text.exists && text.frame.height > 0, "\(heading) must remain reachable at the end of \(tab)")
            let scroller = tab == "adventure-log"
                ? app.collectionViews.containing(.staticText, identifier: heading).firstMatch
                : app.scrollViews.containing(.staticText, identifier: heading).firstMatch
            XCTAssertTrue(scroller.exists)
            reveal(text, on: scroller)
            let viewport = scroller.frame.intersection(panel.frame)
            XCTAssertLessThanOrEqual(text.frame.maxY, viewport.maxY - 20)
            XCTAssertTrue(viewport.contains(text.frame), "The final heading must be drawn whole")
            capture("PC5-\(tab)-final-heading")
        }
    }

    private func movePillToTop() {
        movePillToBottom()
        let island = element("phone.resources.island")
        let before = island.frame
        island.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1,
            thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01)))
        XCTAssertLessThan(island.frame.midY, before.midY - 100, "The pill must move from its bottom position")
        XCTAssertEqual(island.frame.minY, element("phone.shell.resource-boundary").frame.minY, accuracy: 2)
    }

    private func movePillToBottom() {
        let island = element("phone.resources.island")
        island.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1,
            thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.99)))
        XCTAssertEqual(island.frame.maxY, element("phone.shell.resource-boundary").frame.maxY, accuracy: 2)
    }

    private func reveal(_ target: XCUIElement, on page: XCUIElement) {
        let viewport = page.frame.insetBy(dx: 0, dy: 20)
        for _ in 0..<8 {
            if target.exists, !target.frame.isEmpty, viewport.contains(target.frame) { break }
            let up = !target.exists || target.frame.midY > viewport.midY
            page.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: up ? 0.8 : 0.45)).press(forDuration: 0.1,
                thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: up ? 0.45 : 0.8)))
        }
        assertVisibleFrame(target, in: viewport)
    }

    /// Keys arrive one at a time, so on a busy Mac the field can still be half full when first read.
    private func waitForText(in field: XCUIElement, file: StaticString = #filePath, line: UInt = #line,
                             _ isTyped: @escaping (String) -> Bool) {
        let typed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (field.value as? String).map(isTyped) == true
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [typed], timeout: 30), .completed,
                       "The field holds \(field.value ?? "nothing")", file: file, line: line)
    }

    private func assertVisibleFrame(_ target: XCUIElement, in viewport: CGRect) {
        XCTAssertTrue(target.exists)
        XCTAssertFalse(target.frame.isEmpty)
        XCTAssertTrue(viewport.contains(target.frame), "\(target.identifier) at \(target.frame) must fit inside \(viewport)")
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func capture(_ name: String) {
        if name.contains("keyboard") {
            let keyboard = app.keyboards.firstMatch
            let window = app.windows.firstMatch.frame
            let visible = NSPredicate { _, _ in
                keyboard.exists && keyboard.frame.height > 150
                    && window.insetBy(dx: -1, dy: -1).contains(keyboard.frame)
                    && keyboard.keys.count > 10
            }
            expectation(for: visible, evaluatedWith: nil)
            waitForExpectations(timeout: 5)
            print("Visible keyboard proof \(name): keyboard=\(keyboard.frame), window=\(window), keys=\(keyboard.keys.count)")
            XCTAssertGreaterThan(keyboard.frame.height, 150, "A focused field alone does not prove a visible software keyboard")
            XCTAssertTrue(window.intersects(keyboard.frame), "The software keyboard must occupy the tested window")
            XCTAssertGreaterThan(keyboard.keys.count, 10)
        }
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
