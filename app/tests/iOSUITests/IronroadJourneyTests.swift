import UIKit
import XCTest

/// The iPhone's screen tests: ten journeys, each through several screens as a
/// player would go, on the app's own demo data. What a page says, its sizes and
/// its rarer states belong to the fast tests in AppsTests and Tests.
/// Three more run on the practice server: an app closed before its result came, rests on the road, and holds.
///
/// A step that fails ends the launch it is in, and the journey goes on with its
/// next one, so a single run tells of every launch that is broken.
@MainActor
final class IronroadJourneyTests: XCTestCase {
    private var app: XCUIApplication!
    /// A step of this launch has failed, so the ones after it are not tried.
    private var isLost = false

    override func setUpWithError() throws { continueAfterFailure = true }
    override func tearDownWithError() throws { app?.terminate() }

    // MARK: - The journeys

    /// A first launch as a new player has it: no launch argument, on a simulator that has nothing of Ironroad's.
    /// `tools/scripts/app_check.py` makes its own one so. By hand, on a simulator that may lose its connection:
    /// `xcrun simctl uninstall <udid> uk.co.ollie.ironroad`, `xcrun simctl keychain <udid> reset`, then
    /// `TEST_RUNNER_NEW_PHONE=1 xcodebuild test ...`. It asks no server for anything: only signing in would.
    func testANewInstallOpensOnTheWelcome() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["NEW_PHONE"] != nil, "Only on a simulator that was made as new")
        open()
        see("phone.firstRun.gate", 30)
        walkTheOpening()
        see("phone.firstRun.apple")
        tap("phone.firstRun.privacy")
        see("phone.firstRun.privacy.page")
        tap("phone.firstRun.primary")
        see("phone.firstRun.apple")
        check(!element("phone.home.screen").exists && !button("phone.navigation.settings").exists, "The game shows behind the welcome")
        check(!element("phone.firstRun.setup-code").exists, "The welcome asks for a code")
        tap("phone.firstRun.help")
        tap("phone.firstRun.primary")
        see("phone.firstRun.apple")
        tap("phone.firstRun.help")
        tap("phone.firstRun.review")
        gone("phone.firstRun.apple")
        // The code's field alone: no choice of server, no address and no keys.
        bring("phone.settings.setup-code", on: Self.connection)
        check(!element("phone.settings.server-url").exists && !element("phone.settings.keys-disclosure").exists
              && !element("phone.settings.world").exists, "The developer's settings are open")

        // The welcome was that once.
        open()
        see("phone.home.screen", 30)
        check(!element("phone.firstRun.gate").exists, "The welcome came a second time")
    }

    /// The welcome, and a first connection by Apple and by a setup code.
    /// A release runs this one: nothing in it needs a server.
    func testFirstSignInAndSetUp() {
        open("--ironroad-first-run")
        walkTheOpening()
        tap("phone.firstRun.apple")
        // Open sign-up needs no approval and no second tap on Apple.
        see("phone.firstRun.name")
        tap("phone.firstRun.primary")
        see("phone.firstRun.weight")
        let weight = words("phone.firstRun.kilograms")
        tap("phone.firstRun.weight.heavier")
        read("phone.firstRun.kilograms", "!= '\(weight)'")
        tap("phone.firstRun.primary")
        // Without Hevy Pro, with a key Hevy will not take, and with a good one.
        tap("phone.firstRun.hevy.no-pro")
        see("phone.firstRun.noHevyPro")
        tap("phone.firstRun.hevy.back")
        tap("phone.firstRun.hevy.refused")
        see("phone.firstRun.hevyRefused")
        tap("phone.firstRun.primary")
        tap("phone.firstRun.hevy.paste")
        see("phone.firstRun.hevy.connected")
        tap("phone.firstRun.primary")
        tap("phone.firstRun.health.activity.off")
        see("phone.firstRun.health.activity.on")
        tap("phone.firstRun.primary")
        for step in ["alerts", "firstSession"] {
            see("phone.firstRun.\(step)")
            tap("phone.firstRun.primary")
        }
        see("phone.firstRun.finished")

        // A server still set to require approval keeps its retry.
        open("--ironroad-first-run", "--ironroad-first-run-step=waiting")
        see("phone.firstRun.waiting")
        check(!element("phone.firstRun.setup-code").exists, "Waiting asks for a code")
        tap("phone.firstRun.let-in")
        see("phone.firstRun.name")

        open("--ironroad-ui-smoke", "--ironroad-home-first")
        see("phone.home.screen")
        check(!button("phone.navigation.map").isEnabled, "The Map is open before the road is")
        tap("phone.connect-prompt.action")
        see(Self.connection)
        // Apple's button is all it asks for: codes, addresses and keys are folded away.
        see("phone.settings.sign-in")
        check(!element("phone.settings.server-url").exists && !element("phone.settings.keys-disclosure").exists
              && !element("phone.settings.setup-code").exists
              && !element("phone.settings.world").exists, "The developer's settings are open")
        tap("phone.settings.developer-disclosure")
        bring("phone.settings.setup-code", on: Self.connection)
        // The keyboard covers the page and moves neither its panel nor the tabs.
        let still = ["phone.shell.overlay", "phone.navigation.skills", "phone.navigation.settings"]
        let frames = still.map { element($0).frame }
        type("not a setup", into: "phone.settings.setup-code")
        check(app.keyboards.firstMatch.waitForExistence(timeout: 5), "No keyboard came up")
        check(still.map { element($0).frame } == frames, "The keyboard moved the panel or a tab")
        // The keyboard is there before the page has moved out of its way.
        let code = element("phone.settings.setup-code"), keys = app.keyboards.firstMatch, end = Date().addingTimeInterval(10)
        while !isLost, code.frame.maxY > keys.frame.minY, Date() < end {}
        check(code.frame.maxY <= keys.frame.minY, "The keyboard hides the code")
        photograph("05-settings-connection-keyboard")
        // A code that is none leaves the page open and says so.
        type("not a setup code\n", into: "phone.settings.setup-code")
        bring("phone.settings.setup-code.message", on: Self.connection)
        see(Self.connection)
        // Each world has its own address: a practice workout must never reach the real one.
        bring("phone.settings.server-url", on: Self.connection)
        // Just above it, and the page has come up from the code below them both.
        bring("phone.settings.world", on: Self.connection)
        if !isLost { app.buttons["Dev"].firstMatch.tap() }
        read("phone.settings.server-url", "== 'https://ironroad-dev.fly.dev'", of: "value")
        if !isLost { app.buttons["Prod"].firstMatch.tap() }
        read("phone.settings.server-url", "== 'https://ironroad.fly.dev'", of: "value")
        // The first sign-in waits to be let in and the second plays.
        bring("phone.settings.sign-in", on: Self.connection, isAbove: true)
        tap("phone.settings.sign-in")
        bring("phone.settings.sign-in.words", on: Self.connection)
        bring("phone.settings.sign-in", on: Self.connection)
        tap("phone.settings.sign-in")
        see("phone.home.screen")
        gone(Self.connection)
        openConnection()
        see("phone.settings.signed-in")
        bring("phone.settings.sign-out", on: Self.connection)
        tap("phone.settings.sign-out")
        tap("phone.settings.sign-out.confirm")
        gone("phone.settings.signed-in")
        // In once more, and the account is deleted for good.
        bring("phone.settings.sign-in", on: Self.connection)
        tap("phone.settings.sign-in")
        bring("phone.settings.sign-in.words", on: Self.connection)
        bring("phone.settings.sign-in", on: Self.connection)
        tap("phone.settings.sign-in")
        see("phone.home.screen")
        openConnection()
        bring("phone.settings.delete-account", on: Self.connection)
        tap("phone.settings.delete-account")
        bring("phone.settings.delete-account.confirm", on: Self.connection)
        tap("phone.settings.delete-account.confirm")
        see("phone.settings.account-deleted")
        gone("phone.settings.signed-in")
        // A good code still connects, and opens Home.
        bring("phone.settings.developer-disclosure", on: Self.connection)
        tap("phone.settings.developer-disclosure")
        bring("phone.settings.setup-code", on: Self.connection)
        type(Self.setupCode + "\n", into: "phone.settings.setup-code")
        see("phone.home.screen")
        gone(Self.connection)
        openConnection()
        bring("phone.settings.developer-disclosure", on: Self.connection)
        tap("phone.settings.developer-disclosure")
        bring("phone.settings.server-url", on: Self.connection)
        read("phone.settings.server-url", "== 'https://ironroad-dev.fly.dev'", of: "value")
    }

    /// START to paid, on the real app and a real server:
    /// `tools/qa/check_train.py phone --routine r-legs-a --test IronroadJourneyTests/testALiftFromStartToPaid`.
    func testALiftFromStartToPaid() async throws {
        continueAfterFailure = false
        let server = try PracticeServer()
        open("--ironroad-home-first")
        try server.connect(app)
        tap("phone.navigation.train")
        see("chooser.press", 20)
        app.tickRoutine("r-legs-a")
        // Pressed again its tick comes off, and START waits.
        app.routineRow("r-legs-a").tap()
        XCTAssertFalse(app.buttons["chooser.press"].firstMatch.isEnabled, "START began a routine that was not ticked")
        app.tickRoutine("r-legs-a")
        startWorkout()
        read("train.exercise.name", "== 'Squat'")
        log(8, rows: 1)
        allowAlerts()
        keepToTheSets()
        for row in 2...4 { log(6, rows: row) }
        // Heavier than ever, and one more of them.
        tap("train.weight")
        tap("train.weight.more")
        log(7, rows: 5)
        // The superset, with no rest between its two, and the rest of the routine: Hevy's
        // copy below has every set of it.
        nextExercise()
        for round in 1...3 {
            log(8, rows: round - 1)
            log(12, rows: round)
        }
        for count in [12, 6, 15] {
            nextExercise()
            for row in 1...3 { log(count, rows: row) }
        }
        // The first one again, from the foot of the list. A set put right, and put
        // back, is still one set, and the server pays what is shown.
        tapInView("train.exercise.finished")
        rows(are: 5)
        for count in [9, 8] {
            tap("train.correct")
            rows(are: 4)
            log(count, rows: 5)
        }
        // Taken out by mistake and put back, it is the same set, and paid once too.
        tap("train.block")
        tap("train.kind.remove")
        tap("train.set.put-back")
        rows(are: 5)
        tap("train.finish")
        see("train.finish.save")
        let shown = try XCTUnwrap(Int(settled("train.finish.total").filter(\.isNumber)))
        tap("train.finish.save")
        // Let the skills and level banners finish before comparing with the saved estimate.
        read("train.finish.caption", "== 'XP'", 40)
        XCTAssertFalse(app.buttons["Close"].exists, "The result covered its own finish")
        photograph("practice-pour")
        let endings = NSPredicate(format: "identifier IN {'train.finish.chest', 'train.finish.done'}")
        let next = app.buttons.matching(endings).firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 60), "The skills did not finish")
        XCTAssertEqual(Int(words("train.finish.total").filter(\.isNumber)), shown)
        photograph("practice-collected")
        let openedChest = next.identifier == "train.finish.chest"
        if openedChest {
            tap("train.finish.chest", until: !element("train.finish.total").exists)
            see("phone.outcome.reward-done")
            photograph("practice-chest-opened")
            tap("phone.outcome.reward-done")
        } else {
            tap("train.finish.done", until: !element("train.finish.page").exists)
        }
        gone("train.finish.page")
        see("train.page")
        gone("train.bar")
        try await server.check(ironroad: 1, hevy: 0, shown: shown, chestOpened: openedChest)

        // Nothing tells of it again, now or at the next opening, and the Log has the same total.
        let notice = button("phone.outcome.banner.open"), close = app.buttons["Close"].firstMatch
        XCTAssertFalse(notice.waitForExistence(timeout: 4) || close.exists, "It was shown again")
        open("--ironroad-home-first")
        see("phone.home.screen", 20)
        XCTAssertFalse(button("phone.outcome.banner.open").waitForExistence(timeout: 8) || app.buttons["Close"].exists, "It was shown again at the next opening")
        XCTAssertTrue(app.homeSays(shown), "Home does not have its \(shown) XP")
        openTheLog()
        theLogSays(shown)
        photograph("practice-log-after-pour")
        let level = try app.totalLevel()
        tap("phone.navigation.train")

        // Hevy's own copy of it is paid nothing and is not in the Log.
        try await server.sendHevysCopy()
        try await server.check(ironroad: 1, hevy: 0, shown: shown, level: level)
        tap("phone.navigation.adventure-log")
        let logged = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'phone.workout.row.ironroad-'"))
        let row = logged.firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "It is not in the Log")
        XCTAssertEqual(logged.count, 1)

        // Deleted, it takes its XP with it.
        row.swipeLeft()
        let delete = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'phone.workout.delete.ironroad-' OR label == 'Delete'")).firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()
        // It says what is lost first.
        see("phone.workout.deletion.xp", 20)
        tap("phone.workout.deletion.confirm")
        XCTAssertTrue(row.waitForNonExistence(timeout: 20), "It is still in the Log")
        try await server.check(ironroad: 0, hevy: 0, shown: 0)

        // Hevy is switched off on the server, not only on the page, and comes back on.
        let isOff = NSPredicate(format: "label CONTAINS 'Off since'")
        for off in [true, false] {
            open("--ironroad-home-first")
            let hevy = app.switches["phone.settings.hevy.toggle"].firstMatch
            tap("phone.navigation.settings")
            tap("phone.settings.connectors")
            tap("phone.settings.hevy")
            see("phone.settings.hevy.toggle", 20)
            XCTAssertEqual(isOff.evaluate(with: hevy), !off, "The server did not keep the switch")
            flip("phone.settings.hevy.toggle", on: "phone.settings.hevy.screen", until: isOff.evaluate(with: hevy) == off)
        }
    }

    /// An iPhone that is updated in the middle of everything: connected by the app of the release before, with one
    /// workout saved while there was no signal and another under way.
    /// `tools/qa/check_train.py journeys testAnUpdateInTheMiddle --before <that release's Ironroad.app>`.
    func testAnUpdateInTheMiddle() async throws {
        continueAfterFailure = false
        let server = try PracticeServer()
        try await server.installTheAppBefore()
        open("--ironroad-home-first")
        try server.connect(app)
        tap("phone.navigation.train")
        see("chooser.press", 20)
        app.tickRoutine("r-legs-a")
        startWorkout()
        log(8, rows: 1)
        allowAlerts()
        keepToTheSets()
        log(6, rows: 2)
        tap("train.finish")
        see("train.finish.save")
        let shown = try XCTUnwrap(Int(settled("train.finish.total").filter(\.isNumber)))
        try await server.stop()
        tap("train.finish.save")
        see("train.finish.saved", 15)
        tap("train.finish.done")
        see("chooser.press", 20)
        app.tickRoutine("r-legs-a")
        tap("chooser.press")
        see("train.workout", 20)
        log(8, rows: 1)
        photograph("update-1 before")
        app.terminate()

        // The new app is still connected and has both. What was under way goes on.
        try await server.updateTheApp()
        open("--ironroad-home-first")
        tap("train.bar")
        if element("train.rest-road").waitForExistence(timeout: 4) { tap("train.road.back") }
        rows(are: 1)
        log(6, rows: 2)
        photograph("update-2 after")
        // What waited is sent by itself, and paid what the app before it had shown.
        app.terminate()
        try await server.start()
        open("--ironroad-home-first")
        see("phone.home.screen", 20)
        XCTAssertTrue(app.homeSays(shown), "What was saved before the update is not on Home")
        try await server.check(ironroad: 1, shown: shown)
        photograph("update-3 paid")
    }

    /// Rests on the real app and a real server, with short ones:
    /// `tools/qa/check_train.py phone --routines tools/qa/practice/short-rests.json --test IronroadJourneyTests/testRestsOnTheRoad`.
    func testRestsOnTheRoad() throws {
        let server = try PracticeServer()
        open("--ironroad-home-first")
        try server.connect(app)
        tap("phone.navigation.train")
        startWorkout()
        // The sets, and then by itself the road, with the next set on it.
        log(8, rows: 1)
        allowAlerts()
        see("train.rest-road")
        rows(are: 0)
        seeWords("Set 2 of 3")
        // One tap there logs one set, and its rest has the road again.
        tap("train.rep.8")
        seeWords("Set 3 of 3")
        see("train.rest-road")
        // Left for the sets, they stay through the next rest, until its clock is tapped.
        keepToTheSets()
        see("train.rest-bar")
        rows(are: 2)
        log(8, rows: 3)
        check(!element("train.rest-road").waitForExistence(timeout: 4), "The road opened over sets that were chosen")
        tap("train.rest")
        see("train.rest-road")
        seeWords("Set 1 of 2")
        read("train.road.advice", "CONTAINS '27.5 in'")
        // Closed in the middle of the longer rest, it comes back to the same one.
        tap("train.rep.10")
        seeWords("Set 2 of 2")
        read("train.road.line", "CONTAINS 'Elbows in'", 15)
        let left = secondsLeft()
        app.terminate()
        app.launch()
        tap("train.bar")
        see("train.rest-road")
        read("train.road.line", "CONTAINS 'Elbows in'")
        let now = secondsLeft()
        check(now < left && now > left - 40, "\(left) seconds were left, and then \(now)")
        // The last of it, the hold, and then START NOW ends the rest before a run.
        tap("train.rep.10")
        read("train.road.name", "CONTAINS 'Mobility Flow'")
        tap("train.hold.type")
        // Ten seconds of it.
        tap("train.rep.10")
        read("train.road.name", "CONTAINS 'Running'")
        tap("train.start-now")
        gone("train.rest-road")
        check(!element("train.rest").exists, "The rest goes on beside the run")
        // It runs on its moving road, and the same clock goes on in the set's card.
        see("train.set-road")
        read("train.time", "MATCHES '.*0:0[2-9].*'")
        tap("train.set-road.shrink")
        gone("train.set-road")
        read("train.time", "MATCHES '.*0:(0[3-9]|[1-5][0-9]).*'")
        tap("train.set-road.open")
        see("train.set-road")
        tap("train.done")
        see("train.rest-road")
        seeWords("2 of 2")
    }

    /// Five holds of ten seconds with 20 s of rest between them:
    /// `tools/qa/check_train.py phone --routines tools/qa/practice/holds.json --test IronroadJourneyTests/testAHoldLogsItself`.
    func testAHoldLogsItself() throws {
        let server = try PracticeServer()
        open("--ironroad-home-first")
        try server.connect(app)
        tap("phone.navigation.train")
        startWorkout()
        // One tap, and nothing more.
        tap("train.hold.start")
        seeWords("Get into place")
        read("train.hold.left", "MATCHES '0:0[1-9]'", 8)
        gone("train.hold", 14)
        allowAlerts()
        keepToTheSets()
        see("train.rest-bar")
        holds(are: ["10"])
        // START takes no press for a second after a set is logged, so it is pressed until the ring is there.
        // Fifteen seconds more.
        tap("train.hold.start", until: element("train.hold").exists)
        tap("train.hold.longer")
        read("train.hold.left", "MATCHES '0:(1[1-9]|2[0-4])'")
        gone("train.hold", 30)
        holds(are: ["10", "25"])
        // A false start logs nothing. A Stop logs what was held.
        tap("train.hold.start", until: element("train.hold").exists)
        seeWords("Get into place")
        tap("train.hold.stop", until: !element("train.hold").exists)
        holds(are: ["10", "25"])
        tap("train.hold.start", until: element("train.hold").exists)
        read("train.hold.left", "MATCHES '0:0[4-6]'", 14)
        tap("train.hold.stop")
        gone("train.hold")
        rows(are: 3)
        let stopped = finished().last ?? []
        check(stopped.contains { Int($0).map((4...8).contains) == true }, "\(stopped) is logged of a hold stopped at five")
        // Begun from the road, and the app closed until after its end.
        tap("train.rest")
        see("train.rest-road")
        tap("train.hold.start", until: element("train.hold").exists)
        see("train.hold.longer")
        gone("train.rest-road")
        app.terminate()
        Thread.sleep(forTimeInterval: 10)
        app.launch()
        tap("train.bar")
        if element("train.rest-road").waitForExistence(timeout: 4) { tap("train.road.back") }
        check(!element("train.hold").exists, "The hold is still going")
        rows(are: 4)
        check(finished().last?.contains("10") == true, "\(finished()) are logged")
        // The last, by its seconds.
        tap("train.hold.type")
        tap("train.rep.15")
        rows(are: 5)
        check(finished().last?.contains("15") == true, "\(finished()) are logged")
    }

    /// Every figure in each finished row: the set's number, last time's, its own and its XP. The last row is one button.
    /// Read from one picture of the screen, because the clocks change it between two questions.
    private func finished() -> [[String]] {
        guard let screen = try? app.snapshot() else { return [] }
        var rows: [CGRect] = [], figures: [(place: CGRect, words: [String])] = [], left: [any XCUIElementSnapshot] = [screen]
        while let one = left.popLast() {
            left += one.children.reversed()
            if one.identifier == "train.row.logged" { rows.append(one.frame) }
            if one.elementType == .staticText || one.identifier == "train.undo" {
                figures.append((one.frame, one.label.components(separatedBy: ", ")))
            }
        }
        // The row's identifier stands behind its figures and not round them.
        return rows.map { row in
            figures.filter { row.contains(CGPoint(x: $0.place.midX, y: $0.place.midY)) }.flatMap(\.words)
        }
    }

    private func holds(are seconds: [String], line: UInt = #line) {
        rows(are: seconds.count, line: line)
        guard !isLost else { return }
        let logged = finished()
        check(zip(logged, seconds).allSatisfy { $0.contains($1) }, "\(logged) are logged, not \(seconds)", line: line)
    }

    /// Of the rest, as the road's clock says.
    private func secondsLeft() -> Int {
        let parts = words("train.rest").split(separator: ":").compactMap { Int($0) }
        check(parts.count == 2, "The clock reads \(parts)")
        return parts.count == 2 ? parts[0] * 60 + parts[1] : 0
    }

    /// The app closed before the result came: the pour is owed, and plays once in the result's own page.
    /// Run like the one above.
    func testTheAppClosedBeforeTheResult() async throws {
        continueAfterFailure = false
        let server = try PracticeServer()
        open("--ironroad-home-first")
        try server.connect(app)
        tap("phone.navigation.train")
        see("chooser.press", 20)
        app.tickRoutine("r-legs-a")
        startWorkout()
        log(8, rows: 1)
        allowAlerts()
        keepToTheSets()
        for row in 2...4 { log(6, rows: row) }
        tap("train.finish")
        see("train.finish.save")
        let shown = try XCTUnwrap(Int(settled("train.finish.total").filter(\.isNumber)))
        try await server.stop()
        tap("train.finish.save")
        see("train.finish.saved", 15)
        app.terminate()
        try await server.start()
        // The app sends it first, so its result comes as a notice, or opens by itself.
        open("--ironroad-home-first")
        let total = element("train.finish.total")
        for _ in 1...20 where !total.exists {
            // Its middle: a level-up's rays count as part of the notice, and a touch there goes to the tab behind.
            let notice = button("phone.outcome.banner.open"), next = app.buttons["Continue"].firstMatch
            if notice.exists { notice.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).tap() }
            if next.exists { next.tap() }
            _ = total.waitForExistence(timeout: 2)
        }
        XCTAssertTrue(total.exists, "The pour it was owed did not come")
        photograph("practice-owed-pour")
        tap("train.finish.total")
        seeEither("train.finish.chest", "train.finish.done")
        XCTAssertEqual(Int(words("train.finish.total").filter(\.isNumber)), shown)
        app.buttons["Close"].firstMatch.tap()
        // From the Log it is the result's own page, with nothing left to pour.
        openTheLog()
        theLogSays(shown)
        tapFirst("phone.workout.row.ironroad-")
        tap("phone.workout.view-result")
        XCTAssertTrue(app.buttons["Close"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(total.waitForExistence(timeout: 2), "It poured again")
    }

    /// A workout with no signal: the app closed part way, finished, and sent
    /// once there is signal again.
    func testAWorkoutWithNoSignalIsKeptAndThenSent() {
        open("--ironroad-ui-smoke", "--ironroad-train-fixture", "--ironroad-train-answer", "none")
        tap("phone.navigation.train")
        startWorkout()
        // Looking along the counts and back logs nothing.
        see("train.rep.8")
        if !isLost {
            let here = button("train.rep.8").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            // 8 is near the left edge, so both ends of the drag are to its right: one off the screen moves nothing.
            let place = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: here.screenPoint.x + 180, dy: here.screenPoint.y))
            let along = place.withOffset(CGVector(dx: -120, dy: 0))
            place.press(forDuration: 0.05, thenDragTo: along, withVelocity: .slow, thenHoldForDuration: 0.3)
            along.press(forDuration: 0.05, thenDragTo: place, withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        rows(are: 0)
        log(8, rows: 1)
        keepToTheSets()
        for count in 2...3 { log(8, rows: count) }
        see("train.rest-bar")
        tap("train.undo")
        rows(are: 2)
        gone("train.rest-bar")
        let before = words("train.weight")
        tap("train.weight")
        tap("train.weight.more")
        read("train.weight", "!= '\(before)'")
        log(8, rows: 3)
        let total = settled("train.total")

        let again = ["--ironroad-ui-smoke", "--ironroad-demo-world", "--ironroad-train-fixture", "--ironroad-train-keeps",
                     "--ironroad-train-answer"]
        open(again + ["none"])
        tap("train.bar")
        see("train.workout")
        rows(are: 3)
        read("train.total", "== '\(total)'")
        tap("train.finish")
        see("train.finish.save")
        tap("train.finish.keep-going", until: !element("train.finish.page").exists)
        rows(are: 3)
        tap("train.finish")
        tap("train.finish.discard", until: element("train.panel.discard").exists)
        tap("train.discard.keep", until: !element("train.panel.discard").exists)
        tap("train.finish.save")
        see("train.finish.saved", 15)
        see("train.finish.note")
        tap("train.finish.done", until: !element("train.finish.page").exists)
        gone("train.bar")
        tap("phone.navigation.adventure-log")
        see("train.unsent.words")
        check(!button("train.unsent.remove").exists, "One that only waits can be removed")

        open(again + ["pending"])
        tap("phone.navigation.adventure-log")
        see("phone.adventure-log.screen")
        gone("train.unsent.words", 20)
        check(!button("train.bar").exists, "The workout is still going")
    }

    func testPlanningAWeek() {
        let forecast = ["--ironroad-ui-smoke", "--ironroad-demo-world"]
        // A past swim, found by its name and planned again.
        open(forecast + ["--ironroad-xp-forecast-demo=repeat"])
        tap("phone.navigation.home")
        tapInView("phone.home.forecast.toggle")
        tapInView("phone.home.forecast.set-up")
        see("phone.forecast.plan")
        tapInView("phone.forecast.plan.add")
        see("chooser")
        photograph("The routines while planning")
        let search = app.textFields["chooser.search"].firstMatch
        check(search.waitForExistence(timeout: 10), "There is no search")
        if !isLost {
            search.tap()
            search.typeText("swim")
            photograph("The search with the keyboard up")
        }
        tap("chooser.row.past.activity:activity-health-5f1d2c3b-4a59-4e6f-8a7b-9c0d1e2f3a4b")
        tap("chooser.press")
        see("phone.forecast.plan.repeats")
        // It is in the week already. The first way out plays what it will bring.
        tap("phone.panel.back")
        tap("phone.forecast.reveal.continue", until: !element("phone.forecast.reveal.continue").exists)
        see("phone.home.forecast.session.plan-swim")

        open(forecast + ["--ironroad-xp-forecast-demo=mid", "--ironroad-xp-forecast-changed-routine=plan-03"])
        tap("phone.navigation.home")
        tapInView("phone.home.forecast.toggle")
        // A lift without a weight has no XP until it is given one.
        tapInView("phone.forecast.day.9")
        tapInView("phone.home.forecast.breakdown")
        see("phone.forecast.session")
        tapInView("phone.forecast.session.gaps.F1D60854")
        see("phone.forecast.sets")
        let unweighed = words("phone.forecast.sets.xp")
        tap("phone.forecast.sets.kg.0")
        for _ in 0..<2 { tap("phone.forecast.sets.more") }
        read("phone.forecast.sets.xp", "!= '\(unweighed)'")
        tap("phone.panel.back")
        see("phone.forecast.session")
        tap("phone.panel.back")
        // A routine changed in Hevy since it was planned is taken in.
        tapInView("phone.home.forecast.edit")
        see("phone.forecast.plan")
        tap("phone.forecast.plan.day.8")
        tapInView("phone.forecast.plan.update")
        gone("phone.forecast.plan.update")
        see("phone.forecast.plan.remove")
        tap("phone.forecast.plan.week.next")
        see("phone.forecast.plan.day.12")
        tapInView("phone.forecast.plan.compare")
        see("phone.forecast.compare")
        tap("phone.panel.back")
        see("phone.forecast.plan.day.12")
        // Another tab is a way out too. The plan is still there after, and Back plays nothing a second time.
        tap("phone.navigation.skills")
        tap("phone.forecast.reveal.continue", until: !element("phone.forecast.reveal.continue").exists)
        tap("phone.navigation.home")
        see("phone.forecast.plan.day.12")
        tap("phone.panel.back")
        tapInView("phone.home.forecast.month")
        see("phone.forecast.month.day.10-31")
        tap("phone.forecast.month.period.next")
        see("phone.forecast.month.day.11-30")

        // What the server will not take is said at once, on both ways to change the week.
        open(forecast + ["--ironroad-xp-forecast-demo=mid", "--ironroad-xp-forecast-nudge=trainingDay:2026-10-08:plan-03",
                         "--ironroad-xp-forecast-refuses-changes"])
        see("phone.forecast.session")
        tapFirst("phone.forecast.session.exercise.")
        tap("phone.forecast.sets.reps.0")
        tap("phone.forecast.sets.more")
        tap("phone.panel.back")
        dismissAlert("A set that was not saved")
        tap("phone.panel.back")
        tapInView("phone.home.forecast.edit")
        tapInView("phone.forecast.plan.add-another")
        see("chooser")
        if !isLost { app.routineRow("r-hills").tap() }
        tap("chooser.press")
        dismissAlert("A routine that was not added")
    }

    func testTheLogAChestAndTheForge() {
        open("--ironroad-ui-smoke", "--ironroad-demo-activity-receipts", "--ironroad-new-best-review", "--ironroad-energy-debt-review")
        tap("phone.navigation.adventure-log")
        see("phone.adventure-log.screen")
        // A workout, where its XP came from, and its new best.
        tapRow("Full body")
        see("phone.workout.new-best.2")
        seeWords("-106 Energy")
        tapInView("phone.workout.skill-tile.back")
        see("phone.workout.skill-sources")
        tap("phone.workout.skill-source.exercise-2")
        seeWords("EXERCISE 3")
        tap("phone.panel.back")
        see("phone.workout.skill-sources")
        tap("phone.panel.back")
        tapInView("phone.workout.new-best.2")
        see("phone.workout.set.0.new-best")
        tap("phone.panel.back")
        see("phone.workout.new-best.2")
        // Its forge plays again, and ends back on the same page.
        for _ in 0..<8 where !element("phone.workout.details").exists { app.swipeUp() }
        tapInView("phone.workout.details")
        tapInView("phone.workout.forge-again")
        tap("phone.forge.advance")
        read("phone.forge.advance", "== 'Done'", 20)
        tap("phone.forge.advance")
        gone("phone.forge.advance")
        see("phone.workout.forge-again")
        tap("phone.panel.back")
        // Whether two recordings are one workout is asked, and answered once.
        tapRow("Leg day")
        tapInView("activity-question-separate")
        gone("activity-question-separate")
        tap("phone.panel.back")
        tapRow("Walking")
        see("activity-receipt-working-total")
        tap("phone.panel.back")
        for (tab, page) in [("lifts", "phone.log.lifts"), ("collections", "phone.item-log.screen"),
                            ("collections", "phone.pets.screen"), ("workouts", "phone.adventure-log.screen")] {
            tap("phone.adventure-log.tab.\(tab)")
            see(page)
        }

        // A chest left while it opens still shows what it held.
        open("--ironroad-ui-smoke", "--ironroad-demo-drop-log", "--ironroad-demo-drop-delay=5")
        tap("phone.workout.drop.demo-legs")
        see("phone.outcome.sealed-reward.open")
        check(!app.staticTexts["LESSER LAMP"].exists, "A shut chest says what it holds")
        tap("phone.outcome.sealed-reward.open")
        tap("phone.panel.back")
        gone("phone.adventure-log.drop", 4)
        see("phone.adventure-log.drop", 15)
        seeWords("LESSER LAMP")
        tap("phone.outcome.reward-done")
        gone("phone.adventure-log.drop")
        check(!button("phone.workout.drop.demo-legs").exists, "An opened chest is still on its row")
        tapRow("Leg day")
        check(app.navigationBars["Workout"].waitForExistence(timeout: 5), "The row no longer opens its workout")

        open("--ironroad-ui-smoke", "--ironroad-demo-forge")
        tap("phone.forge.advance")
        read("phone.forge.advance", "== 'View rewards'", 20)
        seeWords("+12")
        tap("phone.forge.advance")
        gone("phone.forge.advance")
        seeWords("31 Kinetics")
    }

    func testTheBagTheKitAndALamp() {
        // The lamp's first answer is lost on the way, as on a bad signal, and the app is
        // as slow to draw as a hot or busy one, which must still hear the finger lift.
        open(["--ironroad-ui-smoke", "--ironroad-inventory-review", "--ironroad-lamp-ritual-review", "--ironroad-demo-inventory"],
             ["IRONROAD_LAMP_REVIEW_LOSE_FIRST_REPLY": "1", "IRONROAD_LAMP_REVIEW_SLOW": "0.05"])
        see("phone.inventory.slot.2")
        if !isLost { held("kinetics").press(forDuration: 0.01, thenDragTo: element("phone.inventory.slot.15")) }
        holds("kinetics.8", in: 15)
        openTheLamp()
        tap("phone.lamp.ritual.skill.quads")
        see("phone.lamp.ritual.hold")
        // A brush of the button spends nothing, and neither does a finger that slides off it.
        if !isLost {
            let hold = element("phone.lamp.ritual.hold")
            hold.press(forDuration: 0.3)
            hold.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
                forDuration: 0.4, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)),
                withVelocity: .fast, thenHoldForDuration: 3)
        }
        see("phone.lamp.ritual.hold")
        check(!element("phone.lamp.ritual.reveal").exists, "A short press spent the lamp")
        holdTheLamp()
        see("phone.lamp.ritual.check-result")
        tap("phone.lamp.ritual.done")
        // The lamp is not lost with the answer, and is not spent twice.
        openTheLamp()
        tap("phone.lamp.ritual.check-result")
        see("phone.lamp.ritual.result")
        tap("phone.lamp.ritual.rub-another")
        holdTheLamp()
        see("phone.lamp.ritual.result")
        gone("phone.lamp.ritual.check-result")

        open("--ironroad-ui-smoke", "--ironroad-inventory-review", "--ironroad-mixing-review", "--ironroad-kit-review",
             "--ironroad-review-art-slots", "--ironroad-demo-inventory")
        choose("equip", for: "bag:plate_cuirass")
        check(held("bag:strongmans_harness").waitForExistence(timeout: 10), "What was worn did not come back to the bag")
        check(!held("bag:plate_cuirass").exists, "The cuirass is worn and still in the bag")
        choose("use", for: "bag:creatine_salts")
        see("phone.inventory.mix.selection")
        touch(held("bag:whey_shake"), "The whey shake")
        see("phone.inventory.mix.result")
        check(held("bag:creatine_shake").waitForExistence(timeout: 5), "Mixing made nothing")
        choose("examine", for: "bag:wood_axe")
        see("event.bag-item")
        tap("phone.panel.back")
        // Taken off, it is in the bag again.
        tap("phone.navigation.worn-equipment")
        see("phone.equipment.screen")
        touch(element("phone.equipment.slot.body"), "The body slot")
        tap("phone.navigation.inventory")
        check(held("bag:plate_cuirass").waitForExistence(timeout: 10), "The cuirass was taken off and is not in the bag")
    }

    func testTheDiariesAndAVisitor() {
        // A finished diary and a visitor at once: both are seen, in either order.
        open(["--ironroad-ui-smoke", "--ironroad-visitor-qualification"], ["IRONROAD_VISITOR_QUALIFICATION": "diary-overlap"])
        seeEither("phone.diary.celebration", "event.arrival")
        let diaryCameFirst = element("phone.diary.celebration").exists
        if diaryCameFirst { closeTheDiary() }
        see("event.arrival")
        tap("event.continue")
        see("event.challenge")
        tap("event.continue")
        if !diaryCameFirst { closeTheDiary() }
        see("event.board")
        photograph("12-after-diary")
        tap("phone.navigation.skills")
        see("phone.skills.screen")
        tap("phone.navigation.quests")
        see("event.board")
        tap("notice-board.tab-switch.achievements")
        see("notice-board.achievements")

        open(["--ironroad-ui-smoke", "--ironroad-diaries-review-shell", "--ironroad-diaries-review-achievements"])
        see("notice-board.achievements.total")
        tap("notice-board.diary-row.barbell")
        see("notice-board.diary-page.barbell")
        tapInView("notice-board.diary-task.barbell.hard.bench-150pc")
        see("notice-board.diary-sheet")
        let example = words("notice-board.diary-sheet.example")
        tap("notice-board.diary-sheet.more.1")
        read("notice-board.diary-sheet.example", "!= '\(example)'")

        open(["--ironroad-ui-smoke", "--ironroad-diary-celebration-review"],
             ["IRONROAD_DIARY_CELEBRATION_REVIEW_KIND": "tier", "IRONROAD_DIARY_CELEBRATION_REVIEW_MS": "live",
              "IRONROAD_DIARY_CELEBRATION_REVIEW_CLAIM": "succeed"])
        see("phone.diary.celebration.continue", 15)
        // Continue is drawn before it answers. A tap before then only skips the opening.
        let next = element("phone.diary.celebration.continue"), chest = element("phone.diary.chest.open")
        for _ in 0..<6 where !isLost && next.exists && !chest.exists {
            touch(next, "Continue")
            _ = chest.waitForExistence(timeout: 3)
        }
        tap("phone.diary.chest.open")
        see("phone.diary.chest.added")
        tap("phone.diary.chest.continue")
        gone("phone.diary.chest.continue")
    }

    /// The 3D road, the chart opened from it, and a walk begun on the chart.
    func testTheChartOnTheRoad() {
        open("--ironroad-ui-smoke", "--ironroad-demo-world", "--ironroad-journey-view", "--ironroad-demo-journey-leg=8")
        see("phone.vista.purse", 30)
        tap("phone.vista.chart")
        see("phone.route-map.screen")
        tap("phone.route-map.zoom-in")
        see("phone.route-map.zoom-150")
        tap("phone.route-map.fit")
        see("phone.route-map.zoom-100")
        tap("phone.route-map.close")
        gone("phone.route-map.screen")
        // Where they stood, with the chart to open again.
        tap("phone.vista.chart", until: element("phone.route-map.screen").exists)
        touch(element("phone.route-map.node.shallows"), "The next stop")
        tap("phone.route-map.walk")
        gone("phone.route-map.screen")
        see("phone.vista.purse")

        // On a device that is too hot, after three weeks away: a finished picture, and it stands still.
        open(["--ironroad-ui-smoke", "--ironroad-demo-world", "--ironroad-journey-view", "--ironroad-demo-journey-leg=8",
              "--ironroad-journey-heat=3"], ["IRONROAD_DEMO_IDLE_DAYS": "21"])
        see("phone.vista.purse", 30)
        guard !isLost else { return }
        var (last, now) = ([UInt8](), middleOfTheScreen())
        for _ in 0..<20 where now != last || Set(now).count < 20 {
            Thread.sleep(forTimeInterval: 2)
            (last, now) = (now, middleOfTheScreen())
        }
        check(now == last, "The road never stood still")
        check(Set(now).count >= 20, "What stands still is no picture of the road")
        photograph("the-road-too-hot")
    }

    func testFriendsAndTheGuide() {
        // XCUITest considers the controls idle before the off-main painter
        // has decoded the outfit. Let the picture arrive before capturing.
        func portrait(_ name: String) {
            Thread.sleep(forTimeInterval: 0.8)
            photograph(name)
        }
        open("--ironroad-ui-smoke", "--ironroad-demo-world", "--ironroad-open=friends/name/rival")
        tap("friends.name.not-now")
        let row = "phone.friends.player.0"
        see(row)
        let before = element(row).frame.midY
        tap(row)
        let tabs = ["friends.profile.levels", "friends.profile.gear"]
        see("friends.profile.gear")
        let frames = tabs.map { element($0).frame }
        photograph("friend-levels")
        tap("friends.profile.gear")
        see("friends.gear.equipment")
        check(tabs.map { element($0).frame } == frames, "Switching to Gear moved the profile tabs")
        gone("friends.gear.head")
        portrait("friend-avatar")
        tap("friends.gear.equipment")
        tap("friends.gear.head")
        seeWords("Abbey Cowl")
        photograph("friend-equipment")
        tap("friends.gear.avatar")
        gone("friends.gear.head")
        tap("friends.profile.levels")
        gone("friends.gear.equipment")
        check(tabs.map { element($0).frame } == frames, "Returning to Levels moved the profile tabs")
        tap("phone.panel.back")
        see(row)
        check(abs(element(row).frame.midY - before) < 2, "Back moved the ranking")

        tapInView("phone.friends.player.1")
        tap("friends.profile.gear")
        see("friends.gear.avatar")
        portrait("friend-axe")
        tap("phone.panel.back")

        tapInView("phone.friends.player.-1")
        tap("friends.profile.gear")
        see("friends.gear.avatar")
        portrait("own-avatar")
        tap("friends.gear.equipment")
        tap("friends.gear.weapon")
        seeWords("Ironbound Barbell")
        photograph("own-equipment")
        tap("phone.panel.back")

        tapInView("phone.friends.player.-2")
        tap("friends.profile.gear")
        see("friends.gear.avatar")
        portrait("rival-avatar")
        tap("friends.gear.equipment")
        see("friends.rival.gear.head")
        check(!app.staticTexts["You both need gear you can wager."].exists, "An empty kit asked for a wager")
        photograph("rival-equipment")
        tap("phone.panel.back")
        tap("phone.navigation.skills")
        tap("phone.skills.fitness")
        see("phone.fitness.guide")
        see("phone.fitness.gear")
        portrait("combat-armour")
        tap("phone.fitness.gear")
        check(button("phone.fitness.gear").label == "Show gear", "Combat did not hide the kit")
        portrait("combat-hidden")
        tap("phone.fitness.gear")
        check(button("phone.fitness.gear").label == "Hide gear", "Combat did not restore the kit")
        tap("phone.fitness.close")
        gone("phone.fitness.guide")
        tap("phone.navigation.settings")
        bring("phone.settings.wiki", on: Self.settings)
        tap("phone.settings.wiki")
        see("phone.wiki.index")
        bring("phone.wiki.topic.fitness", on: "phone.wiki.index")
        tap("phone.wiki.topic.fitness")
        see("phone.wiki.article.fitness")
        tap("phone.wiki.back")
        tap("phone.panel.back")
        see(Self.settings)

        // The first item changes the portrait path even if it is only a ring.
        for (sample, slot, name) in [("first-find", "ring", "Lotus Ring"),
                                     ("barbell", "weapon", "Ironbound Barbell")] {
            open("--ironroad-ui-smoke", "--ironroad-open=friends/rival/\(sample)")
            tapInView("phone.friends.player.-2")
            tap("friends.profile.gear")
            see("friends.gear.avatar")
            portrait("rival-\(sample)")
            tap("friends.gear.equipment")
            tap("friends.rival.gear.\(slot)")
            seeWords(name)
        }
    }

    /// Every tab, a den, Settings and a turn of a fight.
    /// A release runs this one: nothing in it needs a server.
    func testTheMapAFightAndSettings() {
        open("--ironroad-ui-smoke", "--ironroad-demo-world", "--ironroad-demo-journey-leg=8")
        see("phone.map.avatar")
        // There is no server here: that it says so shows that the den was reached.
        touch(element("phone.map.node.moor"), "The den")
        seeEither("phone.fight.failed", "phone.fight.encounter")
        tap(app.buttons["Dismiss"].firstMatch, "Dismiss")
        gone("phone.fight.failed")
        for (tab, page) in [("home", "phone.home.screen"), ("inventory", "phone.inventory.screen"),
                            ("worn-equipment", "phone.equipment.screen"), ("adventure-log", "phone.adventure-log.screen"),
                            ("quests", "notice-board.achievements"), ("friends", "phone.friends.screen"), ("skills", "phone.skills.screen")] {
            tap("phone.navigation.\(tab)")
            see(page)
        }
        tap("phone.skills.chest")
        see("phone.skill.chest.detail")
        // The Map is the world, under every page.
        tap("phone.navigation.map")
        gone("phone.shell.overlay")
        tap("phone.navigation.settings")
        see(Self.settings)
        for (row, page) in [("body-mass", "phone.body-mass.screen"), ("notifications", "phone.settings.notifications.screen"),
                            ("wiki", "phone.wiki.index"), ("privacy", "phone.settings.privacy.screen"),
                            ("whats-new", "phone.settings.whats-new.screen")] {
            bring("phone.settings.\(row)", on: Self.settings)
            tap("phone.settings.\(row)")
            see(page)
            tap("phone.panel.back")
            gone(page)
        }
        photograph("03-settings-lower")
        // A swipe from the screen's edge goes back a page at a time, and no further than the list.
        bring("phone.settings.connectors", on: Self.settings, isAbove: true)
        tap("phone.settings.connectors")
        tap("phone.settings.workout-diagnostics")
        see("phone.settings.workout-diagnostics.screen")
        swipeBack()
        gone("phone.settings.workout-diagnostics.screen")
        see("phone.settings.connectors.screen")
        swipeBack()
        gone("phone.settings.connectors.screen")
        see(Self.settings)
        swipeBack()
        see(Self.settings)
        // A tab tapped again closes its page, and the world is under it.
        tap("phone.navigation.settings")
        gone("phone.shell.overlay")

        open("--ironroad-ui-smoke", "--ironroad-demo-fight")
        see("phone.fight.screen")
        check(!button("phone.navigation.map").exists, "The Map can be opened in a fight")
        let turn = words("phone.fight.turn")
        // The heavy blow that opens the fight takes more than all 180 health, and a guard stops 22 of it. This stops it whole.
        see("phone.fight.hand")
        if !isLost { element("phone.fight.hand").swipeLeft() }
        tap("phone.fight.card.prayer-stone_skin")
        tap("phone.fight.end-turn")
        read("phone.fight.turn", "!= '\(turn)'")
        tap("phone.navigation.bag")
        see("phone.fight.bag")
    }

    /// What Settings does more rarely: a weight the server will not take, the pause, and a source switched off
    /// and on. The day's full run has this one, and no release waits for it.
    func testARefusedWeightThePauseAndTheSources() {
        // Sent when it was recorded and again as the page opened, and refused both times.
        open("--ironroad-ui-smoke", "--ironroad-body-weight-refused-proof")
        seeWords("Sent: 2")
        tap("phone.body-mass.retry")
        seeWords("Sent: 3")
        see("phone.body-mass.discard")
        tap("phone.body-mass.discard")
        gone("phone.body-mass.discard")
        seeWords("Sent: 3")

        // Paused in Settings, and resumed from the curtain.
        open("--ironroad-pause-curtain-shell-proof")
        tap("phone.navigation.settings")
        flip("phone.settings.decay.toggle", on: Self.settings, until: app.switches["phone.settings.decay.toggle"].firstMatch.value as? String == "1")
        tap("phone.navigation.settings")
        see("phone.pause-curtain.resume")
        touch(button("phone.pause-curtain.resume"), "Resume")
        gone("phone.pause-curtain")
        tap("phone.navigation.settings")
        bring("phone.settings.decay.toggle", on: Self.settings)
        read("phone.settings.decay.toggle", "== '0'", of: "value")

        // Hevy and Apple Health are switched off and on: their workouts dim, and none goes.
        open("--ironroad-train-state", "Choice")
        see("phone.settings.connectors.screen", 20)
        let dimmed = app.descendants(matching: .any).matching(identifier: "settings.sources.workout.off")
        let bright = app.descendants(matching: .any).matching(identifier: "settings.sources.workout.on")
        let shown = 2
        for (app, off) in [("hevy", 1), ("cardio", 2), ("hevy", 1), ("cardio", 0)] {
            tap("phone.settings.\(app)")
            see("phone.settings.\(app).toggle")
            let toggle = self.app.switches["phone.settings.\(app).toggle"].firstMatch, before = toggle.value as? String
            flip("phone.settings.\(app).toggle", on: "phone.settings.\(app).screen", until: toggle.value as? String != before)
            tap("phone.panel.back")
            see("phone.settings.connectors.screen")
            XCTAssertEqual(dimmed.count, off, "The workouts of an app that is off are not the dim ones")
            XCTAssertEqual(bright.count, shown - off, "A workout has gone from the list")
            photograph("sources-\(app)-\(off)")
        }
        tap("phone.settings.cardio")
        bring("phone.settings.heart-rates", on: "phone.settings.cardio.screen")
        tap("phone.settings.heart-rates")
        see("phone.settings.cardio.maximum")
        photograph("sources-heart-rate")
    }

    // MARK: - Steps

    private static let settings = "phone.settings.screen", connection = "phone.settings.connection.screen"
    /// As tools/connection/setup_code.py builds one, for the test world, with made-up
    /// keys. The address stands here as itself, so that a friend's copy can rename it.
    private static let setupCode = "IRONROAD1." + Data(#"""
        {"a":"appkey0000000000000000000000000000000000000000000","n":"notifkey00000000000000000000000000000000000000",\#
        "r":"readkey000000000000000000000000000000000000000000","u":"https://ironroad-dev.fly.dev","v":1}
        """#.utf8).base64EncodedString()
        .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")

    /// The four opening screens of the welcome, each with what it asks for.
    private func walkTheOpening() {
        for (step, act) in [
            ("gate", {}),
            ("levelUp", { [self] in
                for _ in 0..<3 { tap("phone.firstRun.lift") }
                see("phone.firstRun.levelUp.parchment")
            }),
            ("loot", {}),
            ("rest", { [self] in
                tap("phone.firstRun.sleep")
                read("phone.firstRun.energy", "== '100'")
            })
        ] as [(String, () -> Void)] {
            see("phone.firstRun.\(step)")
            act()
            tap("phone.firstRun.primary")
        }
    }

    private func open(_ arguments: String...) { open(arguments) }

    private func open(_ arguments: [String], _ environment: [String: String] = [:]) {
        app?.terminate()
        isLost = false
        app = XCUIApplication()
        app.launchArguments = arguments
        app.launchEnvironment = environment
        app.launch()
    }

    private func check(_ isSo: Bool, _ problem: @autoclosure () -> String, line: UInt = #line) {
        guard !isLost, !isSo else { return }
        isLost = true
        let page = XCTAttachment(string: app.debugDescription)
        page.name = "What was on the screen"
        add(page)
        XCTFail(problem(), line: line)
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func button(_ identifier: String) -> XCUIElement { app.buttons.matching(identifier: identifier).firstMatch }

    /// `waitForExistence` first looks after a second, which every step would pay.
    private func comes(_ target: XCUIElement, _ seconds: TimeInterval = 10) -> Bool {
        target.exists || target.waitForExistence(timeout: seconds)
    }

    private func see(_ identifier: String, _ seconds: TimeInterval = 10, line: UInt = #line) {
        guard !isLost else { return }
        check(comes(element(identifier), seconds), "\(identifier) did not come", line: line)
    }

    private func seeWords(_ words: String, line: UInt = #line) {
        guard !isLost else { return }
        check(comes(app.staticTexts[words].firstMatch), "\"\(words)\" is not there", line: line)
    }

    private func seeEither(_ one: String, _ other: String, line: UInt = #line) {
        guard !isLost else { return }
        let either = app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN %@", [one, other])).firstMatch
        check(comes(either, 15), "Neither \(one) nor \(other) came", line: line)
    }

    private func gone(_ identifier: String, _ seconds: TimeInterval = 10, line: UInt = #line) {
        guard !isLost else { return }
        let target = element(identifier)
        check(!target.exists || target.waitForNonExistence(timeout: seconds), "\(identifier) is still there", line: line)
    }

    /// A text or a button by its identifier, which a container can carry as well.
    private func worded(_ identifier: String) -> XCUIElement {
        let text = app.staticTexts.matching(identifier: identifier).firstMatch
        return text.exists ? text : button(identifier).exists ? button(identifier) : element(identifier)
    }

    private func words(_ identifier: String, line: UInt = #line) -> String {
        see(identifier, line: line)
        return isLost ? "" : worded(identifier).label
    }

    /// Waits until its words, or its value, are as the condition says.
    private func read(_ identifier: String, _ condition: String, _ seconds: TimeInterval = 10, of key: String = "label", line: UInt = #line) {
        see(identifier, line: line)
        guard !isLost else { return }
        let target = worded(identifier)
        let isRight = NSPredicate(format: "\(key) \(condition)")
        if isRight.evaluate(with: target) { return }
        let isSo = XCTNSPredicateExpectation(predicate: isRight, object: target)
        check(XCTWaiter.wait(for: [isSo], timeout: seconds) == .completed,
              "\(identifier) is '\(target.exists ? "\(target.value(forKey: key) ?? "")" : "gone")', not \(condition)", line: line)
    }

    /// A figure that is still being worked out, once it has stood for six seconds.
    private func settled(_ identifier: String, line: UInt = #line) -> String {
        var last = words(identifier, line: line), since = Date()
        let end = Date().addingTimeInterval(30)
        while !isLost, Date().timeIntervalSince(since) < 6, Date() < end {
            let now = worded(identifier).label
            if now != last { (last, since) = (now, Date()) }
        }
        return last
    }

    /// `isHittable` is false for much that a touch does reach (iOS 27), so then its place is touched.
    private func touch(_ target: XCUIElement, _ name: String, line: UInt = #line) {
        guard !isLost else { return }
        check(comes(target), "\(name) is not there to tap", line: line)
        guard !isLost else { return }
        if target.isHittable { target.tap() } else { target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
    }

    private func tap(_ target: XCUIElement, _ name: String, line: UInt = #line) { touch(target, name, line: line) }

    private func tap(_ identifier: String, line: UInt = #line) {
        see(identifier, line: line)
        guard !isLost else { return }
        let its = button(identifier)
        touch(its.exists ? its : element(identifier), identifier, line: line)
    }

    /// The same for something that can lie below the fold.
    private func tapInView(_ identifier: String, line: UInt = #line) {
        see(identifier, line: line)
        guard !isLost else { return }
        app.bringIntoView(identifier)
        tap(identifier, line: line)
    }

    private func tapFirst(_ prefix: String, line: UInt = #line) {
        guard !isLost else { return }
        let first = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
        check(comes(first), "Nothing begins with \(prefix)", line: line)
        if !isLost { tapInView(first.identifier, line: line) }
    }

    /// The page can still be sliding in, and a touch goes where the row was. So it is touched once it stands still.
    private func tapRow(_ title: String, line: UInt = #line) {
        guard !isLost else { return }
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        if comes(row) {
            var (last, now) = (CGRect.null, row.frame)
            for _ in 0..<20 where now != last {
                Thread.sleep(forTimeInterval: 0.1)
                (last, now) = (now, row.frame)
            }
        }
        touch(row, title, line: line)
    }

    private func type(_ text: String, into identifier: String, line: UInt = #line) {
        bring(identifier, on: Self.connection, line: line)
        guard !isLost else { return }
        let field = app.textFields[identifier].firstMatch
        // Letters sent before the keyboard is up count as typed on a real one, and then it
        // never comes. A busy Mac can be that slow, so the keyboard is waited for first.
        for _ in 0..<3 {
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
            if comes(app.keyboards.firstMatch) { break }
        }
        check(app.keyboards.firstMatch.exists, "No keyboard came up", line: line)
        guard !isLost else { return }
        let old = field.value as? String ?? ""
        let rubbedOut = old == field.placeholderValue ? "" : String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count)
        field.typeText(rubbedOut + text)
    }

    /// Drags a page of Settings by its left margin, clear of its switches, until a row
    /// lies between its top and the pill or keyboard over its foot. A row out of
    /// sight may not exist yet, so it is looked for downwards and then up, or first
    /// upwards where it is known to lie above.
    private func bring(_ identifier: String, on page: String, isAbove: Bool = false, line: UInt = #line) {
        see(page, line: line)
        guard !isLost else { return }
        let row = element(identifier), form = element(page)
        _ = comes(row, 2)
        for step in 0..<14 {
            let covers = [element("phone.resources.island"), app.keyboards.firstMatch].filter(\.exists).map(\.frame.minY)
            let foot = min(covers.min() ?? form.frame.maxY, form.frame.maxY)
            var goesDown = (step < 6) != isAbove
            if row.exists, !row.frame.isEmpty {
                if row.frame.minY >= form.frame.minY, row.frame.maxY <= foot { return }
                goesDown = row.frame.maxY > foot
            }
            let ends = goesDown ? (0.5, 0.2) : (0.2, 0.5)
            form.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: ends.0))
                .press(forDuration: 0.1, thenDragTo: form.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: ends.1)))
        }
        check(false, "\(identifier) does not come into view", line: line)
    }

    private func openConnection(line: UInt = #line) {
        tap("phone.navigation.settings", line: line)
        see(Self.settings, line: line)
        bring("phone.settings.connectors", on: Self.settings, isAbove: true, line: line)
        tap("phone.settings.connectors", line: line)
        tap("phone.settings.connection", line: line)
        see(Self.connection, line: line)
    }

    private func swipeBack() {
        guard !isLost else { return }
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)))
    }

    private func dismissAlert(_ what: String, line: UInt = #line) {
        guard !isLost else { return }
        check(app.alerts.firstMatch.waitForExistence(timeout: 10), "\(what) was not said", line: line)
        if !isLost { app.alerts.buttons["OK"].firstMatch.tap() }
    }

    // MARK: A workout

    /// What is in the middle of the screen, small enough to compare.
    private func middleOfTheScreen() -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 64 * 64 * 4)
        guard let screen = XCUIScreen.main.screenshot().image.cgImage else { return bytes }
        let (width, height) = (screen.width, screen.height)
        guard let middle = screen.cropping(to: CGRect(x: width / 3, y: height / 3, width: width / 3, height: height / 4)) else { return bytes }
        bytes.withUnsafeMutableBytes { bytes in
            let context = CGContext(
                data: bytes.baseAddress, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 64 * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            context?.draw(middle, in: CGRect(x: 0, y: 0, width: 64, height: 64))
        }
        return bytes
    }

    private func photograph(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }

    /// The diary's task that a heavy squat finished is told of over the whole page, and is put away first.
    private func openTheLog(line: UInt = #line) {
        for _ in 1...3 where !element("phone.adventure-log.screen").exists {
            let over = app.buttons["Continue"].firstMatch
            if over.exists { over.tap() }
            tap("phone.navigation.adventure-log", line: line)
            _ = element("phone.adventure-log.screen").waitForExistence(timeout: 5)
        }
        see("phone.adventure-log.screen", line: line)
    }

    /// The Log's one workout logged here, and what it says it was paid.
    private func theLogSays(_ xp: Int, line: UInt = #line) {
        let logged = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'phone.workout.row.ironroad-'"))
        XCTAssertTrue(logged.firstMatch.waitForExistence(timeout: 40), "It is not in the Log", line: line)
        XCTAssertEqual(logged.count, 1, line: line)
        let row = logged.firstMatch.label.filter { $0 != "," }
        XCTAssertTrue(row.contains("+\(xp)"), "\(xp) was shown: \(row)", line: line)
    }

    private func startWorkout(line: UInt = #line) {
        tap("chooser.press", line: line)
        see("train.workout", 20, line: line)
        allowHealth()
    }

    /// The first START asks whether lifts may be saved to Apple Health, over the workout.
    private func allowHealth() {
        let all = app.cells["UIA.Health.AuthSheet.AllCategoryButton"].firstMatch
        // On a busy Mac it is slow to come, and then takes the tap meant for the set.
        guard all.waitForExistence(timeout: 20) else { return }
        photograph("practice-health-sheet")
        all.tap()
        let allow = app.buttons["UIA.Health.Allow.Button"].firstMatch
        for _ in 0..<3 where !allow.isHittable { app.swipeUp() }
        allow.tap()
        // Asking to read as well would bring a second page, on how many days to share.
        gone("UIA.Health.Allow.Button")
        check(!app.staticTexts["All Recorded Data and Future Data"].exists, "Health asks how much to share")
    }

    /// What has only just come up takes no tap for half a second, lest a finger that
    /// touches twice saves or discards what nobody has read. So it is tapped again.
    private func tap(_ identifier: String, until isDone: @autoclosure () -> Bool, line: UInt = #line) {
        for _ in 0..<4 where !isLost {
            tap(identifier, line: line)
            let end = Date().addingTimeInterval(2)
            while Date() < end { if isDone() { return } }
        }
        check(false, "\(identifier) does nothing", line: line)
    }

    /// The label and the switch are one control, and only the switch, at its end, turns it.
    private func flip(_ identifier: String, on page: String, until isDone: @autoclosure () -> Bool, line: UInt = #line) {
        bring(identifier, on: page, line: line)
        for _ in 0..<4 where !isLost {
            app.switches[identifier].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            let end = Date().addingTimeInterval(2)
            while Date() < end { if isDone() { return } }
        }
        check(false, "\(identifier) does not turn", line: line)
    }

    private func nextExercise(line: UInt = #line) {
        tap("train.next-exercise", until: app.descendants(matching: .any).matching(identifier: "train.row.logged").count == 0, line: line)
    }

    private func rows(are count: Int, line: UInt = #line) {
        guard !isLost else { return }
        let logged = app.descendants(matching: .any).matching(identifier: "train.row.logged")
        if logged.count == count { return }
        let isSo = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == \(count)"), object: logged)
        check(XCTWaiter.wait(for: [isSo], timeout: 10) == .completed, "\(logged.count) sets are logged, not \(count)", line: line)
    }

    /// One tap on a count, and nothing else, logs the set in hand.
    private func log(_ count: Int, rows: Int, line: UInt = #line) {
        tap("train.rep.\(count)", line: line)
        self.rows(are: rows, line: line)
    }

    /// Left while its clock runs, the road stays shut for the rests after it.
    private func keepToTheSets(line: UInt = #line) {
        see("train.rest-road", line: line)
        tap("train.road.back", line: line)
        gone("train.rest-road", line: line)
    }

    /// The first rest asks for alerts, over the workout.
    private func allowAlerts() {
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
    }

    // MARK: The bag

    /// A slot's artwork carries `phone.inventory.slot.<n>.content.<what it holds>`.
    private func held(_ item: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH 'phone.inventory.slot.' AND identifier CONTAINS %@", ".content.\(item)")).firstMatch
    }

    private func holds(_ item: String, in slot: Int, line: UInt = #line) {
        guard !isLost else { return }
        let place = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", "phone.inventory.slot.\(slot).content.", item)).firstMatch
        check(place.waitForExistence(timeout: 10), "Slot \(slot) does not hold \(item)", line: line)
    }

    private func choose(_ action: String, for item: String, line: UInt = #line) {
        touch(held(item), item, line: line)
        touch(button("phone.inventory.menu.\(action)"), action, line: line)
    }

    private func openTheLamp(line: UInt = #line) {
        tap("phone.inventory.slot.2", line: line)
        tap("phone.inventory.menu.rub", line: line)
        see("phone.lamp.ritual", line: line)
        seeWords("Lesser Lamp", line: line)
    }

    /// The app counts at most a fifth of a second for each frame it draws, so a
    /// busy Mac that draws few of them needs a longer press.
    private func holdTheLamp(line: UInt = #line) {
        see("phone.lamp.ritual.hold", line: line)
        if !isLost { element("phone.lamp.ritual.hold").press(forDuration: 4) }
    }

    private func closeTheDiary(line: UInt = #line) {
        see("phone.diary.celebration", line: line)
        tap("phone.diary.celebration.close", line: line)
        gone("phone.diary.celebration", line: line)
    }
}
