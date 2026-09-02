import XCTest

@MainActor
final class FitnessXPUISmokeTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false

        app = XCUIApplication()
        // The smoke mode constructs an empty, isolated connection profile and
        // disables root networking, persistence, HealthKit and Energy outbox
        // work. The second argument only chooses the deterministic destination.
        app.launchArguments = [
            "--fitnessxp-ui-smoke",
            "--fitnessxp-demo-skills"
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

    private func button(_ identifier: String) -> XCUIElement {
        app.buttons.matching(identifier: identifier).firstMatch
    }
}
