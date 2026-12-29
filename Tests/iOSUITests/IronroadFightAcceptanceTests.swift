import XCTest

/// The fight-hand plan's Task 10 Step 7, made repeatable: play a real fight at
/// the moor den against a live server, from the phone, and check what the
/// server recorded. Skipped unless the runner is told where the server is:
///
///   TEST_RUNNER_IRONROAD_ACCEPTANCE_URL=https://localhost:8443
///   TEST_RUNNER_IRONROAD_ACCEPTANCE_READ_KEY=…      (qa/data/qa.env READ_API_KEY)
///   TEST_RUNNER_IRONROAD_ACCEPTANCE_WRITE_KEY=…     (qa/data/qa.env APP_WRITE_API_KEY)
///   TEST_RUNNER_IRONROAD_ACCEPTANCE_EXPECT=win|knockout   (what this ledger should produce)
///
/// The QA rig is the intended server (docs/operations/qa-rig.md, "Proving a
/// fight"): a fresh rig's level-1 ledger is knocked out; sixty replays of a
/// real session make it win; and only one with Endurance 50 can flee. The test
/// plays the simplest honest strategy, attack when it can and catch its breath
/// when it cannot, so the outcome is the ledger's, not the test's. Every submit
/// goes through the server's own replay, which rejects a fingerprint that does
/// not match, so an ending on screen is the fingerprint proof; the bag and pile
/// are read back over HTTP by the shell script that runs this test.
@MainActor
final class IronroadFightAcceptanceTests: XCTestCase {
    private var app: XCUIApplication!
    private var serverURL = ""
    private var readKey = ""
    private var writeKey = ""
    private var expectation = ""

    override func setUp() async throws {
        continueAfterFailure = false
        let env = ProcessInfo.processInfo.environment
        serverURL = env["IRONROAD_ACCEPTANCE_URL"] ?? ""
        readKey = env["IRONROAD_ACCEPTANCE_READ_KEY"] ?? ""
        writeKey = env["IRONROAD_ACCEPTANCE_WRITE_KEY"] ?? ""
        expectation = env["IRONROAD_ACCEPTANCE_EXPECT"] ?? "win"
        if serverURL.isEmpty || readKey.isEmpty || writeKey.isEmpty {
            throw XCTSkip("Set IRONROAD_ACCEPTANCE_URL, _READ_KEY and _WRITE_KEY to run the fight acceptance")
        }

        app = XCUIApplication()
        // A real launch: real networking, real Keychain, real fights. The
        // journey alone is a local demo that stands the avatar on the moor
        // den's leg (WorldMapRegion.lowlands, legIndex 8) and records nothing,
        // because a fresh QA ledger has no Move Points to walk there.
        app.launchArguments = ["--ironroad-demo-world", "--ironroad-demo-journey-leg=8"]
        app.launch()
        pointAppAtServer()
    }

    /// Not `async`: after a stopping failure an async tear-down waits for ever,
    /// whatever it does. docs/lessons-learned.md says why.
    override func tearDownWithError() throws {
        app?.terminate()
        app = nil
    }

    // MARK: The three endings

    func testFightToTheEndingThisLedgerEarns() throws {
        openTheDenAndFight()
        let outcome = playUntilTheEnding()
        switch expectation {
        case "win":
            XCTAssertEqual(outcome, "SPOILS", "a strong ledger should win at the moor den")
        case "knockout":
            XCTAssertEqual(outcome, "YOU WERE KNOCKED OUT", "a fresh ledger should be knocked out at the moor den")
            XCTAssertTrue(app.staticTexts["KEPT"].exists, "the knock-out lists what was kept")
            XCTAssertTrue(app.staticTexts["LEFT WHERE YOU FELL"].exists, "the knock-out lists the pile")
        default:
            XCTFail("IRONROAD_ACCEPTANCE_EXPECT must be win or knockout, not \(expectation)")
        }
        leaveTheEndingAndFindTheDenAgain()
    }

    func testFleeingReturnsToTheMapWithTheDenStillThere() throws {
        openTheDenAndFight()
        let flee = element("phone.fight.flee")
        XCTAssertTrue(flee.waitForExistence(timeout: 5), "the FLEE control is on the fight screen")
        guard flee.isEnabled else {
            throw XCTSkip("Run is locked for this ledger (Endurance below 50); flight is proven with one that has it")
        }
        // Each try is a roll, nine in ten at best, and costs Stamina. After a
        // failed one the bandit has its turn and a new turn begins, so a press
        // that did nothing does not pass for bad luck.
        let ending = element("phone.fight.ending"), turn = element("phone.fight.turn")
        for _ in 0..<8 where !ending.exists {
            let before = turn.label
            press(flee.isEnabled ? flee : element("phone.fight.end-turn"))
            let answered = XCTNSPredicateExpectation(
                predicate: NSPredicate { _, _ in ending.exists || turn.label != before }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [answered], timeout: 30), .completed, "the press did nothing in \(before)")
        }
        let outcome = waitForTheEnding()
        XCTAssertEqual(outcome, "YOU GET AWAY")
        leaveTheEndingAndFindTheDenAgain()
    }

    // MARK: Steps

    /// A ledger with unseen workout outcomes opens the newest one full-screen
    /// at launch (the level-up reveal); the inbox sheet can be open too, and the
    /// diary tasks those workouts finished are celebrated once no result is on
    /// show. All sit over the shell, so clear them before driving it.
    private func clearAnyOutcomePresentation() {
        for _ in 0..<6 {
            let detail = element("phone.outcome.detail")
            let inbox = element("phone.outcome.inbox")
            let celebration = element("phone.diary.celebration")
            if detail.waitForExistence(timeout: 2) {
                let close = app.buttons["Close"].firstMatch
                if close.exists { close.tap() } else { button("phone.outcome.action").tap() }
                _ = detail.waitForNonExistence(timeout: 5)
            } else if inbox.exists {
                app.buttons["Close"].firstMatch.tap()
                _ = inbox.waitForNonExistence(timeout: 5)
            } else if celebration.exists {
                button("phone.diary.celebration.close").tap()
                _ = celebration.waitForNonExistence(timeout: 5)
            } else {
                return
            }
        }
    }

    private func pointAppAtServer() {
        clearAnyOutcomePresentation()
        button("phone.navigation.settings").tap()
        assertVisible("phone.settings.screen")
        button("phone.settings.connection").tap()
        assertVisible("phone.settings.connection.screen")
        reveal("phone.settings.developer-disclosure").tap()
        replaceText(in: reveal("phone.settings.server-url"), with: serverURL)
        reveal("phone.settings.keys-disclosure").tap()
        replaceText(in: reveal("phone.settings.read-key"), with: readKey)
        replaceText(in: reveal("phone.settings.app-write-key"), with: writeKey)
        reveal("phone.settings.save").tap()
        // Save closes the panel when the profile is complete. The shell keeps a
        // closed page in the element tree, so ask for the panel it stood in.
        XCTAssertTrue(element("phone.shell.overlay").waitForNonExistence(timeout: 30), "settings should be dismissed after saving")
    }

    private func openTheDenAndFight() {
        clearAnyOutcomePresentation()
        assertVisible("phone.map.screen")
        let den = element("phone.map.node.moor")
        XCTAssertTrue(den.waitForExistence(timeout: 10), "the moor den is on the avatar's leg")
        den.tap()

        let encounter = element("phone.fight.encounter")
        let failed = element("phone.fight.failed")
        var opened = encounter.waitForExistence(timeout: 20)
        if !opened, element("phone.diary.celebration").exists {
            // It can come up just now, and take the tap.
            clearAnyOutcomePresentation()
            den.tap()
            opened = encounter.waitForExistence(timeout: 20)
        }
        if !opened {
            let tree = app.debugDescription
            let excerpt = tree.count > 6000 ? String(tree.suffix(6000)) : tree
            XCTFail(failed.exists
                ? "opening the fight failed: \(failed.label)"
                : "no encounter card after tapping the den; screen was:\n\(excerpt)")
        }
        button("phone.fight.encounter.fight").tap()
        assertVisible("phone.fight.screen")
    }

    /// Attack when affordable, otherwise catch breath, then end the turn, until
    /// the fight is over. Sixty turns is far past any real fight's length.
    private func playUntilTheEnding() -> String {
        let ending = element("phone.fight.ending")
        for _ in 0..<60 {
            if ending.exists { break }
            let attack = element("phone.fight.card.attack-0")
            let breath = element("phone.fight.card.catch-breath")
            let endTurn = element("phone.fight.end-turn")
            if attack.exists, attack.isEnabled {
                press(attack)
            } else if breath.exists, breath.isEnabled {
                press(breath)
            }
            if ending.exists { break }
            if endTurn.exists, endTurn.isEnabled {
                press(endTurn)
            }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.4))
        }
        return waitForTheEnding()
    }

    /// The hand takes nothing while a blow is on the stage, so this waits for it.
    private func press(_ target: XCUIElement) {
        let ending = element("phone.fight.ending")
        let free = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in ending.exists || target.isHittable }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [free], timeout: 15), .completed, "\(target) never took a touch")
        if !ending.exists { target.tap() }
    }

    /// The ending overlay shows while the plays are submitted; its CONTINUE
    /// control is disabled until the server has replayed and answered.
    private func waitForTheEnding() -> String {
        let ending = element("phone.fight.ending")
        XCTAssertTrue(ending.waitForExistence(timeout: 30), "the fight reaches an ending")
        let cont = element("phone.fight.ending.continue")
        let retry = element("phone.fight.ending.retry")
        let deadline = Date(timeIntervalSinceNow: 30)
        while Date() < deadline {
            if retry.exists {
                XCTFail("the server rejected the fight: \(app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " | "))")
                return ""
            }
            if cont.exists, cont.isEnabled { break }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.3))
        }
        XCTAssertTrue(cont.isEnabled, "the ending is recorded, not still submitting")
        for banner in ["SPOILS", "YOU WERE KNOCKED OUT", "YOU GET AWAY"] where app.staticTexts[banner].exists {
            return banner
        }
        return ""
    }

    private func leaveTheEndingAndFindTheDenAgain() {
        button("phone.fight.ending.continue").tap()
        XCTAssertTrue(element("phone.fight.ending").waitForNonExistence(timeout: 5))
        XCTAssertTrue(element("phone.map.node.moor").waitForExistence(timeout: 10), "the den is still on the map")
    }

    // MARK: Helpers

    /// The connection page builds its rows as they come into view, and the pill
    /// floats over its foot: a touch meant for a row down there lands on the
    /// pill, which opens the page afresh. So scroll until the row is clear of
    /// the pill and of a keyboard. The drag keeps to the upper half.
    private func reveal(_ identifier: String) -> XCUIElement {
        let target = element(identifier)
        let page = element("phone.settings.connection.screen")
        let covers = [element("phone.resources.island"), app.keyboards.firstMatch]
        func isClear() -> Bool {
            let foot = covers.filter(\.exists).map(\.frame.minY).min() ?? page.frame.maxY
            return target.exists && !target.frame.isEmpty && target.frame.maxY <= foot
        }
        for _ in 0..<8 {
            if isClear() { return target }
            page.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.2)))
        }
        XCTFail("\(identifier) does not come clear of the pill or the keyboard.")
        return target
    }

    /// Delete only clears what stands before the cursor, and a tap leaves the
    /// cursor where it lands, so this taps behind the text, and again while
    /// anything of a long one is left.
    private func replaceText(in field: XCUIElement, with value: String) {
        XCTAssertTrue(field.waitForExistence(timeout: 5), "missing settings field \(field)")
        for _ in 0..<4 {
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
            let existing = (field.value as? String) ?? ""
            if existing.isEmpty || existing == field.placeholderValue { break }
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count))
        }
        field.typeText(value)
        // Keys arrive one at a time, so on a busy Mac the field can still be half full when
        // first read. The message must not show what it holds: that can be a key.
        let typed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in field.value as? String == value }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [typed], timeout: 30), .completed, "\(field) holds what was typed and nothing else")
    }

    private func assertVisible(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element(identifier).waitForExistence(timeout: 30), "Expected visible surface \(identifier)", file: file, line: line)
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func button(_ identifier: String) -> XCUIElement {
        app.buttons.matching(identifier: identifier).firstMatch
    }
}
