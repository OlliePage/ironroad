import Foundation
import XCTest

/// The map across a wide iPad and the square in its corner, on a run that goes by itself (`WrittenRace`).
@MainActor
final class IronroadTrainMapTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws { continueAfterFailure = false }

    override func tearDownWithError() throws {
        guard let app else { return }
        if (testRun?.totalFailureCount ?? 0) > 0 {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "Failed interaction"; shot.lifetime = .keepAlways; add(shot)
        }
        app.terminate()
        XCUIDevice.shared.orientation = .portrait
    }

    private func photograph(_ name: String) {
        let shot = app.screenshot()
        if let folder = ProcessInfo.processInfo.environment["TRAIN_PHOTOS"] {
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent("map \(name).png"))
        }
        let kept = XCTAttachment(screenshot: shot)
        (kept.name, kept.lifetime) = (name, .keepAlways)
        add(kept)
    }

    private func element(_ identifier: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: identifier).firstMatch }

    private func see(_ identifier: String, line: UInt = #line) {
        XCTAssertTrue(element(identifier).waitForExistence(timeout: 20), identifier, line: line)
    }

    private func tap(_ identifier: String, line: UInt = #line) {
        let button = app.buttons[identifier]
        XCTAssertTrue(button.waitForExistence(timeout: 20), identifier, line: line)
        button.tap()
    }

    /// The map, the road in its place, and the figures, with one square for the way there and back. Held on the map, the ghost is made quicker.
    func testTheSquareSwapsTheRoadAndTheMap() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Only a wide iPad has the square")
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-train-state", "PadRunMap", "--ironroad-race-plays"]
        app.launch()

        let square = app.buttons["train.map.corner"], figures = app.buttons["train.run.show-figures"]
        XCTAssertTrue(square.waitForExistence(timeout: 30), "The map has no road in its corner")
        see("train.run.map")
        let places = [square.frame, figures.frame]
        XCTAssertLessThanOrEqual(element("train.run.map").frame.maxX, square.frame.minX)
        sleep(4)
        photograph("1 on the map")

        tap("train.run.pause")
        see("train.run.ghost-pace")
        let pace = element("train.run.ghost-pace").label
        tap("train.run.faster")
        XCTAssertNotEqual(element("train.run.ghost-pace").label, pace, "The ghost is no quicker")
        sleep(2)
        photograph("2 held on the map")
        tap("train.run.resume")

        square.tap()
        XCTAssertTrue(element("train.run.map").waitForNonExistence(timeout: 10), "The road did not come")
        XCTAssertEqual([square.frame, figures.frame], places, "The square or the switch moved")
        sleep(3)
        photograph("3 on the road")
        square.tap()
        see("train.run.map")
        XCTAssertEqual([square.frame, figures.frame], places, "The square or the switch moved")

        figures.tap()
        XCTAssertTrue(square.waitForNonExistence(timeout: 10), "The square stands over the figures")
        tap("train.view.map")
        see("train.run.map")
    }
}
