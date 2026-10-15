import XCTest

@MainActor
final class IronroadMixingCaptureTests: XCTestCase {
    private func content(_ item: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format:
            "identifier BEGINSWITH 'phone.inventory.slot.' AND identifier CONTAINS %@", ".content.bag:\(item)")).firstMatch
    }
    private func capture(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    func testApprovedMixingInteractionAndWiki() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-inventory-review", "--ironroad-demo-inventory", "--ironroad-mixing-review"]
        app.launch()
        defer { app.terminate() }
        let salts = content("creatine_salts", in: app)
        XCTAssertTrue(salts.waitForExistence(timeout: 10))
        salts.tap()
        let use = app.buttons["phone.inventory.menu.use"]
        XCTAssertTrue(use.waitForExistence(timeout: 3))
        capture("01-mixing-use-menu", app: app)
        app.buttons["phone.inventory.menu.examine"].tap()
        let detail = app.descendants(matching: .any).matching(identifier: "event.bag-item").firstMatch
        XCTAssertTrue(detail.waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Quantity: 1"].exists)
        app.buttons["Done"].tap()
        salts.tap()
        use.tap()
        XCTAssertTrue(app.staticTexts["phone.inventory.mix.selection"].waitForExistence(timeout: 3))
        capture("02-mixing-selection", app: app)
        app.buttons["phone.inventory.mix.cancel"].tap()
        XCTAssertFalse(app.staticTexts["phone.inventory.mix.selection"].exists)
        salts.tap()
        app.buttons["phone.inventory.menu.use"].tap()
        let whey = content("whey_shake", in: app)
        let originalSlot = whey.identifier.split(separator: ".")[3]
        whey.tap()
        let result = app.staticTexts["phone.inventory.mix.result"]
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        XCTAssertEqual(result.label, "You stir the salts into the whey shake.")
        let output = content("creatine_shake", in: app)
        XCTAssertTrue(output.exists)
        XCTAssertEqual(output.identifier.split(separator: ".")[3], originalSlot)
        XCTAssertFalse(content("creatine_salts", in: app).exists)
        XCTAssertFalse(content("whey_shake", in: app).exists)
        capture("03-mixing-result", app: app)
        let lump = content("whey_lump", in: app)
        lump.tap()
        app.buttons["phone.inventory.menu.use"].tap()
        lump.tap()
        XCTAssertEqual(result.label, "Nothing interesting happens.")
        XCTAssertTrue(output.exists && lump.exists)
        app.buttons["phone.navigation.wiki"].tap()
        app.buttons["phone.wiki.topic.equipment"].tap()
        let recipe = app.staticTexts["Creatine Salts + Whey Shake → Creatine Shake"]
        if !recipe.isHittable { app.swipeUp() }
        XCTAssertTrue(recipe.waitForExistence(timeout: 5))
        capture("04-mixing-wiki", app: app)
    }
}
