import XCTest

/// Full app renders, using isolated data and the production screen hierarchy.
/// Attachments are never cropped, repainted or assembled from mockup elements.
@MainActor
final class IronroadNativeReviewTests: XCTestCase {
    private var app: XCUIApplication!

    private func launch() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-inventory-review", "--ironroad-review-equipped"]
        app.launchEnvironment["IRONROAD_REVIEW_BALANCE"] = "8"
        app.launch()
    }
    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }
    private func open(_ destination: String, screen: String) {
        app.buttons["phone.navigation.\(destination)"].tap()
        XCTAssertTrue(element(screen).waitForExistence(timeout: 5), app.debugDescription)
    }
    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "native-review-\(name)"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testFullAppScreenTour() {
        launch()
        defer { app.terminate() }
        XCTAssertTrue(element("phone.world.closed-gate").waitForExistence(timeout: 10))
        capture("01-closed-world")
        XCTAssertFalse(app.buttons["phone.navigation.map"].isEnabled)
        let top = ["skills", "quests", "inventory", "worn-equipment", "wiki"].map { app.buttons["phone.navigation.\($0)"] }
        XCTAssertTrue(top.allSatisfy(\.isHittable))
        for pair in zip(top, top.dropFirst()) { XCTAssertLessThan(pair.0.frame.minX, pair.1.frame.minX) }

        open("home", screen: "phone.home.screen")
        capture("02-home")
        app.buttons["phone.home.fitness"].tap()
        XCTAssertTrue(element("phone.fitness.guide").waitForExistence(timeout: 5))
        capture("03-home-fitness-guide")
        app.buttons["phone.navigation.skills"].tap()
        XCTAssertTrue(app.buttons["phone.skills.chest"].waitForExistence(timeout: 5))
        XCTAssertFalse(element("phone.resources.island").exists)
        XCTAssertFalse(element("phone.fitness.guide").exists)
        XCTAssertTrue(app.buttons["phone.skills.prayer"].isHittable)
        let total = element("phone.skills.total-level")
        XCTAssertTrue(total.isHittable)
        XCTAssertEqual(total.frame.midX, element("phone.skills.grid").frame.midX, accuracy: 3)
        capture("04-skills")
        app.buttons["phone.skills.fitness"].tap()
        XCTAssertTrue(element("phone.fitness.guide").waitForExistence(timeout: 5))
        XCTAssertLessThan(element("phone.fitness.guide").frame.height, app.frame.height * 0.4)
        capture("05-dark-level-guide")
        app.buttons["phone.fitness.read-guide"].tap()
        XCTAssertTrue(element("phone.wiki.article.fitness").waitForExistence(timeout: 5))
        capture("06-wiki-fitness")
        element("phone.wiki.article.fitness").swipeUp()
        capture("07-wiki-fitness-requirements")
        // A visible, local back control returns to the permanent Wiki index.
        element("phone.wiki.article.fitness").swipeDown()
        app.buttons["phone.wiki.back"].tap()
        XCTAssertTrue(app.buttons["phone.wiki.topic.fitness"].waitForExistence(timeout: 5))
        capture("08-wiki-index")
        app.buttons["phone.wiki.topic.kinetics"].tap()
        XCTAssertTrue(element("phone.wiki.article.kinetics").waitForExistence(timeout: 5))
        capture("09-wiki-kinetics")

        open("quests", screen: "phone.quests.screen")
        capture("10-quests-retained")
        open("inventory", screen: "phone.inventory.screen")
        capture("11-inventory")
        open("worn-equipment", screen: "phone.equipment.screen")
        XCTAssertFalse(app.buttons["phone.resources.EquipmentWeapon"].exists)
        XCTAssertFalse(element("phone.fitness.guide").exists)
        for slot in ["head", "cape", "neck", "ammunition", "weapon", "body", "shield", "legs", "hands", "feet", "ring"] {
            XCTAssertTrue(element("phone.equipment.slot.\(slot)").exists)
        }
        capture("12-equipment")
        element("phone.equipment.screen").swipeUp()
        capture("13-equipment-bonuses")
        open("adventure-log", screen: "phone.adventure-log.screen")
        capture("14-adventure-log")
        app.buttons["phone.notifications.bell"].tap()
        XCTAssertTrue(app.buttons["phone.notifications.mark-all-read"].waitForExistence(timeout: 5))
        capture("15-notifications")
        app.buttons["phone.notifications.bell"].tap()
        open("settings", screen: "phone.settings.screen")
        capture("16-settings")
        element("phone.settings.screen").swipeUp()
        capture("17-settings-diagnostics")
        open("skills", screen: "phone.skills.screen")
        app.buttons["phone.skills.chest"].tap()
        XCTAssertTrue(element("phone.skill.chest.detail").waitForExistence(timeout: 5))
        capture("18-skill-detail")
        app.buttons["phone.navigation.inventory"].tap()
        app.buttons["phone.navigation.skills"].tap()
        XCTAssertTrue(app.buttons["phone.skills.chest"].waitForExistence(timeout: 5))
        XCTAssertFalse(element("phone.skill.chest.detail").exists)
    }

    func testCompactPhoneLayout() {
        launch()
        defer { app.terminate() }
        XCTAssertTrue(element("phone.world.closed-gate").waitForExistence(timeout: 10))
        open("skills", screen: "phone.skills.screen")
        XCTAssertTrue(app.buttons["phone.skills.prayer"].isHittable)
        XCTAssertTrue(element("phone.skills.total-level").isHittable)
        XCTAssertFalse(element("phone.resources.island").exists)
        capture("compact-01-skills")
        app.buttons["phone.skills.fitness"].tap()
        let guide = element("phone.fitness.guide")
        XCTAssertTrue(guide.waitForExistence(timeout: 5))
        XCTAssertTrue(app.frame.contains(guide.frame))
        capture("compact-02-guide")
        app.buttons["phone.fitness.read-guide"].tap()
        XCTAssertTrue(element("phone.wiki.article.fitness").waitForExistence(timeout: 5))
        capture("compact-03-wiki")
        open("worn-equipment", screen: "phone.equipment.screen")
        XCTAssertFalse(app.buttons["phone.resources.EquipmentWeapon"].exists)
        capture("compact-04-equipment")
    }
}
