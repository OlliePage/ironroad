import XCTest

/// The run that measures the closed world, played short and from end to end. What it measures here is the Mac's, and
/// it has to say so itself. It needs no server.
@MainActor
final class IronroadWorldRunTests: XCTestCase {
    func testTheWorldRunPlaysAsksAndRefusesTheSimulator() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-world", "--ironroad-world-run", "--ironroad-world-run-short"]
        app.launch()
        defer { app.terminate() }

        func see(_ name: String, within seconds: TimeInterval = 20) -> XCUIElement {
            let found = app.descendants(matching: .any).matching(identifier: "phone.world-run.\(name)").firstMatch
            XCTAssertTrue(found.waitForExistence(timeout: seconds), name)
            return found
        }

        see("start").tap()
        _ = see("stop", within: 60)
        // A road, a fight and a road, then what only a person can do.
        see("battery", within: 120).tap()

        // The next question is the way back from the Home Screen, which has no button but this one.
        _ = see("ask-home")
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10) || app.state == .runningBackgroundSuspended)
        Thread.sleep(forTimeInterval: 6)
        app.activate()

        // Twenty seconds of road, then Low Power Mode, which a Simulator does not have.
        _ = see("ask-low-power", within: 60)
        see("leave-out").tap()

        XCTAssertEqual(see("answer", within: 30).label, "DOES NOT COUNT")
        let refused = app.staticTexts.matching(identifier: "phone.world-run.refusal").allElementsBoundByIndex.map(\.label)
        XCTAssertTrue(refused.contains { $0.contains("made in the Simulator (iP") }, refused.joined(separator: " "))
        XCTAssertTrue(see("send").isEnabled)
    }
}
