import XCTest

/// A run from the tile on TRAIN to the chest. It goes by itself, faster than
/// anybody runs, so a kilometre takes seconds (`RunProof`).
@MainActor
final class TrainRunTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws { continueAfterFailure = false }

    override func tearDownWithError() throws {
        guard let app else { return }
        if (testRun?.totalFailureCount ?? 0) > 0 { photograph("Failed interaction") }
        app.terminate()
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .portrait }
    }

    private func photograph(_ name: String) {
        let shot = app.screenshot()
        if let folder = ProcessInfo.processInfo.environment["TRAIN_PHOTOS"] {
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
        }
        let kept = XCTAttachment(screenshot: shot)
        (kept.name, kept.lifetime) = (name, .keepAlways)
        add(kept)
    }

    private func element(_ identifier: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: identifier).firstMatch }

    private func tap(_ identifier: String, line: UInt = #line) {
        let button = app.buttons[identifier]
        XCTAssertTrue(button.waitForExistence(timeout: 20), identifier, line: line)
        button.tap()
    }

    private func see(_ identifier: String, line: UInt = #line) {
        XCTAssertTrue(element(identifier).waitForExistence(timeout: 20), identifier, line: line)
    }

    private func openRun() {
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-train-fixture", "--ironroad-train-run", "90"]
        app.launch()
        if !element("train.page").waitForExistence(timeout: 20) { tap("phone.navigation.train") }
        photograph("01 Train")
        tap("train.run")
        see("train.run.setup")
    }

    /// From the finish to TRAIN: the pour, the forge from its first blow, the chest.
    private func collect() {
        tap("train.finish.save")
        XCTAssertTrue(app.buttons["train.run.forge"].waitForExistence(timeout: 40), "The XP did not end on the forge")
        XCTAssertEqual(element("train.finish.caption").label, "XP")
        photograph("06 Poured")
        app.buttons["train.run.forge"].tap()
        sleep(3)
        photograph("07 Forge")
        tap("phone.forge.skip")
        XCTAssertTrue(app.buttons["train.finish.chest"].waitForExistence(timeout: 10), "No chest after the forge")
        photograph("08 Forged")
        tap("train.finish.chest")
        // Its server is not there, so the chest stays shut and the page lets go.
        tap("train.finish.done")
        see("train.page")
        XCTAssertFalse(element("train.run.done").exists)
    }

    func testARunFromTheTileToTheChest() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        openRun()
        let far = element("train.run.how-far")
        while far.label != "5 km" { app.buttons[far.label == "No distance" || (Int(far.label.prefix(2).trimmingCharacters(in: .whitespaces)) ?? 0) < 5 ? "train.run.further" : "train.run.nearer"].tap() }
        photograph("02 How far")
        tap("train.run.start")
        see("train.run.looking")
        see("train.run.distance")
        see("train.run.split.1")
        photograph("03 Numbers")
        tap("train.run.pause")
        see("train.run.paused")
        let stood = element("train.run.distance").label
        sleep(2)
        XCTAssertEqual(element("train.run.distance").label, stood, "A paused run went on")
        photograph("04 Paused")
        tap("train.run.resume")
        see("train.run.numbers")
        // Finish is a pause, and Keep going is the same run.
        tap("train.run.finish")
        tap("train.finish.keep-going")
        see("train.run.numbers")
        XCTAssertGreaterThanOrEqual(Double(element("train.run.distance").label) ?? 0, Double(stood) ?? 99)
        tap("train.run.finish")
        see("train.run.both-times")
        sleep(5)
        photograph("05 Finish")
        tap("train.finish.discard")
        see("train.panel.discard")
        photograph("05b Discard")
        app.buttons["Keep it"].tap()
        collect()
    }

    func testARunOnAnIPadHasItsDistanceTyped() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        XCUIDevice.shared.orientation = .landscapeLeft
        openRun()
        photograph("02 How far")
        tap("train.run.start")
        see("train.run.clock")
        XCTAssertFalse(element("train.run.distance").exists, "An iPad cannot say how far it is")
        sleep(6)
        photograph("03 Clock")
        tap("train.run.pause")
        see("train.run.paused")
        photograph("04 Paused")
        tap("train.run.finish")
        let field = app.textFields["train.run.typed"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        let before = element("train.finish.total").label
        field.tap()
        field.typeText("3.00\n")
        XCTAssertNotEqual(element("train.finish.total").label, before, "The XP did not follow what was typed")
        XCTAssertEqual(field.value as? String, "3.00")
        sleep(4)
        photograph("05 Finish")
        collect()
    }
}
