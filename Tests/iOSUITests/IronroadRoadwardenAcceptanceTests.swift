import Foundation
import XCTest

/// Isolated display acceptance using production views. These launches have no
/// live connection, Health proof or reward writes. Screenshots are observed
/// simulator renders, not artwork approval or physical VoiceOver acceptance.
@MainActor
final class IronroadRoadwardenAcceptanceTests: XCTestCase {
    private var app: XCUIApplication!
    private let walkthrough = ["ordinary", "interruption", "arrival", "challenge", "board",
                               "progress", "verified", "stamp", "casket", "opening", "lamp",
                               "cosmetic", "farewell", "return"]

    func testCompleteWalkthroughKeepsProgressVerificationAndRewardsDistinct() {
        launch(beat: "ordinary")
        defer { app.terminate() }
        for (index, beat) in walkthrough.enumerated() {
            assertBeat(beat)
            assertLandmark(beat)
            if !["ordinary", "return"].contains(beat) {
                assertEventVocabulary()
                let rewardVisible = app.staticTexts["event.reward-in-bag"].exists
                XCTAssertEqual(rewardVisible, ["lamp", "cosmetic"].contains(beat), beat)
                XCTAssertFalse(app.staticTexts["Checking progress"].exists, beat)
            }
            if beat == "stamp" {
                let stamp = app.staticTexts["event.complete-stamp"]
                XCTAssertTrue(stamp.exists)
                XCTAssertGreaterThan(stamp.frame.height, 0)
                XCTAssertLessThanOrEqual(stamp.frame.maxY, app.buttons["event.continue"].frame.minY)
            }
            capture(String(format: "%02d-%@", index + 1, beat))
            guard beat != "return" else { continue }
            switch beat {
            case "arrival", "challenge", "verified", "stamp", "opening", "lamp", "cosmetic", "farewell":
                tap("event.continue")
            case "casket": tap("event.open-casket")
            default: tap("roadwarden.proof.next")
            }
        }
        // Review navigation changes only which display fixture is visible.
        tap("roadwarden.proof.previous")
        assertBeat("farewell")
        XCTAssertEqual(app.buttons["event.continue"].label, "Return")
    }

    func testSkipBackgroundAndExplicitRelaunchDoNotInventRecovery() {
        launch(beat: "arrival")
        defer { app.terminate() }
        assertBeat("arrival")
        tap("event.skip")
        assertBeat("board")
        XCTAssertEqual(element("event.proof-status").label, "Challenge in progress")
        XCTAssertFalse(app.staticTexts["event.reward-in-bag"].exists)
        backgroundAndReturn(to: "board")
        assertHittable(app.buttons["roadwarden.proof.next"])
        capture("skip-arrival-board-after-background")

        launch(beat: "lamp")
        assertBeat("lamp")
        XCTAssertTrue(app.staticTexts["event.reward-in-bag"].exists)
        tap("event.skip")
        assertBeat("return")
        capture("skip-verified-lamp-return")

        // This reconstructs an explicitly requested display beat. It does not
        // claim durable visit recovery; PhoneRandomEventStoreTests covers that
        // separate proof/presentation persistence contract.
        launch(beat: "opening")
        assertBeat("opening")
        backgroundAndReturn(to: "opening")
        assertHittable(app.buttons["event.continue"])
        capture("opening-after-background")
        launch(beat: "opening")
        assertBeat("opening")
        assertHittable(app.buttons["event.continue"])
        XCTAssertFalse(app.staticTexts["event.reward-in-bag"].exists)
        capture("explicit-opening-relaunch")
    }

    func testLargestTextReducedMotionPendingAndQuietRemainReadable() {
        launch(beat: "pending", largestText: true, reduceMotion: true)
        defer { app.terminate() }
        assertBeat("pending")
        let status = element("event.proof-status")
        reveal(status)
        XCTAssertEqual(status.label, "Checking progress")
        XCTAssertFalse(app.staticTexts["Challenge verified"].exists)
        XCTAssertFalse(app.staticTexts["event.reward-in-bag"].exists)
        XCTAssertFalse(app.buttons["event.continue"].exists)
        assertHittable(app.buttons["roadwarden.proof.next"])
        assertEventVocabulary()
        capture("largest-text-reduced-motion-pending")

        launch(beat: "challenge", largestText: true, reduceMotion: true)
        assertBeat("challenge")
        reveal(app.staticTexts["Cover 8 km in one outing"])
        assertHittable(app.buttons["event.continue"])
        assertEventVocabulary()
        capture("largest-text-reduced-motion-challenge")

        launch(beat: "quiet", largestText: true, reduceMotion: true)
        assertBeat("quiet")
        reveal(app.staticTexts["The road is quiet."])
        XCTAssertFalse(app.staticTexts["Challenge verified"].exists)
        XCTAssertFalse(app.staticTexts["event.reward-in-bag"].exists)
        assertEventVocabulary()
        capture("largest-text-reduced-motion-quiet")
    }

    private func launch(beat: String, largestText: Bool = false, reduceMotion: Bool = false) {
        continueAfterFailure = false
        app?.terminate()
        app = XCUIApplication()
        // Conflicting live-demo input deliberately proves the isolated branch
        // wins. No secret, setup code or server URL is supplied by this test.
        app.launchArguments = ["--ironroad-roadwarden-proof", "--ironroad-live-demo",
                               "--roadwarden-beat=\(beat)", "--roadwarden-grade=greater",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        if largestText { app.launchArguments.append("--roadwarden-largest-text") }
        if reduceMotion { app.launchArguments.append("--roadwarden-reduce-motion") }
        app.launch()
        assertBeat(beat, timeout: 15)
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func assertBeat(_ beat: String, timeout: TimeInterval = 5) {
        XCTAssertTrue(app.staticTexts["Appearance only · \(beat)"].waitForExistence(timeout: timeout), beat)
    }

    private func assertLandmark(_ beat: String) {
        switch beat {
        case "ordinary", "return":
            XCTAssertFalse(element("event.arrival-banner").exists)
            XCTAssertFalse(app.buttons["event.continue"].exists)
        case "interruption":
            XCTAssertTrue(app.staticTexts["A visitor has arrived"].exists)
        case "arrival":
            XCTAssertTrue(app.staticTexts["You've travelled far. Fancy going further?"].exists)
        case "challenge", "board":
            XCTAssertTrue(app.staticTexts["Cover 8 km in one outing"].exists)
        case "progress":
            XCTAssertEqual(element("event.proof-status").label, "Challenge in progress")
            XCTAssertTrue(app.staticTexts["4.6 / 8 km"].exists)
        case "verified", "stamp":
            XCTAssertEqual(element("event.proof-status").label, "Challenge verified")
            XCTAssertFalse(app.staticTexts["event.reward-in-bag"].exists)
        case "casket":
            XCTAssertEqual(app.buttons["event.open-casket"].label, "Open casket")
        case "opening":
            XCTAssertTrue(app.staticTexts["Your reward awaits."].exists)
        case "lamp":
            XCTAssertTrue(app.staticTexts["Greater lamp"].exists)
            XCTAssertEqual(app.staticTexts["event.reward-in-bag"].label, "Added to your inventory")
        case "cosmetic":
            XCTAssertTrue(app.staticTexts["Roadwarden's Boots"].exists)
            XCTAssertTrue(app.staticTexts["Cosmetic"].exists)
        case "farewell":
            XCTAssertTrue(app.staticTexts["The road is yours."].exists)
            XCTAssertEqual(app.buttons["event.continue"].label, "Return")
        default: XCTFail("Missing landmark for \(beat)")
        }
    }

    private func assertHittable(_ target: XCUIElement) {
        XCTAssertTrue(target.waitForExistence(timeout: 5), target.identifier)
        // One hittability query can take over 4 s when other builds share
        // the Mac, so five seconds allowed a single check; match the launch.
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: target)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed, target.identifier)
    }

    private func tap(_ id: String) {
        let target = app.buttons[id]
        assertHittable(target)
        target.tap()
    }

    private func reveal(_ target: XCUIElement) {
        for _ in 0..<8 {
            if target.exists && target.isHittable { return }
            let scroll = app.scrollViews.firstMatch
            XCTAssertTrue(scroll.exists, "A production scroll surface must be available")
            // At the largest text a fast swipe carries the page past a line
            // that was below the fold, so steer back when it overshoots.
            if target.exists && target.frame.midY < scroll.frame.minY {
                scroll.swipeDown(velocity: .slow)
            } else {
                scroll.swipeUp(velocity: .slow)
            }
        }
        XCTAssertTrue(target.exists && target.isHittable, target.label)
    }

    private func backgroundAndReturn(to beat: String) {
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 2)
            || app.state == .runningBackgroundSuspended)
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
        assertBeat(beat)
    }

    private func assertEventVocabulary() {
        // Called only on encounter/board/quiet or the interruption. The fixture
        // hides ordinary shell accessibility; its review footer has no game
        // copy. Never apply this rule to the ordinary Ironroad shell.
        let expression = try! NSRegularExpression(
            pattern: #"\b(set|sets|rep|reps|session|workout|training|daily|weekly)\b"#,
            options: .caseInsensitive)
        for text in app.staticTexts.allElementsBoundByIndex {
            let label = text.label
            XCTAssertNil(expression.firstMatch(in: label, range: NSRange(label.startIndex..., in: label)), label)
        }
        // Named exercise vocabulary requires source/content review; this
        // finite whole-word check deliberately makes no broader claim.
    }

    private func capture(_ name: String) {
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "roadwarden-native-\(name)"
        capture.lifetime = .keepAlways
        add(capture)
    }
}
