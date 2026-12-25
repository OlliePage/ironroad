import Foundation
import XCTest

/// Real phone UI against a disposable, HTTPS loopback QA server. The runner
/// stashes templates and one uniquely identified workout before this test;
/// the test fires its ordinary webhook only after Settings is connected.
/// Runner precondition: use a dedicated disposable simulator with no personal
/// Ironroad profile, and build without bundled Secrets/worlds.json. This is a
/// normal app launch before Settings saves the QA profile; otherwise it may
/// contact an existing or bundled world before the test selects local QA.
/// Prefix these variables with TEST_RUNNER_ when invoking xcodebuild:
/// IRONROAD_OUTCOME_ACCEPTANCE_URL, _READ_KEY, _WRITE_KEY,
/// _NOTIFICATION_WRITE_KEY, _WEBHOOK_SECRET, _WORKOUT_ID and _SETUP_CODE.
/// No application fixture mode, push delivery or Hevy connection is involved.
@MainActor
final class IronroadWorkoutOutcomeAcceptanceTests: XCTestCase {
    private var app: XCUIApplication!
    private var configuration: Configuration!
    private var isConfiguringConnection = true

    override func setUp() async throws {
        continueAfterFailure = false
        configuration = try Configuration(environment: ProcessInfo.processInfo.environment)
        let initial = try await unseenOutcomes()
        guard initial.unseenCount == 0, initial.outcomes.isEmpty else {
            throw AcceptanceFailure.requiresEmptyDisposableInbox
        }
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-demo-skills"]
        app.launch()
        try pointAppAtLocalServer()
    }

    /// Not `async`: after a stopping failure an async tear-down waits for ever,
    /// whatever it does. docs/lessons-learned.md says why.
    override func tearDownWithError() throws {
        // As in `capture`: connection setup shows credentials, so attach none of it.
        if (testRun?.totalFailureCount ?? 0) > 0, !isConfiguringConnection, let app {
            let picture = XCTAttachment(screenshot: app.screenshot())
            picture.name = "Failed workout outcome interaction"; picture.lifetime = .keepAlways; add(picture)
        }
        app?.terminate()
        app = nil
        configuration = nil
    }

    /// The external disposable runner waits for this app's real snapshot and
    /// for the ready line below, advances only QA time, then invokes
    /// ironroad-qa send. Its receipt compares send wall time with the
    /// observedAt attachment below.
    func testCachedEnergyReceiptAppearsAfterNormalQASend() async throws {
        guard let title = ProcessInfo.processInfo.environment["IRONROAD_OUTCOME_ACCEPTANCE_CACHED_TITLE"] else {
            throw XCTSkip("Requires the disposable cached-Energy QA runner.")
        }
        print("CACHED_ENERGY_READY")
        let deadline = Date().addingTimeInterval(90)
        var accepted: CachedWorkout?
        while Date() < deadline {
            let page = try await read(CachedWorkouts.self, from: endpoint("/workouts"))
            accepted = page.workouts.first { $0.title == title }
            if accepted != nil { break }
            try await Task.sleep(for: .milliseconds(200))
        }
        let outcome = try XCTUnwrap(accepted)
        XCTAssertFalse(outcome.id.isEmpty)
        let detail = try await read(CachedWorkout.self, from: endpoint("/workouts/" + outcome.id))
        XCTAssertEqual(detail.id, outcome.id)
        XCTAssertEqual(detail.recoveryEnergyXP?.evidenceSource, "cachedSnapshot")
        XCTAssertEqual(detail.recoveryEnergyXP?.status, "applied")
        XCTAssertEqual(detail.recoveryEnergyXP?.tier, "freshLegs")
        // The app remains open, so receipt discovery rides its ordinary
        // refresh cadence rather than a terminal-only scoring assertion.
        let history = openAdventureLog()
        let row = history.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        for _ in 0..<8 where !row.isHittable { history.swipeUp() }
        XCTAssertTrue(row.isHittable)
        row.tap()
        let page = app.scrollViews.containing(.any, identifier: "phone.workout.view-result").firstMatch
        let multiplier = page.descendants(matching: .any)["phone.workout.energy-multiplier"].firstMatch
        for _ in 0..<8 where !multiplier.exists || !multiplier.isHittable { page.swipeUp() }
        XCTAssertTrue(multiplier.exists && multiplier.isHittable, "The real workout detail must visibly show its XP multiplier.")
        let wallClock = ISO8601DateFormatter()
        wallClock.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let observedAt = wallClock.string(from: Date())
        let proof: [String: String] = ["sourceWorkoutID": outcome.id, "workoutTitle": title,
                                     "tier": "freshLegs", "observedAt": observedAt]
        let attachment = XCTAttachment(data: try JSONSerialization.data(withJSONObject: proof), uniformTypeIdentifier: "public.json")
        attachment.name = "Cached Energy visible receipt wall time"
        attachment.lifetime = .keepAlways
        add(attachment)
        print("CACHED_ENERGY_VISIBLE " + String(data: try JSONSerialization.data(withJSONObject: proof), encoding: .utf8)!)
        capture("Real QA workout cached Energy tier visible")
    }

    /// Three independently labelled proofs: app-owned upward confirmation,
    /// synthetic lower confirmation, and an automatic late-debit re-estimate.
    /// The external runner preserves each original before allowing activation.
    func testSlice4CachedPhoneCapAndAutomaticSweepCycle() async throws {
        guard ProcessInfo.processInfo.environment["IRONROAD_OUTCOME_ACCEPTANCE_SLICE4"] == "1" else {
            throw XCTSkip("Requires the isolated slice4 cycle runner.")
        }
        try await Task.sleep(for: .seconds(3))
        app.terminate()
        print("SLICE4_PHASE ready-U")
        let up = try await slice4Workout(title: "Slice4 U actual phone", checked: false)
        // Runner reads the original row before logging its release marker.
        try await Task.sleep(for: .seconds(2))
        app.activate()
        let confirmedUp = try await slice4Workout(title: up.title, checked: true)
        let upCheck = try XCTUnwrap(confirmedUp.recoveryEnergyXP?.energyChecks?.first)
        XCTAssertEqual(upCheck.source, "phoneAttestation")
        XCTAssertEqual(upCheck.toBalance, 100)
        XCTAssertGreaterThan(upCheck.xpChange, 0)
        try slice4Visible(confirmedUp, comparison: "started at 100, not 22", phase: "U")
        app.terminate()
        print("SLICE4_PHASE ready-D")
        let down = try await slice4Workout(title: "Slice4 D synthetic lower", checked: true)
        let downCheck = try XCTUnwrap(down.recoveryEnergyXP?.energyChecks?.first)
        XCTAssertEqual(downCheck.source, "phoneAttestation")
        XCTAssertEqual(downCheck.toBalance, 7)
        XCTAssertTrue(downCheck.levelKept)
        app.activate()
        try slice4Visible(down, comparison: "started at 7, not 100", phase: "D")
        button("phone.navigation.skills").tap()
        let chest = button("phone.skills.chest")
        XCTAssertTrue(chest.waitForExistence(timeout: 10))
        chest.tap()
        let ledger = button("phone.skill.chest.xp-ledger")
        for _ in 0..<8 where !ledger.exists || !ledger.isHittable { app.swipeUp() }
        XCTAssertTrue(ledger.exists && ledger.isHittable)
        ledger.tap()
        let historyCheck = app.staticTexts["STARTED AT 7, NOT 100"].firstMatch
        for _ in 0..<12 where !historyCheck.exists || !historyCheck.isHittable { app.swipeUp() }
        XCTAssertTrue(historyCheck.exists && historyCheck.isHittable)
        capture("Slice4 D actual chest skill history correction")
        button("phone.navigation.home").tap()
        app.terminate()
        print("SLICE4_PHASE ready-S")
        let sweep = try await slice4Workout(title: "Slice4 S automatic sweep", checked: true)
        let sweepCheck = try XCTUnwrap(sweep.recoveryEnergyXP?.energyChecks?.first)
        XCTAssertEqual(sweepCheck.source, "serverReestimate")
        XCTAssertEqual(sweepCheck.toBalance, 92)
        // Preserve the server-only result before ordinary activation may confirm it.
        try await Task.sleep(for: .seconds(7))
        app.activate()
        try slice4Visible(sweep, comparison: "started at 92, not 100", phase: "S")
        print("SLICE4_PHASE complete")
    }

    private func slice4Workout(title: String, checked: Bool) async throws -> CachedWorkout {
        let deadline = Date().addingTimeInterval(100)
        while Date() < deadline {
            let page = try await read(CachedWorkouts.self, from: endpoint("/workouts"))
            if let workout = page.workouts.first(where: { $0.title == title }) {
                let detail = try await read(CachedWorkout.self, from: endpoint("/workouts/" + workout.id))
                if !checked || !(detail.recoveryEnergyXP?.energyChecks ?? []).isEmpty { return detail }
            }
            try await Task.sleep(for: .milliseconds(200))
        }
        throw AcceptanceFailure.terminalOutcomeTimedOut
    }

    /// A workout that arrives as the app starts opens its result by itself, and
    /// after that the diary tasks it finished. A newly discovered receipt can
    /// also arrive between a rail lookup and its tap. Close that ordinary
    /// presentation and retry navigation.
    private func openAdventureLog() -> XCUIElement {
        let history = element("phone.adventure-log.screen")
        for _ in 0..<5 where !history.exists {
            for close in [app.buttons["Close"].firstMatch, button("phone.diary.celebration.close")]
            where close.exists && close.isHittable { close.tap() }
            dismissForegroundBanners()
            button("phone.navigation.adventure-log").tap()
            _ = history.waitForExistence(timeout: 3)
        }
        XCTAssertTrue(history.exists)
        return history
    }

    private func slice4Visible(_ workout: CachedWorkout, comparison: String, phase: String) throws {
        let history = openAdventureLog()
        let row = history.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", workout.title)).firstMatch
        for _ in 0..<8 where !row.exists || !row.isHittable { history.swipeUp() }
        XCTAssertTrue(row.waitForExistence(timeout: 10) && row.isHittable)
        row.tap()
        let check = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Energy check · " + comparison)).firstMatch
        _ = check.waitForExistence(timeout: 3)
        for _ in 0..<24 where !check.exists || !check.isHittable {
            // LazyVStack removes the result button once it scrolls away.
            // Keep the gesture anchored to the visible content viewport.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.67))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.51)))
        }
        XCTAssertTrue(check.exists && check.isHittable, "The saved correction must be visible in the real workout history.")
        if phase == "D" { XCTAssertTrue(check.label.contains("level kept")) }
        let proof = ["phase": phase, "sourceWorkoutID": workout.id, "visibleText": check.label,
                     "observedAt": ISO8601DateFormatter().string(from: Date())]
        let encoded = try JSONSerialization.data(withJSONObject: proof, options: [.sortedKeys])
        let attachment = XCTAttachment(data: encoded, uniformTypeIdentifier: "public.json")
        attachment.name = "Slice4 " + phase + " visible check"
        attachment.lifetime = .keepAlways
        add(attachment)
        print("SLICE4_VISIBLE " + String(decoding: encoded, as: UTF8.self))
        capture("Slice4 " + phase + " actual Adventure Log check")
        button("phone.navigation.home").tap()
    }

    func testRealWorkoutSkipAndStoredLevelActionReachStats() async throws {
        button("phone.navigation.skills").tap()
        XCTAssertTrue(element("phone.skills.screen").waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Total level: 15"].waitForExistence(timeout: 10),
                      "The disposable server's initial Stats must load before the workout arrives.")
        let bottomRailY = button("phone.navigation.home").frame.minY

        // Keep the app away while the webhook is processed: no banner can
        // render and acknowledge the result before we capture its stored facts.
        XCUIDevice.shared.press(.home)
        try await fireStashedWorkoutWebhook()
        let outcome = try await waitForTerminalOutcome()
        XCTAssertEqual(outcome.presentation.actionIdentifier, "VIEW_LEVELS",
                       "Use a real first-workout fixture that crosses a skill level.")
        XCTAssertGreaterThan(outcome.totalXP, 0)
        XCTAssertEqual(outcome.totalLevelAfter, 84,
                       "The captured full-body-a fixture at the runner's 80 kg default, with nothing worn, must produce total level 84. See CapturedFixtureTotalLevelTests.")
        let gains = (outcome.progression?.skills ?? outcome.skillAwards)
            .filter { $0.levelAfter > $0.levelBefore }
        let raised = gains.count
        XCTAssertGreaterThan(raised, 1, "This captured workout must exercise several level-up banners.")
        let finalLevelMessages = gains.map { "Your \($0.skill.capitalized) level is now \($0.levelAfter)." }

        // The shared shell discovers the workout on scene activation and its
        // active refresh cadence, independent of push permission.
        app.activate()
        let banner = element("phone.outcome.banner")
        XCTAssertTrue(banner.waitForExistence(timeout: 15))
        let openBanner = button("phone.outcome.banner.open")
        XCTAssertTrue(openBanner.waitForExistence(timeout: 15))
        XCTAssertTrue(openBanner.label.contains("Congratulations!"))
        let firstMessage = try XCTUnwrap(finalLevelMessages.first { openBanner.label.contains($0) })
        XCTAssertEqual(finalLevelMessages.filter { openBanner.label.contains($0) }.count, 1,
                       "A congratulations banner names exactly one skill's recorded final level.")
        XCTAssertFalse(button("phone.outcome.banner.continue").exists)
        XCTAssertFalse(button("phone.outcome.banner.action").exists)
        try requireAppWideTopBanner(banner, above: element("phone.skills.screen"))
        XCTAssertEqual(button("phone.navigation.home").frame.minY, bottomRailY, accuracy: 1,
                       "A notification must overlay the app without moving its navigation.")
        capture("First skill final-level congratulations banner")
        // The notification belongs to the app, independent of which retained
        // destination is open. The bottom rail remains usable below it.
        button("phone.navigation.home").tap()
        XCTAssertTrue(element("phone.home.screen").waitForExistence(timeout: 15))
        XCTAssertTrue(openBanner.label.contains(firstMessage))
        try requireAppWideTopBanner(banner, above: element("phone.home.screen"))
        capture("App-wide congratulations over Home")
        button("phone.outcome.banner.dismiss").tap()
        let nextBanner = app.buttons.matching(NSPredicate(
            format: "identifier == %@ AND NOT (label CONTAINS %@)",
            "phone.outcome.banner.open", firstMessage)).firstMatch
        XCTAssertTrue(nextBanner.waitForExistence(timeout: 15))
        XCTAssertEqual(finalLevelMessages.filter { nextBanner.label.contains($0) }.count, 1,
                       "Dismissing one notification exposes the next skill's separate congratulations.")
        capture("Dismissing one skill exposes the next congratulations banner")
        tapBanner(nextBanner)
        if let receipt = outcome.kinetics {
            XCTAssertEqual(receipt.forged, Int64(outcome.totalXP * 1000) / 4_000_000)
            XCTAssertTrue(element("phone.forge.screen").waitForExistence(timeout: 15))
            capture("Canonical workout XP forges Kinetics")
            let continueForge = button("phone.forge.advance")
            XCTAssertTrue(continueForge.waitForExistence(timeout: 12))
            XCTAssertEqual(continueForge.label, "Forge your effort")
            continueForge.tap()
            await fulfillment(of: [XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "label == %@ AND enabled == true", "View rewards"),
                object: continueForge)], timeout: 30)
            capture("Forge completed with durable balance and carry")
            continueForge.tap()
        } else {
            XCTFail("The post-cutover workout must contain its forging receipt")
        }

        // These are the actual stored increases, not a client-generated XP
        // fixture. Since 14 September the complete receipt follows the forge
        // directly: no paged dialog, no level-count headline. Since 10 October
        // it opens on the level-up cards with the per-skill XP folded.
        let dialog = element("phone.outcome.level-up.dialog")
        let action = button("phone.outcome.action")
        XCTAssertTrue(action.waitForExistence(timeout: 15), "The detailed receipt must follow the forge directly.")
        XCTAssertFalse(dialog.exists, "The paged level-up dialog was removed.")
        XCTAssertFalse(button("phone.outcome.level-up.continue").exists)
        XCTAssertFalse(button("phone.outcome.skip").exists, "A raised-level receipt opens complete.")
        XCTAssertFalse(app.staticTexts[outcome.presentation.title].exists,
                       "The stored level-count headline must not appear on the receipt.")
        XCTAssertTrue(button("phone.outcome.xp-by-skill").exists)
        XCTAssertFalse(element("phone.outcome.fitness-level").exists, "The Power tile was removed on 10 October.")
        capture("Complete canonical receipt opening on the level-up cards")

        let result = element("phone.outcome.detail")
        for _ in 0..<8 where !isInView(action, on: result) { result.swipeUp() }
        guard isInView(action, on: result) else { throw AcceptanceFailure.storedActionWasNotReachable }
        XCTAssertTrue(app.staticTexts[outcome.workoutTitle].firstMatch.exists)
        // A workout that won something leads to its chest first, so there the
        // button says Continue and the stored action has no place of its own.
        let wonSomething = outcome.reward != nil
        let actionTitle = wonSomething ? "Continue" : outcome.presentation.actionTitle
        XCTAssertEqual(action.label, actionTitle)
        capture("Skipped canonical workout facts and stored action")

        action.tap()
        if wonSomething { openTheDrop() }
        XCTAssertTrue(element("phone.outcome.detail").waitForNonExistence(timeout: 15))
        closeDiaryCelebration()
        // The stored action has opened Stats already, and a tab closes its own
        // panel. After a chest the app stays where it was.
        if wonSomething { button("phone.navigation.skills").tap() }
        let stats = element("phone.skills.screen")
        XCTAssertTrue(stats.waitForExistence(timeout: 10))
        XCTAssertTrue(element("phone.root").exists)
        requireStatsInFront()
        XCTAssertTrue(app.staticTexts["Total level: \(outcome.totalLevelAfter)"].waitForExistence(timeout: 10),
                      "Stats must display the terminal outcome's total level.")
        capture(wonSomething ? "Stats, opened from its tab after a chest" : "Stats, opened by View levels")
        try await waitForSeenReceipt(eventID: outcome.id)

        button("phone.navigation.adventure-log").tap()
        let history = element("phone.adventure-log.screen")
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        // Home retains its latest-workout card behind this panel. Query the
        // visible Log destination so the same title cannot select that card.
        let row = history.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", outcome.workoutTitle)).firstMatch
        // Read/source status shares the retained panel with real history.
        // Reach its accepted row through the ordinary scrolling surface.
        _ = row.waitForExistence(timeout: 10)
        for _ in 0..<8 where !isInView(row, on: history) { history.swipeUp() }
        XCTAssertTrue(isInView(row, on: history),
                      "The accepted workout must be reachable in the refreshed Adventure Log.")
        capture("Accepted workout in Adventure Log")
        row.tap()
        XCTAssertTrue(button("phone.panel.back").waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["XP GAINED"].waitForExistence(timeout: 10))
        capture("Accepted workout has reachable stored detail")

        let viewResult = button("phone.workout.view-result")
        XCTAssertTrue(viewResult.waitForExistence(timeout: 10))
        // The skill-split cards scroll beneath the page's own top edge, which
        // starts below Back, so they can never be drawn under it.
        let workoutPage = app.scrollViews.containing(.any, identifier: "phone.workout.view-result").firstMatch
        XCTAssertGreaterThanOrEqual(workoutPage.frame.minY, button("phone.panel.back").frame.maxY - 1)
        viewResult.tap()
        let reopenedResult = element("phone.outcome.detail")
        XCTAssertTrue(reopenedResult.waitForExistence(timeout: 15))
        XCTAssertTrue(button("phone.outcome.xp-by-skill").waitForExistence(timeout: 15),
                      "Saved workout detail must open its known canonical receipt, including after it was seen.")
        XCTAssertFalse(dialog.exists)
        XCTAssertFalse(app.staticTexts[outcome.presentation.title].exists)
        XCTAssertFalse(reopenedResult.staticTexts["TOTAL LEVEL"].exists)
        for _ in 0..<8 where !isInView(action, on: reopenedResult) { reopenedResult.swipeUp() }
        XCTAssertTrue(isInView(action, on: reopenedResult))
        XCTAssertTrue(reopenedResult.staticTexts[outcome.workoutTitle].exists)
        // Its chest is open by now, so the button is the stored one again.
        XCTAssertEqual(action.label, outcome.presentation.actionTitle)
        capture("Saved workout detail reopened its known canonical result")
        reopenedResult.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(reopenedResult.waitForNonExistence(timeout: 15))
        XCTAssertTrue(viewResult.exists, "Closing the result must return to the retained workout detail.")
        button("phone.panel.back").tap()
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        button("phone.navigation.skills").tap()
        requireStatsInFront()
        try await verifyManualWeighIn()
        try await verifyCorrectionAfterDeletion()
    }

    func testNativeSwipeRemovesRealWorkoutAndCorrectsProgress() async throws {
        button("phone.navigation.adventure-log").tap()
        let history = element("phone.adventure-log.screen")
        guard history.waitForExistence(timeout: 10) else {
            throw AcceptanceFailure.requiredConnectionControlUnavailable
        }
        XCUIDevice.shared.press(.home)
        try await fireStashedWorkoutWebhook()
        let outcome = try await waitForTerminalOutcome()
        XCTAssertGreaterThan(outcome.totalXP, 0)
        app.activate()
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        let row = history.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", outcome.workoutTitle)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        dismissForegroundBanners()
        button("phone.navigation.skills").tap()
        closeDiaryCelebration()
        button("phone.skills.chest").tap()
        XCTAssertTrue(element("phone.skill.training-history").waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["LEVELS REMAINING"].exists)
        capture("Real training history directly below the compact skill level")
        button("phone.panel.back").tap()
        button("phone.navigation.adventure-log").tap()
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        for _ in 0..<4 where !isInView(row, on: history) { history.swipeUp() }
        row.swipeLeft()
        let remove = button("phone.workout.delete." + configuration.workoutID)
        XCTAssertTrue(remove.waitForExistence(timeout: 15))
        capture("Native workout swipe reveals Delete")
        remove.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["NO WORKOUTS YET"].waitForExistence(timeout: 10))
        capture("Removed workout leaves the Adventure Log")
        dismissForegroundBanners()
        button("phone.navigation.skills").tap()
        XCTAssertTrue(app.staticTexts["Total level: 15"].waitForExistence(timeout: 15))
        capture("Removal corrects the live Skills total")

        var request = URLRequest(url: endpoint("/workouts/" + configuration.workoutID))
        request.httpMethod = "DELETE"
        request.setValue(configuration.writeKey, forHTTPHeaderField: "Authorization")
        _ = try await data(for: request, expectedStatus: 204)
        let ids = try await read(RemovalHistory.self, from: endpoint("/workouts"))
        XCTAssertTrue(ids.workouts.isEmpty, "Retrying removal must leave the workout excluded.")

        var revision = URLRequest(url: endpoint("/dev/projection/revision"))
        revision.httpMethod = "POST"
        revision.setValue(configuration.webhookSecret, forHTTPHeaderField: "Authorization")
        revision.setValue("application/json", forHTTPHeaderField: "Content-Type")
        revision.httpBody = try JSONSerialization.data(withJSONObject: [
            "workoutID": configuration.workoutID, "revisionID": "after-user-removal", "kind": "updated"
        ])
        _ = try await data(for: revision)
        let afterSync = try await read(RemovalHistory.self, from: endpoint("/workouts"))
        XCTAssertTrue(afterSync.workouts.isEmpty)
    }

    private struct RemovalHistory: Decodable {
        struct Row: Decodable { let id: String }
        let workouts: [Row]
    }

    private func dismissForegroundBanners() {
        // Notifications sit over the upper rail; dismiss them before using it.
        for _ in 0..<20 {
            let dismiss = button("phone.outcome.banner.dismiss")
            guard dismiss.waitForExistence(timeout: 1) else { break }
            dismiss.tap()
        }
    }

    /// Whether a control's middle is on the page and, in a panel, clear of the
    /// pill. Since 4 October `isHittable` can be false for one a tap reaches.
    private func isInView(_ control: XCUIElement, on page: XCUIElement) -> Bool {
        guard control.exists, !control.frame.isEmpty else { return false }
        let middle = CGPoint(x: control.frame.midX, y: control.frame.midY)
        let pill = element("phone.resources.island")
        let coversThePill = page.identifier == "phone.outcome.detail"
        return page.frame.contains(middle) && (coversThePill || !pill.exists || !pill.frame.contains(middle))
    }

    /// Touches the middle of a banner. A level-up's rays count as part of its
    /// button and reach 24 points above it, where a touch does nothing. Left to
    /// itself XCTest aimed there.
    private func tapBanner(_ banner: XCUIElement) {
        banner.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).tap()
    }

    /// Opens the workout's chest on the last screen of its result and takes
    /// what the server says was in it.
    private func openTheDrop() {
        let chest = button("phone.outcome.sealed-reward.open")
        XCTAssertTrue(chest.waitForExistence(timeout: 15), "The drop arrives sealed.")
        capture("Workout drop arrives sealed")
        chest.tap()
        let takeAll = button("phone.outcome.reward-done")
        XCTAssertTrue(takeAll.waitForExistence(timeout: 20), "The real server must open the drop.")
        XCTAssertTrue(element("phone.outcome.sealed-reward.result").exists)
        capture("Workout drop opened")
        takeAll.tap()
    }

    /// The captured workout finishes diary tasks. Since 28 September their
    /// celebration covers the app at the next safe moment: with no banner or
    /// result on show, and not over the Log. Its cross closes every page.
    private func closeDiaryCelebration() {
        let celebration = element("phone.diary.celebration")
        XCTAssertTrue(celebration.waitForExistence(timeout: 60), "The workout's diary tasks must be celebrated.")
        capture("Diary celebration after the workout")
        button("phone.diary.celebration.close").tap()
        XCTAssertTrue(celebration.waitForNonExistence(timeout: 10))
    }

    private func requireAppWideTopBanner(_ banner: XCUIElement, above content: XCUIElement) throws {
        let topTab = button("phone.navigation.skills")
        // A conventional foreground notification floats above the top rail;
        // anchoring below it makes the notice look like Skills-panel content.
        // The connected shell's AX bounds extend up through its source tab;
        // compare the actual destination content rather than that decoration.
        guard topTab.exists, !topTab.frame.isEmpty, content.exists, !content.frame.isEmpty,
              !banner.frame.isEmpty, app.frame.contains(banner.frame),
              banner.frame.minY <= topTab.frame.minY + 12,
              banner.frame.minY < content.frame.minY else {
            throw AcceptanceFailure.bannerWasNotAtAppTop
        }
    }

    private func verifyManualWeighIn() async throws {
        button("phone.navigation.settings").tap()
        XCTAssertTrue(element("phone.settings.screen").waitForExistence(timeout: 15))
        let bodyWeight = button("phone.settings.body-mass")
        // Settings may retain the lower Keys scroll position used at setup.
        // Body weight is near the top, above the connection controls.
        let settingsForm = element("phone.settings.screen")
        func bodyWeightIsVisible() -> Bool {
            bodyWeight.exists && !bodyWeight.frame.isEmpty
                && settingsForm.frame.contains(bodyWeight.frame)
        }
        for _ in 0..<10 where !bodyWeightIsVisible() {
            let start = settingsForm.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.45))
            let end = settingsForm.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.80))
            start.press(forDuration: 0.1, thenDragTo: end)
        }
        guard bodyWeightIsVisible(), bodyWeight.isEnabled else {
            throw AcceptanceFailure.requiredConnectionControlUnavailable
        }
        // The retained panel's AX snapshot can report its Close button over
        // the entire panel, making this visible row report isHittable=false.
        // Touch the bounded row itself and require the actual destination and
        // real server mutation below; visibility alone is not acceptance.
        let hitState = XCTAttachment(string: "Body weight isHittable: \(bodyWeight.isHittable); frame: \(bodyWeight.frame)")
        hitState.name = "Body weight touch precondition"
        hitState.lifetime = .keepAlways
        add(hitState)
        bodyWeight.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let form = element("phone.body-mass.screen")
        XCTAssertTrue(form.waitForExistence(timeout: 15))
        let kilograms = app.textFields["phone.body-mass.kilograms"].firstMatch
        // The entry stands below the Apple Health section, so it starts under the fold.
        XCTAssertTrue(element("phone.body-mass.average").waitForExistence(timeout: 15))
        for _ in 0..<8 where !isInView(kilograms, on: form) { form.swipeUp() }
        XCTAssertTrue(isInView(kilograms, on: form))
        kilograms.tap()
        if let existing = kilograms.value as? String, !existing.isEmpty,
           existing != kilograms.placeholderValue {
            kilograms.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count))
        }
        kilograms.typeText("82.4")
        let done = button("phone.body-mass.keyboard-done")
        XCTAssertTrue(done.waitForExistence(timeout: 15))
        done.tap()
        let save = button("phone.body-mass.save")
        for _ in 0..<8 where !isInView(save, on: form) { form.swipeUp() }
        XCTAssertTrue(isInView(save, on: form))
        save.tap()
        let status = element("phone.body-mass.save-status")
        // Confirmation is inserted above the current average. The retained
        // Form preserves its scroll position, so reveal that new first row.
        for _ in 0..<8 where !status.exists {
            let start = form.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.45))
            let end = form.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.80))
            start.press(forDuration: 0.1, thenDragTo: end)
        }
        guard status.waitForExistence(timeout: 15) else {
            throw AcceptanceFailure.weightConfirmationWasNotReachable
        }
        XCTAssertEqual(status.label, "Weight recorded.")
        let state = try await read(BodyMassState.self, from: endpoint("/body-mass"))
        XCTAssertEqual(state.averageKilograms, 82.4, accuracy: 0.0001)
        XCTAssertEqual(state.latest?.kilograms, 82.4)
        XCTAssertEqual(state.latest?.source, "manual")
        XCTAssertTrue(element("phone.body-mass.average").label.contains("82.4"))
        // The result group also contains the confirmed receipt. Assert the
        // visible state and unlocked form, rather than absence of its container.
        XCTAssertFalse(app.staticTexts["Waiting for confirmation"].exists)
        XCTAssertFalse(button("phone.body-mass.retry").exists)
        capture("Manual weight confirmed by the real server")
        for _ in 0..<8 where !isInView(kilograms, on: form) { form.swipeUp() }
        XCTAssertTrue(kilograms.isEnabled)
        button("phone.panel.back").tap()
        XCTAssertTrue(element("phone.settings.screen").waitForExistence(timeout: 15))
        // The overview has no close button: its own tab dismisses the panel.
        button("phone.navigation.settings").tap()
        XCTAssertTrue(element("phone.shell.overlay").waitForNonExistence(timeout: 15))
        button("phone.navigation.skills").tap()
        XCTAssertTrue(element("phone.skills.screen").waitForExistence(timeout: 15))
    }

    private func verifyCorrectionAfterDeletion() async throws {
        // The same authenticated QA domain path is used by source
        // reconciliation. A correction must be observed through the normal
        // phone refresh, rendered neutrally, and acknowledged by that render.
        XCUIDevice.shared.press(.home)
        func delete() async throws -> Bool {
            var request = URLRequest(url: endpoint("/dev/projection/revision"))
            request.httpMethod = "POST"
            request.setValue(configuration.webhookSecret, forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: [
                "workoutID": configuration.workoutID,
                "revisionID": "phone-acceptance-delete", "kind": "deleted"
            ])
            return try JSONDecoder().decode(RevisionReceipt.self, from: await data(for: request)).applied
        }
        let applied = try await delete()
        XCTAssertTrue(applied)
        let repeated = try await delete()
        XCTAssertFalse(repeated, "Repeating the source cause must not create another correction.")
        let page = try await read(CorrectionList.self, from: endpoint("/outcomes", query: [
            .init(name: "state", value: "unseen"), .init(name: "limit", value: "20")
        ]))
        let correction = try XCTUnwrap(page.items.compactMap(\.correction).first)
        XCTAssertEqual(page.unseenCount, 1)
        XCTAssertEqual(correction.cause, "hevy_delete")
        XCTAssertEqual(correction.sourceWorkoutID, configuration.workoutID)
        XCTAssertEqual(correction.presentation.title, "Stats updated")
        XCTAssertEqual(correction.presentation.actionIdentifier, "VIEW_LEVELS")

        app.activate()
        let banner = element("phone.outcome.banner")
        XCTAssertTrue(banner.waitForExistence(timeout: 15))
        let openBanner = button("phone.outcome.banner.open")
        XCTAssertTrue(openBanner.label.contains(correction.presentation.title))
        tapBanner(openBanner)
        XCTAssertTrue(element("phone.outcome.detail").waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["Skip"].exists, "A correction must not play a workout reward reveal.")
        XCTAssertFalse(element("phone.outcome.level-up.dialog").exists)
        XCTAssertFalse(button("phone.outcome.level-up.continue").exists)
        XCTAssertTrue(app.staticTexts["Stats updated"].firstMatch.exists)
        let action = button("phone.outcome.action")
        let result = element("phone.outcome.detail")
        for _ in 0..<8 where !isInView(action, on: result) { result.swipeUp() }
        XCTAssertTrue(isInView(action, on: result))
        XCTAssertEqual(action.label, correction.presentation.actionTitle)
        capture("Real deletion correction and stored level action")
        action.tap()
        XCTAssertTrue(element("phone.outcome.detail").waitForNonExistence(timeout: 15))
        requireStatsInFront()
        XCTAssertTrue(app.staticTexts["Total level: 15"].waitForExistence(timeout: 10))
        capture("Correction opened current Stats after deletion")
        try await waitForSeenReceipt(eventID: correction.id)
    }

    /// The shell keeps every page it has shown in the tree, out of sight, with its
    /// text and under one overlay name. Only a tile that can be pressed shows Stats.
    private func requireStatsInFront() {
        XCTAssertTrue(button("phone.skills.chest").wait(for: \.isHittable, toEqual: true, timeout: 20),
                      "Stats must be the page in front.")
    }

    private func pointAppAtLocalServer() throws {
        let settings = button("phone.navigation.settings")
        guard settings.waitForExistence(timeout: 10) else {
            throw AcceptanceFailure.requiredConnectionControlUnavailable
        }
        settings.tap()
        let overview = element("phone.settings.screen")
        guard overview.waitForExistence(timeout: 15) else {
            throw AcceptanceFailure.requiredConnectionControlUnavailable
        }
        // The grouped Settings overview (13 September) keeps the connection
        // form on its own page; a full setup code there connects and opens Home.
        let connection = button("phone.settings.connection")
        try revealConnectionControl(connection, in: overview)
        connection.tap()
        let screen = element("phone.settings.connection.screen")
        guard screen.waitForExistence(timeout: 15) else {
            throw AcceptanceFailure.requiredConnectionControlUnavailable
        }
        // Use the same initially empty setup field and Return action as the
        // existing UI smoke test. Only disposable local credentials are used;
        // keep the runner log private and suppress Settings attachments.
        // The setup code sits at the top of Connection and connects on
        // Return; a full code then moves on to Home with no Save step.
        let code = app.textFields["phone.settings.setup-code"].firstMatch
        try revealConnectionControl(code, in: screen)
        code.tap()
        code.typeText(configuration.setupCode + "\n")
        guard element("phone.home.screen").waitForExistence(timeout: 10), !screen.isHittable else {
            throw AcceptanceFailure.connectionProfileDidNotSave
        }
        isConfiguringConnection = false
        // Begin from a fresh start with the saved connection, on Home as before.
        // Once Return has connected, XCTest sometimes waits a minute at every
        // further step for an animation that has ended (iOS 27.2).
        app.terminate()
        app.launchArguments = ["--ironroad-home-first"]
        app.launch()
        // Home opens without a connection as well; the pill then offers one.
        guard element("phone.home.screen").waitForExistence(timeout: 15),
              !button("phone.resources.connect").exists else {
            throw AcceptanceFailure.connectionProfileDidNotSave
        }
    }

    private func revealConnectionControl(_ control: XCUIElement, in form: XCUIElement, scrollUp: Bool = true) throws {
        for _ in 0..<10 {
            if isInView(control, on: form), control.isHittable { return }
            let start = form.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: scrollUp ? 0.80 : 0.45))
            let end = form.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: scrollUp ? 0.45 : 0.80))
            start.press(forDuration: 0.1, thenDragTo: end)
        }
        throw AcceptanceFailure.requiredConnectionControlUnavailable
    }

    private func fireStashedWorkoutWebhook() async throws {
        var request = URLRequest(url: endpoint(configuration.webhookPath))
        request.httpMethod = "POST"
        request.setValue(configuration.webhookSecret, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["workoutId": configuration.workoutID])
        _ = try await data(for: request)
    }

    private func unseenOutcomes() async throws -> OutcomeList {
        let url = endpoint("/outcomes", query: [
            .init(name: "state", value: "unseen"), .init(name: "limit", value: "20")
        ])
        return try await read(OutcomeList.self, from: url)
    }

    private func waitForTerminalOutcome() async throws -> Outcome {
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline {
            let page = try await unseenOutcomes()
            if let outcome = page.outcomes.first(where: { $0.sourceWorkoutID == configuration.workoutID }) {
                XCTAssertEqual(page.unseenCount, 1)
                XCTAssertEqual(page.outcomes.count, 1)
                return outcome
            }
            try await Task.sleep(for: .milliseconds(200))
        }
        throw AcceptanceFailure.terminalOutcomeTimedOut
    }

    private func waitForSeenReceipt(eventID: String) async throws {
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            let outcome = try await read(SeenReceipt.self, from: endpoint("/outcomes/" + eventID))
            if outcome.seenAt != nil { return }
            try await Task.sleep(for: .milliseconds(200))
        }
        throw AcceptanceFailure.seenReceiptTimedOut
    }

    private func read<Value: Decodable>(_ type: Value.Type, from url: URL) async throws -> Value {
        var request = URLRequest(url: url)
        request.setValue(configuration.readKey, forHTTPHeaderField: "Authorization")
        request.setValue("1", forHTTPHeaderField: "X-Ironroad-Kinetics")
        request.setValue("1", forHTTPHeaderField: "X-Ironroad-Outcome-Extras")
        return try JSONDecoder().decode(type, from: await data(for: request))
    }

    private func data(for request: URLRequest, expectedStatus: Int = 200) async throws -> Data {
        var request = request
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse, response.statusCode == expectedStatus else {
            throw AcceptanceFailure.requestRejected
        }
        return data
    }

    private func endpoint(_ path: String, query: [URLQueryItem] = []) -> URL {
        var components = URLComponents(url: configuration.baseURL, resolvingAgainstBaseURL: false)!
        components.path = path
        components.queryItems = query.isEmpty ? nil : query
        return components.url!
    }

    private func capture(_ name: String) {
        // Connection setup carries credentials; never attach that screen or
        // its hierarchy, including when setup fails before saving the profile.
        guard !isConfiguringConnection, let app, let configuration else { return }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
        var hierarchy = app.debugDescription
        for credential in configuration.credentials { hierarchy = hierarchy.replacingOccurrences(of: credential, with: "<redacted>") }
        let tree = XCTAttachment(string: hierarchy)
        tree.name = name + " hierarchy"
        tree.lifetime = .keepAlways
        add(tree)
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func button(_ identifier: String) -> XCUIElement {
        app.buttons.matching(identifier: identifier).firstMatch
    }

    private struct Configuration {
        let baseURL: URL
        let readKey: String
        let writeKey: String
        let notificationWriteKey: String
        let webhookSecret: String
        let workoutID: String
        let webhookPath: String
        let setupCode: String
        var credentials: [String] { [readKey, writeKey, notificationWriteKey, webhookSecret, setupCode] }

        init(environment: [String: String]) throws {
            let prefix = "IRONROAD_OUTCOME_ACCEPTANCE_"
            let required = ["URL", "READ_KEY", "WRITE_KEY", "NOTIFICATION_WRITE_KEY", "WEBHOOK_SECRET", "WORKOUT_ID", "SETUP_CODE"]
            if required.allSatisfy({ environment[prefix + $0] == nil }) {
                throw XCTSkip("Set the IRONROAD_OUTCOME_ACCEPTANCE_* local QA variables to run outcome acceptance.")
            }
            guard required.allSatisfy({ !(environment[prefix + $0] ?? "").isEmpty }),
                  let url = URL(string: environment[prefix + "URL"]!), url.scheme == "https",
                  ["localhost", "127.0.0.1", "[::1]", "::1"].contains(url.host ?? "") else {
                throw AcceptanceFailure.requiresCompleteLocalConfiguration
            }
            baseURL = url
            readKey = environment[prefix + "READ_KEY"]!
            writeKey = environment[prefix + "WRITE_KEY"]!
            notificationWriteKey = environment[prefix + "NOTIFICATION_WRITE_KEY"]!
            webhookSecret = environment[prefix + "WEBHOOK_SECRET"]!
            workoutID = environment[prefix + "WORKOUT_ID"]!
            webhookPath = environment[prefix + "WEBHOOK_PATH"] ?? "/webhooks/hevy"
            setupCode = environment[prefix + "SETUP_CODE"]!
        }
    }

    private struct CachedWorkouts: Decodable { let workouts: [CachedWorkout] }
    private struct CachedWorkout: Decodable {
        struct Energy: Decodable {
            struct Check: Decodable {
                let id: String; let source: String; let toBalance: Int
                let xpChange: Double; let levelKept: Bool
            }
            let evidenceSource: String?; let status: String; let tier: String?
            let energyChecks: [Check]?
        }
        let id: String
        let title: String
        let recoveryEnergyXP: Energy?
    }

    private struct OutcomeList: Decodable {
        let outcomes: [Outcome]
        let unseenCount: Int
    }

    private struct RevisionReceipt: Decodable { let applied: Bool }
    private struct BodyMassState: Decodable {
        struct Latest: Decodable { let kilograms: Double; let source: String }
        let averageKilograms: Double
        let latest: Latest?
    }
    private struct SeenReceipt: Decodable { let seenAt: String? }
    private struct CorrectionList: Decodable {
        struct Item: Decodable { let kind: String; let correction: Correction? }
        let items: [Item]
        let unseenCount: Int
    }
    private struct Correction: Decodable {
        let id: String
        let cause: String
        let sourceWorkoutID: String?
        let presentation: Presentation
    }

    private struct Outcome: Decodable {
        struct Forge: Decodable { let forged: Int64; let remainderAfter: Int64 }
        let kinetics: Forge?
        struct Reward: Decodable { let dropID: String }
        let reward: Reward?
        struct SkillLevels: Decodable { let skill: String; let levelBefore: Int; let levelAfter: Int }
        struct Progression: Decodable { let skills: [SkillLevels] }
        let id: String
        let sourceWorkoutID: String
        let workoutTitle: String
        let totalXP: Double
        let totalLevelBefore: Int
        let totalLevelAfter: Int
        let skillAwards: [SkillLevels]
        let progression: Progression?
        let presentation: Presentation
        let seenAt: String?
    }

    private struct Presentation: Decodable {
        let title: String
        let actionIdentifier: String
        let actionTitle: String
    }

    private enum AcceptanceFailure: Error {
        case bannerWasNotAtAppTop
        case weightConfirmationWasNotReachable
        case skipWasNotReachable
        case skipDidNotRevealFacts
        case storedActionWasNotReachable
        case requiresCompleteLocalConfiguration
        case requiresEmptyDisposableInbox
        case requiredConnectionControlUnavailable
        case connectionProfileDidNotSave
        case requestRejected
        case terminalOutcomeTimedOut
        case seenReceiptTimedOut
    }
}
