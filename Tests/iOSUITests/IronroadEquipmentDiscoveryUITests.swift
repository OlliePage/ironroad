import XCTest

@MainActor
final class IronroadEquipmentDiscoveryUITests: XCTestCase {
    func testIndividualRewardsRemainAvailableWithoutFindsCatalogue() {
        let names = ["Woodcutter's Axe", "Leather Hood", "Plate Cuirass",
                     "Wayfarer's Boots", "Wayfarer's Shield", "Road Amulet"]
        for (index, name) in names.enumerated() {
            let app = XCUIApplication()
            app.launchArguments = ["--ironroad-equipment-discovery-proof"]
            app.launchEnvironment["IRONROAD_FIND_ID"] = String(format: "evt_%032x", index + 1)
            app.launch()
            XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 15), name)
            XCTAssertFalse(app.buttons["All finds"].exists)
            XCTAssertFalse(app.staticTexts["Saved finds"].exists)
            XCTAssertTrue(app.buttons["equipment.discovery.equip"].exists)
            XCTAssertTrue(app.buttons["equipment.discovery.keep"].exists)
            if index == 0 {
                XCTAssertTrue(app.staticTexts["Chop: 9 power"].exists)
                app.buttons["equipment.discovery.equip"].tap()
                XCTAssertTrue(app.staticTexts["Equipped · 1 in inventory"].waitForExistence(timeout: 5))
            } else {
                app.buttons["equipment.discovery.keep"].tap()
            }
            XCTAssertTrue(app.staticTexts["Reward recorded"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["equipment.discovery.keep"].exists)
            let capture = XCTAttachment(screenshot: app.screenshot())
            capture.name = "Individual reward — \(name)"
            capture.lifetime = .keepAlways
            add(capture)
            app.terminate()
        }
    }
}
