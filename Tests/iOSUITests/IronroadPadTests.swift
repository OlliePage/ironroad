import XCTest

/// The app on an iPad: the rail, a page beside it, and what stays open when the
/// iPad is turned. `scripts/app_check.py --full` runs these on an iPad.
@MainActor
final class IronroadPadTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "These need an iPad")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    override func tearDownWithError() throws {
        guard let app else { return }
        if (testRun?.totalFailureCount ?? 0) > 0 {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "Failed interaction"; shot.lifetime = .keepAlways; add(shot)
        }
        app.terminate()
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(_ arguments: String...) {
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-world"] + arguments
        app.launch()
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func tab(_ name: String) -> XCUIElement { app.buttons["phone.navigation.\(name)"] }

    private func turn(_ orientation: UIDeviceOrientation) {
        XCUIDevice.shared.orientation = orientation
        let wide = orientation.isLandscape
        let turned = XCTNSPredicateExpectation(predicate: NSPredicate { app, _ in
            MainActor.assumeIsolated {
                guard let frame = (app as? XCUIApplication)?.frame else { return false }
                return (frame.width > frame.height) == wide
            }
        }, object: app)
        XCTAssertEqual(XCTWaiter().wait(for: [turned], timeout: 15), .completed, "The app did not turn with the iPad")
    }

    func testTheTabsStandInOneColumnBesideTheirPageHoweverTheIPadIsHeld() {
        launch("--ironroad-demo-skills")
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            turn(orientation)
            let rail = element("phone.navigation.rail")
            XCTAssertTrue(rail.waitForExistence(timeout: 20))
            let page = element("phone.shell.overlay")
            XCTAssertTrue(page.waitForExistence(timeout: 10))
            XCTAssertEqual(rail.frame.minX, app.frame.minX, accuracy: 1)
            XCTAssertGreaterThanOrEqual(page.frame.minX, rail.frame.maxX - 1)
            // The page has the width, not an iPhone's worth of it.
            XCTAssertGreaterThan(page.frame.width, app.frame.width * 0.8)
            let tabs = ["map", "home", "inventory", "skills", "adventure-log", "settings"].map(tab)
            for button in tabs {
                XCTAssertTrue(button.isHittable)
                XCTAssertEqual(button.frame.midX, rail.frame.midX, accuracy: 2)
            }
            XCTAssertTrue(zip(tabs, tabs.dropFirst()).allSatisfy { $0.frame.minY != $1.frame.minY })
        }
    }

    func testEveryTabOpensItsPageAndTheMapClosesIt() {
        launch("--ironroad-demo-skills")
        XCTAssertTrue(element("phone.skills.screen").waitForExistence(timeout: 20))
        for (name, screen) in [("home", "phone.home.screen"), ("adventure-log", "phone.adventure-log.screen"),
                               ("settings", "phone.settings.screen"), ("skills", "phone.skills.screen")] {
            tab(name).tap()
            XCTAssertTrue(element(screen).waitForExistence(timeout: 10), screen)
        }
        tab("skills").tap()
        XCTAssertTrue(element("phone.shell.overlay").waitForNonExistence(timeout: 10))
        XCTAssertTrue(element("phone.map.screen").exists)
    }

    func testAKeyboardOpensTheTabs() {
        launch("--ironroad-demo-skills")
        XCTAssertTrue(element("phone.skills.screen").waitForExistence(timeout: 20))
        app.typeKey(",", modifierFlags: .command)
        XCTAssertTrue(element("phone.settings.screen").waitForExistence(timeout: 10))
        app.typeKey("7", modifierFlags: .command) // the seventh tab down the rail
        XCTAssertTrue(element("phone.home.screen").waitForExistence(timeout: 10))
    }
}
