import XCTest

@MainActor
final class IronroadEquipmentDiscoveryUITests: XCTestCase {
    func testSixFindsRenderTheirNamesRarityAndBenefitsWithReduceMotion() {
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-equipment-discovery-proof",
                               "--ironroad-equipment-discovery-reduce-motion"]
        app.launch()
        defer { app.terminate() }
        let names = ["Woodcutter's Axe", "Leather Hood", "Plate Cuirass",
                     "Wayfarer's Boots", "Wayfarer's Shield", "Road Amulet"]
        XCTAssertTrue(app.staticTexts["Saved finds"].waitForExistence(timeout: 15))
        for (index, id) in ["wood_axe", "leather_hood", "plate_cuirass",
                            "wayfarer_boots", "wayfarer_shield", "road_amulet"].enumerated() {
            let row = app.buttons["equipment.discovery.row.\(id)"]
            XCTAssertTrue(row.exists, id)
            row.tap()
            XCTAssertTrue(app.staticTexts[names[index]].waitForExistence(timeout: 5), id)
            XCTAssertTrue(app.staticTexts["EQUIPMENT FOUND"].exists)
            XCTAssertTrue(app.buttons["equipment.discovery.equip"].exists)
            XCTAssertTrue(app.buttons["equipment.discovery.keep"].exists)
            if id == "wood_axe" {
                XCTAssertTrue(app.staticTexts["Chop: 9 power"].exists)
                XCTAssertTrue(app.staticTexts["Cleave: 11 power"].exists)
                app.buttons["equipment.discovery.equip"].tap()
                XCTAssertTrue(app.staticTexts["Saved in your finds"].waitForExistence(timeout: 5))
                XCTAssertTrue(app.staticTexts["Equipped · 1 in inventory"].exists)
            }
            if id == "leather_hood" {
                app.buttons["equipment.discovery.keep"].tap()
                XCTAssertTrue(app.staticTexts["Saved in your finds"].waitForExistence(timeout: 5))
                XCTAssertTrue(app.staticTexts["1 in inventory"].exists)
            }
            if id == "road_amulet" { XCTAssertTrue(app.staticTexts["+2 defence"].exists) }
            let capture = XCTAttachment(screenshot: app.screenshot())
            capture.name = "Equipment find \(index + 1) — \(names[index])"
            capture.lifetime = .keepAlways
            add(capture)
            app.buttons["All finds"].tap()
        }
        app.buttons["equipment.discovery.row.leather_hood"].tap()
        XCTAssertTrue(app.staticTexts["Saved in your finds"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["equipment.discovery.equip"].exists)
        XCTAssertFalse(app.buttons["equipment.discovery.keep"].exists)
        app.buttons["equipment.discovery.equip"].tap()
        XCTAssertTrue(app.staticTexts["Equipped · 1 in inventory"].waitForExistence(timeout: 5))
        app.buttons["All finds"].tap()
        app.buttons["equipment.discovery.row.wood_axe"].tap()
        XCTAssertTrue(app.staticTexts["Saved in your finds"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Equipped · 1 in inventory"].exists)
        XCTAssertFalse(app.buttons["equipment.discovery.equip"].exists)
        XCTAssertFalse(app.buttons["equipment.discovery.keep"].exists)
    }
}
