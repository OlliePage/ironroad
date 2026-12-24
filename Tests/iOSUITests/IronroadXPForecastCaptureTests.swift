import XCTest

/// Walks the XP Forecast through the design canvas's boards on the
/// server-free demo (`--ironroad-xp-forecast-demo`, computed payloads) and
/// attaches a screenshot of each, named after its board. Identifiers only.
///
///   xcodebuild test -scheme Ironroad -destination 'platform=iOS Simulator,name=iPhone 16' \
///     -only-testing:IronroadUITests/IronroadXPForecastCaptureTests
@MainActor
final class IronroadXPForecastCaptureTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        app?.terminate()
        app = nil
    }

    private func launch(_ scenario: String, with extra: String...) {
        app = XCUIApplication()
        app.launchArguments = [
            "--ironroad-ui-smoke", "--ironroad-demo-world",
            "--ironroad-xp-forecast-demo=\(scenario)"
        ] + extra
        app.launch()
        tap("phone.navigation.home")
        XCTAssertTrue(element("phone.home.screen").waitForExistence(timeout: 10))
    }

    func testFirstUseAndPlanningADay() {
        launch("new")
        capture("1 · Home, first time (closed)")
        tap("phone.home.forecast.toggle")
        XCTAssertTrue(element("phone.home.forecast.set-up").waitForExistence(timeout: 10))
        capture("1 · Home, first time: the way in")
        tap("phone.home.forecast.set-up")
        XCTAssertTrue(element("phone.forecast.plan").waitForExistence(timeout: 10))
        capture("2 · Plan: a day with nothing on it")
        tap("phone.forecast.plan.add")
        XCTAssertTrue(element("phone.forecast.picker").waitForExistence(timeout: 10))
        capture("2a · Your routines: folders folded")
        openFolder("f2", showing: "r-hills")
        tap("phone.forecast.picker.routine.r-hills")
        openFolder("f1", showing: "r-legs-a")
        sleep(1) // let the running tally finish counting
        capture("2a · Pick from your routines")
        tap("phone.forecast.picker.detail.r-legs-a")
        XCTAssertTrue(element("phone.forecast.routine").waitForExistence(timeout: 10))
        capture("2d · A routine (from the picker's ›)")
    }

    func testRoutineFoldersFoldAndSearchRevealsMatches() {
        launch("new")
        tap("phone.home.forecast.toggle")
        tap("phone.home.forecast.set-up")
        XCTAssertTrue(element("phone.forecast.plan").waitForExistence(timeout: 10))
        tap("phone.forecast.plan.add")
        XCTAssertTrue(element("phone.forecast.picker").waitForExistence(timeout: 10))
        // A folder remembered as open from an earlier run is folded first.
        if element("phone.forecast.picker.routine.r-hills").exists { tap("phone.forecast.picker.folder.f2") }
        XCTAssertFalse(element("phone.forecast.picker.routine.r-hills").exists)
        capture("2a · Folders folded, counts visible")
        tap("phone.forecast.picker.folder.f2")
        XCTAssertTrue(element("phone.forecast.picker.routine.r-hills").waitForExistence(timeout: 5))
        sleep(1)
        capture("2a · One folder opened")
        tap("phone.forecast.picker.folder.f2")
        XCTAssertFalse(element("phone.forecast.picker.routine.r-hills").waitForExistence(timeout: 1))
        // The sheet's own identifier overrides the field's, so find it by its placeholder.
        let search = app.textFields["Search routines and past sessions"]
        XCTAssertTrue(search.waitForExistence(timeout: 10), "Missing the search field")
        search.tap()
        search.typeText("Hill")
        XCTAssertTrue(element("phone.forecast.picker.routine.r-hills").waitForExistence(timeout: 5))
        sleep(1)
        capture("2a · Search shows a match inside a folded folder")
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4))
        XCTAssertFalse(element("phone.forecast.picker.routine.r-hills").waitForExistence(timeout: 1))
    }

    /// Planning a past session again: the recorded swim is under Past
    /// sessions, "swim" finds it, and Add puts it on the day with the line
    /// that says which session it repeats.
    func testPlanningAPastSessionAgain() {
        let swim = "phone.forecast.picker.past.activity:activity-health-5f1d2c3b-4a59-4e6f-8a7b-9c0d1e2f3a4b"
        launch("repeat")
        tap("phone.home.forecast.toggle")
        tap("phone.home.forecast.set-up")
        XCTAssertTrue(element("phone.forecast.plan").waitForExistence(timeout: 10))
        tap("phone.forecast.plan.add")
        XCTAssertTrue(element("phone.forecast.picker").waitForExistence(timeout: 10))
        XCTAssertTrue(element("phone.forecast.picker.folder.past").waitForExistence(timeout: 10))
        if !element(swim).exists { tap("phone.forecast.picker.folder.past") }
        XCTAssertTrue(element(swim).waitForExistence(timeout: 5))
        XCTAssertTrue(element("phone.forecast.picker.past-detail.workout:h7-r-push-a").exists)
        sleep(1)
        capture("2e · Past sessions under your routines")
        tap("phone.forecast.picker.folder.past")
        XCTAssertFalse(element(swim).waitForExistence(timeout: 1))
        let search = app.textFields["Search routines and past sessions"]
        XCTAssertTrue(search.waitForExistence(timeout: 10), "Missing the search field")
        search.tap()
        search.typeText("swim")
        XCTAssertTrue(element(swim).waitForExistence(timeout: 5))
        XCTAssertFalse(element("phone.forecast.picker.past.workout:h7-r-push-a").exists)
        tap(swim)
        sleep(1)
        capture("2e · Search finds the swim, ticked")
        // The sheet's own identifier overrides the button's, so find Add by its title.
        let add = app.buttons["Add"]
        XCTAssertTrue(add.waitForExistence(timeout: 5), "Missing Add")
        add.tap()
        XCTAssertTrue(element("phone.forecast.plan.repeats").waitForExistence(timeout: 10))
        capture("2e · The swim planned on the day")
        tap("phone.panel.back")
        XCTAssertTrue(element("phone.home.forecast.compare").waitForExistence(timeout: 10))
        XCTAssertTrue(element("phone.home.forecast.session.plan-swim").waitForExistence(timeout: 10))
        capture("2e · Home with the swim planned")
    }

    func testAPlannedWeek() {
        launch("start")
        tap("phone.home.forecast.toggle")
        XCTAssertTrue(element("phone.home.forecast.compare").waitForExistence(timeout: 10))
        capture("4 · Home, with a plan saved")
        tap("phone.home.forecast.breakdown")
        XCTAssertTrue(element("phone.forecast.session").waitForExistence(timeout: 10))
        capture("5 · The session and its XP")
        tapFirst(prefix: "phone.forecast.session.exercise.")
        XCTAssertTrue(element("phone.forecast.sets").waitForExistence(timeout: 10))
        tap("phone.forecast.sets.reps.1")
        capture("6 · Bench press, set by set")
        tap("phone.panel.back")
        tap("phone.panel.back")
        tap("phone.home.forecast.compare")
        XCTAssertTrue(element("phone.forecast.compare").waitForExistence(timeout: 10))
        capture("4a · Plan against rest")
        tap("phone.panel.back")
        tap("phone.home.forecast.month")
        XCTAssertTrue(app.staticTexts["END OF MONTH"].waitForExistence(timeout: 10))
        capture("7 · Month view")
        tap("phone.panel.back")
        tap("phone.home.forecast.edit")
        XCTAssertTrue(element("phone.forecast.plan").waitForExistence(timeout: 10))
        capture("2b · Back on the day, routine added")
        tap("phone.forecast.plan.day.10")
        capture("2c · More than one on a day")
        tap("phone.forecast.plan.save")
        XCTAssertTrue(element("phone.forecast.reveal").waitForExistence(timeout: 10))
        sleep(6)
        capture("3 · The reveal (first time only)")
    }

    func testMidWeekAndAMissedDay() {
        launch("mid")
        tap("phone.home.forecast.toggle")
        XCTAssertTrue(element("phone.home.forecast.compare").waitForExistence(timeout: 10))
        capture("4b · Home, mid-week")
        app.terminate()
        launch("missed")
        tap("phone.home.forecast.toggle")
        XCTAssertTrue(element("phone.home.forecast.compare").waitForExistence(timeout: 10))
        capture("4c · Home, Thursday missed")
    }

    /// Today once its workout is finished. The day is done, and can still take
    /// another session.
    func testAFinishedTodayCanTakeAnotherSession() {
        launch("done")
        tap("phone.home.forecast.toggle")
        XCTAssertTrue(element("phone.home.forecast.compare").waitForExistence(timeout: 10))
        capture("4e · Home, today's workout finished")
        tap("phone.home.forecast.edit")
        XCTAssertTrue(element("phone.forecast.plan").waitForExistence(timeout: 10))
        XCTAssertTrue(element("phone.forecast.plan.add-another").waitForExistence(timeout: 5))
        capture("2f · Plan: today is done, with room for more")
        // Between the dashed outline and the words.
        element("phone.forecast.plan.add-another").tap(at: CGVector(dx: 0.17, dy: 0.5))
        XCTAssertTrue(element("phone.forecast.picker").waitForExistence(timeout: 10))
    }

    /// A finished week can be looked at but not planned, so from one the pencil
    /// opens this week, and there is no plan to set against a rest.
    func testThePencilOnAPastWeekPlansThisOne() {
        launch("mid")
        tap("phone.home.forecast.toggle")
        XCTAssertTrue(element("phone.home.forecast.compare").waitForExistence(timeout: 10))
        tap("phone.home.forecast.week.previous")
        XCTAssertTrue(element("phone.forecast.day.28").waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["WORKING IT OUT..."].waitForNonExistence(timeout: 10))
        XCTAssertTrue(element("phone.home.forecast.compare").waitForNonExistence(timeout: 10))
        capture("4f · Home, last week")
        tap("phone.home.forecast.edit")
        XCTAssertTrue(element("phone.forecast.plan").waitForExistence(timeout: 10))
        XCTAssertTrue(element("phone.forecast.plan.day.7").waitForExistence(timeout: 10))
        capture("2g · Plan, opened from last week")
        tap("phone.forecast.plan.week.next")
        XCTAssertTrue(element("phone.forecast.plan.day.12").waitForExistence(timeout: 10))
        capture("2h · Plan: next week")
        tap("phone.forecast.plan.compare")
        XCTAssertTrue(element("phone.forecast.compare").waitForExistence(timeout: 10))
        capture("3b · Next week's plan beside a rest")
    }

    /// The last of October, with a run planned on it, is also the first
    /// Saturday drawn on November's page, which knows nothing about it.
    func testTheNextMonthLeavesTheChosenDayBehind() {
        launch("mid")
        tap("phone.home.forecast.toggle")
        tap("phone.home.forecast.month")
        XCTAssertTrue(app.staticTexts["END OF MONTH"].waitForExistence(timeout: 10))
        tap("phone.forecast.month.day.10-31")
        XCTAssertTrue(element("phone.forecast.month.session").waitForExistence(timeout: 10))
        tap("phone.forecast.month.period.next")
        XCTAssertTrue(element("phone.forecast.month.day.11-30").waitForExistence(timeout: 10))
        XCTAssertFalse(element("phone.forecast.month.add").waitForExistence(timeout: 3), "October's run is still planned.")
    }

    /// The link on an empty day goes from Home as soon as the strip is on
    /// another week. The screen it opened stays.
    func testPagingKeepsThePlanScreenThatADayOpened() {
        launch("mid")
        tap("phone.home.forecast.toggle")
        XCTAssertTrue(element("phone.home.forecast.compare").waitForExistence(timeout: 10))
        tap("phone.forecast.day.11")
        tap("phone.home.forecast.add")
        XCTAssertTrue(element("phone.forecast.plan.day.7").waitForExistence(timeout: 10))
        tap("phone.forecast.plan.week.next")
        XCTAssertTrue(element("phone.forecast.plan.day.12").waitForExistence(timeout: 10))
        XCTAssertFalse(element("phone.forecast.plan.day.12").waitForNonExistence(timeout: 2))
        tap("phone.forecast.plan.week.next")
        XCTAssertTrue(element("phone.forecast.plan.day.19").waitForExistence(timeout: 10))
        tap("phone.forecast.plan.compare")
        XCTAssertTrue(element("phone.forecast.compare").waitForExistence(timeout: 10))
        tap("phone.panel.back")
        XCTAssertTrue(element("phone.forecast.plan.day.19").waitForExistence(timeout: 10))
        XCTAssertFalse(element("phone.forecast.plan.day.19").waitForNonExistence(timeout: 3), "Back must not turn the page.")
    }

    func testTwoWorkoutDayHasOneBreakdownButton() {
        launch("mid")
        tap("phone.home.forecast.toggle")
        XCTAssertTrue(element("phone.home.forecast.compare").waitForExistence(timeout: 10))
        tap("phone.forecast.day.8")
        XCTAssertTrue(element("phone.home.forecast.breakdown").waitForExistence(timeout: 10))
        capture("4c · Home, one workout on a day: one breakdown button")
        tap("phone.forecast.day.10")
        XCTAssertTrue(element("phone.home.forecast.breakdown").waitForExistence(timeout: 10))
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "phone.home.forecast.breakdown").count, 1)
        capture("4d · Home, two workouts on a day: one breakdown button")
        tap("phone.home.forecast.breakdown")
        XCTAssertTrue(element("phone.forecast.plan").waitForExistence(timeout: 10))
        tap("phone.panel.back")
        sleep(1)
        tap("phone.home.forecast.session.plan-04")
        XCTAssertTrue(element("phone.forecast.session").waitForExistence(timeout: 10))
    }

    /// The strips on Home and on the planning page share their day. Picking one
    /// with a lone workout must not turn the page into that workout's, which is
    /// where the button behind it leads from then on.
    func testPickingAnotherDayLeavesThePlanningPageOpen() {
        launch("mid")
        tap("phone.home.forecast.toggle")
        tap("phone.forecast.day.10")
        tap("phone.home.forecast.breakdown")
        XCTAssertTrue(element("phone.forecast.plan").waitForExistence(timeout: 10))
        tap("phone.forecast.plan.day.8")
        XCTAssertFalse(element("phone.forecast.session").waitForExistence(timeout: 3))
        XCTAssertTrue(element("phone.forecast.plan").exists)
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "phone.forecast.plan.remove").count, 1)
        capture("4f · Plan your week, another day picked")
    }

    /// Board 8: where a tapped planner nudge lands. The debug launch switch
    /// stands in for the tap, which a UI test cannot reach on the system
    /// banner.
    func testNudgeTaps() {
        launchTapped("start", nudge: "trainingDay:2026-10-05:plan-01")
        XCTAssertTrue(element("phone.forecast.session").waitForExistence(timeout: 10))
        capture("8 · Training day nudge: the session's XP")
        app.terminate()
        launchTapped("missed", nudge: "sessionSlipped:2026-10-08")
        XCTAssertTrue(element("phone.home.forecast.compare").waitForExistence(timeout: 10))
        capture("8 · Slipped session nudge: the week, that day chosen")
        app.terminate()
        launchTapped("start", nudge: "weekAhead:2026-10-12")
        XCTAssertTrue(element("phone.home.forecast.compare").waitForExistence(timeout: 10))
        capture("8 · Week ahead nudge: Home on that week")
    }

    /// A planned day whose lifts have no weight in the routine: one notice
    /// instead of a line per set, and the editor opens with empty weights.
    func testUnweighedLifts() {
        launchTapped("mid", nudge: "trainingDay:2026-10-09:plan-18")
        XCTAssertTrue(element("phone.forecast.session").waitForExistence(timeout: 10))
        XCTAssertTrue(element("phone.forecast.session.gaps").waitForExistence(timeout: 10))
        capture("9 · Unweighed lifts: one notice under the XP")
        tap("phone.forecast.session.gaps.79D0BB3A")
        XCTAssertTrue(element("phone.forecast.sets").waitForExistence(timeout: 10))
        capture("9 · Unweighed lift: the empty weight editor")
    }

    /// The routine behind the unweighed day: its all-unweighted lifts read "Not estimated".
    func testUnweighedRoutineScreen() {
        launch("mid")
        tap("phone.home.forecast.toggle")
        tap("phone.home.forecast.edit")
        XCTAssertTrue(element("phone.forecast.plan").waitForExistence(timeout: 10))
        tap("phone.forecast.plan.add")
        XCTAssertTrue(element("phone.forecast.picker").waitForExistence(timeout: 10))
        openFolder("none", showing: "r-upper-bare")
        tap("phone.forecast.picker.detail.r-upper-bare")
        XCTAssertTrue(element("phone.forecast.routine").waitForExistence(timeout: 10))
        capture("9 · Unweighed routine: Not estimated")
    }

    /// The routine was changed in Hevy once the session had been planned.
    func testUpdateTakesARoutinesChangesIn() {
        launch("mid", with: "--ironroad-xp-forecast-changed-routine=plan-03")
        tap("phone.home.forecast.toggle")
        tap("phone.home.forecast.edit")
        XCTAssertTrue(element("phone.forecast.plan").waitForExistence(timeout: 10))
        // Friday's routine has not changed.
        tap("phone.forecast.plan.day.9")
        XCTAssertTrue(element("phone.forecast.plan.remove").waitForExistence(timeout: 10))
        XCTAssertFalse(element("phone.forecast.plan.update").exists)
        tap("phone.forecast.plan.day.8")
        XCTAssertTrue(element("phone.forecast.plan.update").waitForExistence(timeout: 10))
        capture("2i · A routine that has changed since it was planned")
        tap("phone.forecast.plan.update")
        XCTAssertTrue(element("phone.forecast.plan.update").waitForNonExistence(timeout: 10))
        XCTAssertTrue(element("phone.forecast.plan.remove").exists)
    }

    func testResetTakesATouchBesideItsWord() {
        launchTapped("mid", nudge: "trainingDay:2026-10-08:plan-03")
        XCTAssertTrue(element("phone.forecast.session").waitForExistence(timeout: 10))
        tapFirst(prefix: "phone.forecast.session.exercise.")
        XCTAssertTrue(element("phone.forecast.sets").waitForExistence(timeout: 10))
        let repetitions = ready("phone.forecast.sets.reps.0")
        let planned = repetitions.label
        repetitions.tap()
        tap("phone.forecast.sets.more")
        XCTAssertNotEqual(repetitions.label, planned)
        ready("phone.forecast.sets.reset").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .withOffset(CGVector(dx: 100, dy: 0)).tap()
        XCTAssertTrue(repetitions.waitForExistence(timeout: 10))
        XCTAssertEqual(repetitions.label, planned)
    }

    /// Entering a weight on an empty editor raises the lift's XP at once. The server-free demo keeps
    /// nothing, so leaving the notice after a save is covered by the core tests, not here.
    func testWeighingALiftRaisesItsXP() throws {
        launchTapped("mid", nudge: "trainingDay:2026-10-09:plan-18")
        XCTAssertTrue(element("phone.forecast.session.gaps").waitForExistence(timeout: 10))
        tap("phone.forecast.session.gaps.F1D60854")
        XCTAssertTrue(element("phone.forecast.sets").waitForExistence(timeout: 10))
        capture("9 · Seated Cable Row before any weight")
        func xp() throws -> Int {
            let label = element("phone.forecast.sets.xp").label
            return try XCTUnwrap(Int(label.filter(\.isNumber)), "No XP in \(label)")
        }
        var before = try xp()
        XCTAssertEqual(before, 0)
        for index in 0..<3 {
            tap("phone.forecast.sets.kg.\(index)")
            for _ in 0..<8 { tap("phone.forecast.sets.more") }
            XCTAssertEqual(element("phone.forecast.sets.kg.\(index)").label, "20")
            let after = try xp()
            XCTAssertGreaterThan(after, before, "Set \(index + 1)")
            before = after
        }
        capture("9 · Seated Cable Row, 20 kg on every set: XP up")
        XCTAssertFalse(element("phone.forecast.sets.kg.3").exists)
        ready("phone.forecast.sets.add").tap(at: CGVector(dx: 0.15, dy: 0.5))
        XCTAssertTrue(element("phone.forecast.sets.kg.3").waitForExistence(timeout: 5))
    }

    /// Sets are changed three pages into Home and a routine is added from a
    /// sheet. Either way the player is told at once that it was not saved.
    func testAChangeTheServerRefusesIsSaidAtOnce() {
        launchTapped("mid", nudge: "trainingDay:2026-10-08:plan-03", with: "--ironroad-xp-forecast-refuses-changes")
        XCTAssertTrue(element("phone.forecast.session").waitForExistence(timeout: 10))
        tapFirst(prefix: "phone.forecast.session.exercise.")
        XCTAssertTrue(element("phone.forecast.sets").waitForExistence(timeout: 10))
        tap("phone.forecast.sets.reps.0")
        tap("phone.forecast.sets.more")
        tap("phone.panel.back")
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.alerts.firstMatch.label.hasPrefix("That change may not have been saved."), app.alerts.firstMatch.label)
        capture("5a · A set change that was not saved")
        app.alerts.buttons["OK"].tap()
        tap("phone.panel.back")
        tap("phone.home.forecast.edit")
        XCTAssertTrue(element("phone.forecast.plan").waitForExistence(timeout: 10))
        tap("phone.forecast.plan.add-another")
        XCTAssertTrue(element("phone.forecast.picker").waitForExistence(timeout: 10))
        openFolder("f2", showing: "r-hills")
        tap("phone.forecast.picker.routine.r-hills")
        app.buttons["Add"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.alerts.firstMatch.label.hasPrefix("It may not have been added."), app.alerts.firstMatch.label)
        capture("2g · A routine that was not added")
    }

    /// The player changes a set, puts the phone away and trains. The change
    /// goes out as the app is left, not once its page is, which may be never.
    func testLeavingTheAppSendsASetChange() {
        launchTapped("mid", nudge: "trainingDay:2026-10-08:plan-03", with: "--ironroad-xp-forecast-refuses-changes")
        XCTAssertTrue(element("phone.forecast.session").waitForExistence(timeout: 10))
        tapFirst(prefix: "phone.forecast.session.exercise.")
        XCTAssertTrue(element("phone.forecast.sets").waitForExistence(timeout: 10))
        tap("phone.forecast.sets.reps.0")
        tap("phone.forecast.sets.more")
        XCUIDevice.shared.press(.home)
        let deadline = Date().addingTimeInterval(10)
        while app.state == .runningForeground, Date() < deadline { usleep(100_000) }
        app.activate()
        // Nothing says so but a server that refuses it.
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(element("phone.forecast.sets").exists)
        capture("5b · A set change sent as the app was left")
    }

    private func launchTapped(_ scenario: String, nudge: String, with extra: String...) {
        app = XCUIApplication()
        app.launchArguments = [
            "--ironroad-ui-smoke", "--ironroad-demo-world",
            "--ironroad-xp-forecast-demo=\(scenario)", "--ironroad-xp-forecast-nudge=\(nudge)"
        ] + extra
        app.launch()
    }

    // MARK: Helpers

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func tap(_ identifier: String) {
        ready(identifier).tap()
    }

    private func ready(_ identifier: String) -> XCUIElement {
        let target = element(identifier)
        XCTAssertTrue(target.waitForExistence(timeout: 10), "Missing \(identifier)")
        if !target.isHittable { app.swipeUp() }
        return target
    }

    /// Opens a routine folder in the picker unless it is already open.
    private func openFolder(_ key: String, showing routineID: String) {
        if !element("phone.forecast.picker.routine.\(routineID)").exists {
            tap("phone.forecast.picker.folder.\(key)")
        }
        XCTAssertTrue(element("phone.forecast.picker.routine.\(routineID)").waitForExistence(timeout: 5))
    }

    private func tapFirst(prefix: String) {
        let match = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
        XCTAssertTrue(match.waitForExistence(timeout: 10), "Missing \(prefix)…")
        match.tap()
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
