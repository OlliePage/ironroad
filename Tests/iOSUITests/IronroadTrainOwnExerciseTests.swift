import XCTest

/// An exercise in no list, made while a routine is being put together, done,
/// paid and taken away again, against a real server.
@MainActor
final class IronroadTrainOwnExerciseTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws { continueAfterFailure = false }
    override func tearDownWithError() throws {
        if (testRun?.totalFailureCount ?? 0) > 0 {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "Failed"; shot.lifetime = .keepAlways; add(shot)
        }
        app.terminate()
    }

    /// `tools/qa/check_train.py phone --test IronroadTrainOwnExerciseTests/testAnExerciseOfYourOwnFromItsNameToItsXP`.
    func testAnExerciseOfYourOwnFromItsNameToItsXP() async throws {
        let server = try PracticeServer()
        app.launchArguments = ["--ironroad-home-first"]
        app.launch()
        try server.connect(app)

        // What was searched for and is nowhere becomes its name.
        tap("phone.navigation.train")
        tap("train.routines.open")
        tap("train.routines.new")
        openTheList()
        find("zercher carry")
        XCTAssertFalse(element("train.list.exercise").exists, "There is one already")
        tap("train.list.make-own")
        let name = element("train.own.name")
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        XCTAssertEqual(name.value as? String, "Zercher Carry")
        for muscle in ["core", "back", "biceps"] { tap("train.own.muscle." + muscle) }
        tap("train.own.counted.repetitions")
        photograph("Made")

        // With no server nothing is lost, and the same press works once there is one.
        try await server.stop()
        tap("train.own.add")
        see("train.own.problem", 40)
        photograph("No server")
        try await server.start()
        tap("train.own.add")
        XCTAssertTrue(element("train.own.add").waitForNonExistence(timeout: 20), "It was not kept")
        if element("train.list.add").waitForExistence(timeout: 5) { tap("train.list.add") }

        // Two sets of it, and what they paid.
        tap("train.start")
        allowHealth()
        for _ in 0..<2 {
            tap("train.rep.8")
            let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"].firstMatch
            if allow.waitForExistence(timeout: 3) { allow.tap() }
            if element("train.road.back").waitForExistence(timeout: 5) { tap("train.road.back") }
        }
        tap("train.finish")
        see("train.finish.save")
        // What has only just come up takes no tap for half a second.
        try await Task.sleep(for: .seconds(1))
        tap("train.finish.save")
        // A chest may come with it, which is opened before DONE.
        let chest = element("train.finish.chest"), done = element("train.finish.done")
        for _ in 0..<60 where !chest.exists && !done.exists { try await Task.sleep(for: .seconds(1)) }
        photograph("Paid")
        XCTAssertTrue(chest.exists || done.exists, "It was not paid")
        for muscle in ["core", "back", "biceps"] {
            XCTAssertTrue(element("train.finish.skill." + muscle).exists, "\(muscle) was paid nothing")
        }
        let paid = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'train.finish.skill.'"))
        XCTAssertEqual(paid.count, 3, "Something else was paid too")
        let total = app.staticTexts.matching(identifier: "train.finish.total").firstMatch.label
        let shown = try XCTUnwrap(Int(total.filter(\.isNumber)))
        try await server.check(ironroad: 1, hevy: 0, shown: shown)
        if chest.exists {
            tap("train.finish.chest")
            tap("phone.outcome.reward-done")
        }
        tap("train.finish.done")

        // It is there after the app is closed. Removed, it can be brought back, and then it is gone.
        app.terminate()
        app.launch()
        tap("phone.navigation.train")
        tap("train.start.empty")
        openTheList()
        find("zercher")
        see("train.list.exercise")
        for isLast in [false, true] {
            tap("train.list.correct")
            tap("train.own.remove")
            see("train.routine.undo", 20)
            photograph(isLast ? "Removed" : "Undo")
            if !isLast {
                tap("train.routine.undo")
                see("train.list.exercise", 20)
            }
        }
        XCTAssertFalse(element("train.list.exercise").exists, "It is still in the list")
    }

    // MARK: - Steps

    /// A routine and a workout with nothing in them may already be at the list.
    private func openTheList() {
        if element("train.list.search").waitForExistence(timeout: 10) { return }
        tap("train.add-exercises")
        see("train.list.search")
    }

    /// Asked once, on a phone that has never had the app.
    private func allowHealth() {
        let all = app.cells["UIA.Health.AuthSheet.AllCategoryButton"].firstMatch
        guard all.waitForExistence(timeout: 5) else { return }
        all.tap()
        let allow = app.buttons["UIA.Health.Allow.Button"].firstMatch
        for _ in 0..<3 where !allow.isHittable { app.swipeUp() }
        allow.tap()
        XCTAssertTrue(allow.waitForNonExistence(timeout: 10), "Health's question is still there")
    }

    private func find(_ words: String) {
        let search = app.textFields["train.list.search"].firstMatch
        search.tap()
        search.typeText(words + "\n")
    }

    private func element(_ identifier: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: identifier).firstMatch }

    private func see(_ identifier: String, _ seconds: TimeInterval = 15, line: UInt = #line) {
        XCTAssertTrue(element(identifier).waitForExistence(timeout: seconds), identifier, line: line)
    }

    private func tap(_ identifier: String, line: UInt = #line) {
        see(identifier, 20, line: line)
        element(identifier).tap()
    }

    private func photograph(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
