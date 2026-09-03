import XCTest

@MainActor
final class IronroadUISmokeTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false

        app = XCUIApplication()
        // The smoke mode constructs an empty, isolated connection profile and
        // disables root networking, persistence, HealthKit and Energy outbox
        // work. The second argument only chooses the deterministic destination.
        app.launchArguments = [
            "--ironroad-ui-smoke",
            "--ironroad-demo-skills"
        ]
        app.launch()
    }

    override func tearDownWithError() throws {
        app.terminate()
        app = nil
    }

    func testPrimaryShellNavigation() {
        assertVisible("phone.skills.screen")

        open(
            navigation: "phone.navigation.home",
            screen: "phone.home.screen"
        )
        open(
            navigation: "phone.navigation.inventory",
            screen: "phone.inventory.screen"
        )
        open(
            navigation: "phone.navigation.worn-equipment",
            screen: "phone.equipment.screen"
        )
        open(
            navigation: "phone.navigation.adventure-log",
            screen: "phone.adventure-log.screen"
        )

        button("phone.navigation.settings").tap()
        assertVisible("phone.settings.screen")
        button("phone.settings.close").tap()

        XCTAssertTrue(
            element("phone.settings.screen").waitForNonExistence(timeout: 5),
            "Settings should dismiss through its explicit close control"
        )
        assertVisible("phone.adventure-log.screen")
    }

    func testMapIsTheBaseLayer() {
        // Launched with --ironroad-demo-skills, so an overlay is already open.
        assertVisible("phone.skills.screen")
        // The map is underneath it, not replaced by it.
        assertVisible("phone.map.screen")
    }

    func testNavigationButtonTogglesBackToTheMap() {
        assertVisible("phone.skills.screen")

        app.buttons["phone.navigation.skills"].tap()
        XCTAssertTrue(
            element("phone.map.screen").waitForExistence(timeout: 5),
            "The map should remain after dismissing the overlay"
        )
        XCTAssertTrue(
            element("phone.shell.overlay").waitForNonExistence(timeout: 5),
            "Tapping the open destination should dismiss its overlay"
        )
    }

    func testMapButtonDismissesAnyOpenOverlay() {
        app.buttons["phone.navigation.inventory"].tap()
        assertVisible("phone.inventory.screen")

        app.buttons["phone.navigation.map"].tap()
        XCTAssertTrue(
            element("phone.shell.overlay").waitForNonExistence(timeout: 5),
            "The map button should dismiss whatever is open"
        )
    }

    func testSwitchingBetweenOverlaysKeepsOneOpen() {
        app.buttons["phone.navigation.quests"].tap()
        assertVisible("phone.quests.screen")

        app.buttons["phone.navigation.inventory"].tap()
        assertVisible("phone.inventory.screen")
        XCTAssertTrue(
            element("phone.shell.overlay").exists,
            "Switching destinations should swap the overlay, not close it"
        )
    }

    func testAvatarIsPresentOnTheMap() {
        app.buttons["phone.navigation.map"].tap()
        assertLabel("phone.map.avatar", is: "You are here")
        assertLabel("phone.map.node.gate", is: "Waypoint, reached")
        assertLabel("phone.map.node.banner", is: "Waypoint, ahead")
        assertLabel("phone.map.node.hearth", is: "Campfire, ahead")
        assertLabel("phone.map.node.pedlar", is: "Merchant, ahead")
    }

    private func open(navigation: String, screen: String) {
        let navigationButton = button(navigation)
        XCTAssertTrue(
            navigationButton.waitForExistence(timeout: 5),
            "Missing shell navigation control \(navigation)"
        )
        navigationButton.tap()
        assertVisible(screen)
    }

    private func assertVisible(
        _ identifier: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(
            element(identifier).waitForExistence(timeout: 5),
            "Expected visible surface \(identifier)",
            file: file,
            line: line
        )
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(identifier: identifier)
            .firstMatch
    }

    private func assertLabel(
        _ identifier: String,
        is expectedLabel: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let labelledElement = element(identifier)
        XCTAssertTrue(
            labelledElement.waitForExistence(timeout: 5),
            "Expected labelled element \(identifier)",
            file: file,
            line: line
        )
        XCTAssertEqual(
            labelledElement.label,
            expectedLabel,
            file: file,
            line: line
        )
    }

    private func button(_ identifier: String) -> XCUIElement {
        app.buttons.matching(identifier: identifier).firstMatch
    }
}
