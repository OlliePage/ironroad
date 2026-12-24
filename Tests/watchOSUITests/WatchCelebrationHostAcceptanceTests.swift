import Darwin
import XCTest

/// ART418 positive control: Watch bootstrap and readability only.
/// Native content may fit without swiping; this does not qualify PR #415 scrolling.
@MainActor
final class WatchCelebrationHostAcceptanceTests: XCTestCase {
    private var app: XCUIApplication?
    override func setUpWithError() throws { continueAfterFailure = false }
    override func tearDown() { app?.terminate(); app = nil }

    func testLevelUpPlateRemainsReadableInItsNativeScrollingHost() {
        XCTContext.runActivity(named: "ART418 Watch bootstrap/readability only; no scrolling qualification") { _ in
            let app = launch("levelup")
            let heading = app.staticTexts["Level Up!"]
            XCTAssertTrue(heading.waitForExistence(timeout: 10))
            capture("watch-levelup-native-top")
            let final = app.staticTexts["You are now level 30."]
            let fits = final.exists && final.isHittable
                && app.frame.insetBy(dx: 4, dy: 24).contains(final.frame)
            let classification = fits
                ? "Content fits: noScrollClaim"
                : "Reveal needed: readability check only, no scroll qualification"
            XCTContext.runActivity(named: classification) { _ in
                reveal(final, in: app)
                assertVisible(final, in: app)
                capture("watch-levelup-native-bottom")
            }
        }
    }

    func testFullCanonicalOutcomeScrollsToItsExistingNativeAction() {
        let app = launch("celebration-outcome")
        XCTAssertTrue(app.descendants(matching: .any)["watch.outcome.detail"].waitForExistence(timeout: 10))
        let receipts = app.scrollViews.matching(identifier: "watch.outcome.detail")
        XCTAssertEqual(receipts.count, 1)
        // Measure the presented receipt, rather than the shorter background tab.
        let viewport = receipts.firstMatch.frame.intersection(app.frame)
        XCTAssertFalse(viewport.isEmpty)
        print("WATCH_OUTCOME_NATIVE_VIEWPORT \(viewport)")
        XCTAssertTrue(app.staticTexts["Level Up!"].firstMatch.waitForExistence(timeout: 10))
        capture("watch-outcome-native-top")
        let action = app.buttons["watch.outcome.action"]
        XCTAssertTrue(action.waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons.matching(identifier: "watch.outcome.action").count, 1)
        XCTAssertFalse(action.frame.isEmpty)
        XCTAssertGreaterThanOrEqual(action.frame.minY, viewport.maxY,
            "The existing enabled action starts below the usable native viewport")
        XCTAssertFalse(app.descendants(matching: .any)["watch.skills.screen"].exists)
        XCTAssertFalse(action.isHittable, "The full receipt action starts below the native viewport")
        let swipes = reveal(action, in: app, viewport: viewport)
        XCTAssertGreaterThan(swipes, 0, "Qualify actual native scrolling, not content that already fits")
        assertVisible(action, in: app, viewport: viewport)
        XCTAssertEqual(action.label, "View levels")
        capture("watch-outcome-native-action")
        action.tap()
        XCTAssertTrue(app.descendants(matching: .any)["watch.skills.screen"].waitForExistence(timeout: 10))
        let dismissed = expectation(for: NSPredicate(format: "exists == false"),
            evaluatedWith: app.descendants(matching: .any)["watch.outcome.detail"])
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 10), .completed)
        capture("watch-outcome-native-destination")
    }

    /// The external scoped driver sends the real simulated push only after this
    /// test has put our owned Watch on its Home screen. No live APNs account.
    func testNativeNotificationHostRetainsItsFrozenCopyWhileScrolling() {
        let app = launch("celebration-notification")
        let system = XCUIApplication(bundleIdentifier: "com.apple.Carousel")
        func requireNative(_ condition: Bool, _ phase: String) -> Bool {
            if !condition {
                capture("watch-native-notification-open-failure")
                let context = "WATCH_NATIVE_NOTIFICATION_FAILURE phase=\(phase)\n" + system.debugDescription
                var hierarchy = Data(context.utf8.prefix(16_384))
                while !hierarchy.isEmpty && String(data: hierarchy, encoding: .utf8) == nil {
                    hierarchy.removeLast()
                }
                let attachment = XCTAttachment(data: hierarchy, uniformTypeIdentifier: "public.utf8-plain-text")
                attachment.name = "watch-native-notification-open-failure-hierarchy"
                attachment.lifetime = .keepAlways
                add(attachment)
                print(String(data: hierarchy, encoding: .utf8) ?? "")
                fflush(nil)
            }
            XCTAssertTrue(condition, phase)
            return condition
        }
        guard requireNative(app.descendants(matching: .any)["watch.settings.screen"].waitForExistence(timeout: 10),
            "SETTINGS_NOT_PRESENT") else { return }
        let permission = app.buttons["Enable alerts"]
        if permission.exists {
            let monitor = addUIInterruptionMonitor(withDescription: "Owned Watch notification permission") { alert in
                guard alert.buttons["Allow"].exists else { return false }
                alert.buttons["Allow"].tap()
                return true
            }
            defer { removeUIInterruptionMonitor(monitor) }
            reveal(permission, in: app)
            permission.tap()
            app.tap()
        }
        guard requireNative(!app.descendants(matching: .any)["watch.outcome.detail"].exists,
            "CANONICAL_DESTINATION_ALREADY_PRESENT") else { return }
        let viewport = app.frame
        guard requireNative(viewport.origin == .zero
            && ((viewport.width == 162 && viewport.height == 197)
                || (viewport.width == 198 && viewport.height == 242)), "UNEXPECTED_WATCH_VIEWPORT") else { return }
        XCUIDevice.shared.press(.home)
        print("WATCH_CELEBRATION_NATIVE_PUSH_READY")
        fflush(nil)
        let alerts = system.alerts.containing(.image, identifier: "Ironroad")
        let alert = alerts.firstMatch
        let scrolls = alert.scrollViews
        let scroll = scrolls.firstMatch
        let dismissCells = scroll.descendants(matching: .cell).matching(NSPredicate(format: "label == %@", "Dismiss"))
        // The native sash exists during the short look; its long-look footer must arrive first.
        guard requireNative(dismissCells.firstMatch.waitForExistence(timeout: 45), "NATIVE_IRONROAD_LONG_LOOK_MISSING") else { return }
        guard requireNative(alerts.count == 1, "NATIVE_IRONROAD_ALERT_AMBIGUOUS") else { return }
        let icons = alert.images.matching(NSPredicate(format: "label == %@", "Ironroad"))
        guard requireNative(icons.count == 1 && scrolls.count == 1 && alert.frame == viewport,
            "NATIVE_ALERT_STRUCTURE_OR_GEOMETRY") else { return }
        let icon = icons.firstMatch
        guard requireNative(scroll.frame == viewport && !icon.frame.isEmpty
            && viewport.contains(icon.frame) && icon.isHittable, "NATIVE_SASH_NOT_VISIBLE_AT_TOP") else { return }
        capture("watch-native-notification-top")

        guard requireNative(dismissCells.count == 1, "NATIVE_DISMISS_CELL_AMBIGUOUS_OR_MISSING") else { return }
        let dismiss = dismissCells.firstMatch
        let initialDismissFrame = dismiss.frame
        guard requireNative(!initialDismissFrame.isEmpty && initialDismissFrame.minY >= viewport.maxY,
            "NATIVE_DISMISS_MUST_START_BELOW_VIEWPORT") else { return }
        var bottomSwipes = 0
        for _ in 0..<12 {
            if dismiss.exists && dismiss.isHittable && viewport.contains(dismiss.frame) { break }
            scroll.swipeUp()
            bottomSwipes += 1
        }
        guard requireNative(alerts.count == 1 && dismissCells.count == 1 && dismiss.exists,
            "NATIVE_BOTTOM_STRUCTURE_CHANGED") else { return }
        let bottomDismissFrame = dismiss.frame
        guard requireNative(dismissCells.count == 1 && bottomSwipes > 0 && !bottomDismissFrame.isEmpty
            && viewport.contains(bottomDismissFrame) && dismiss.isHittable
            && initialDismissFrame.minY - bottomDismissFrame.minY > 1, "NATIVE_BOTTOM_SCROLL_NOT_PROVEN") else { return }
        print("WATCH_NATIVE_NOTIFICATION_SCROLL swipes=\(bottomSwipes) initial=\(initialDismissFrame) bottom=\(bottomDismissFrame)")
        print("WATCH_NATIVE_NOTIFICATION_VISUAL_GATE_REQUIRED expected=Your Conditioning level is now 61.")
        fflush(nil)
        // Carousel exposes the custom plate as generic Others, not body text.
        // Root and peer must inspect the original top/bottom copy before acceptance.
        capture("watch-native-notification-bottom")

        var topSwipes = 0
        for _ in 0..<12 {
            if topSwipes > 0 && icon.exists && icon.isHittable && viewport.contains(icon.frame)
                && dismiss.exists && dismiss.frame.minY - bottomDismissFrame.minY > 1 { break }
            scroll.swipeDown()
            topSwipes += 1
        }
        guard requireNative(alerts.count == 1 && icons.count == 1 && icon.exists && dismiss.exists
            && topSwipes > 0 && !icon.frame.isEmpty
            && viewport.contains(icon.frame) && icon.isHittable
            && dismiss.frame.minY - bottomDismissFrame.minY > 1, "NATIVE_SASH_RETURN_SCROLL_NOT_PROVEN") else { return }
        print("WATCH_NATIVE_NOTIFICATION_DEFAULT_OPEN icon=Ironroad returnSwipes=\(topSwipes) frame=\(icon.frame)")
        fflush(nil)
        // The native app icon invokes Apple's default notification response.
        icon.tap()
        guard requireNative(app.wait(for: .runningForeground, timeout: 10), "NATIVE_DEFAULT_OPEN_NOT_FOREGROUND") else { return }
        guard requireNative(app.descendants(matching: .any)["watch.outcome.detail"].waitForExistence(timeout: 10),
            "NATIVE_DEFAULT_OPEN_CANONICAL_RECEIPT_MISSING") else { return }
        let receipts = app.scrollViews.matching(identifier: "watch.outcome.detail")
        guard requireNative(receipts.count == 1, "NATIVE_DEFAULT_OPEN_CANONICAL_RECEIPT_AMBIGUOUS") else { return }
        let receiptViewport = receipts.firstMatch.frame.intersection(app.frame)
        guard requireNative(!receiptViewport.isEmpty, "NATIVE_DEFAULT_OPEN_CANONICAL_VIEWPORT_EMPTY") else { return }
        let final = app.staticTexts["You are now level 61."].firstMatch
        guard requireNative(app.staticTexts["Level Up!"].firstMatch.waitForExistence(timeout: 10)
            && app.staticTexts["CONDITIONING"].firstMatch.exists
            && final.waitForExistence(timeout: 10), "NATIVE_DEFAULT_OPEN_WRONG_CANONICAL_COPY") else { return }
        // The canonical gain uses its own factual copy, rather than the frozen push wording.
        let beforeFrame = final.frame
        let beforeHittable = final.isHittable
        let beforeScreenshot = XCUIScreen.main.screenshot()
        var beforeHierarchy = Data(app.debugDescription.utf8.prefix(7_000))
        while !beforeHierarchy.isEmpty && String(data: beforeHierarchy, encoding: .utf8) == nil {
            beforeHierarchy.removeLast()
        }
        var captionSwipes = 0
        for _ in 0..<12 {
            guard requireNative(app.state == .runningForeground && receipts.count == 1
                && receipts.firstMatch.frame.intersection(app.frame) == receiptViewport,
                "NATIVE_CANONICAL_RECEIPT_CHANGED_BEFORE_DRAG") else { return }
            guard final.exists else { break }
            let frame = final.frame
            if final.isHittable && !frame.isEmpty && receiptViewport.contains(frame) { break }
            guard !frame.isEmpty && frame.height <= receiptViewport.height else { break }
            let gapBelow = frame.maxY - receiptViewport.maxY
            let gapAbove = receiptViewport.minY - frame.minY
            guard gapBelow > 0 || gapAbove > 0 else { break }
            let direction: CGFloat = gapBelow > 0 ? -1 : 1
            let gap = gapBelow > 0 ? gapBelow : gapAbove
            let distance = min(max(gap + 8, 16), receiptViewport.height * 0.25)
            let start = receipts.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let end = start.withOffset(CGVector(dx: 0, dy: direction * distance))
            let safeDragFrame = receiptViewport.insetBy(dx: 6, dy: 36)
            guard requireNative(safeDragFrame.contains(start.screenPoint) && safeDragFrame.contains(end.screenPoint),
                "NATIVE_CANONICAL_DRAG_OUTSIDE_VERIFIED_RECEIPT") else { return }
            // A short held drag avoids the measured 316pt loop overshoot past this 34pt caption.
            start.press(forDuration: 0.05, thenDragTo: end,
                withVelocity: XCUIGestureVelocity(rawValue: 80), thenHoldForDuration: 0.2)
            captionSwipes += 1
            let movedFrame = final.exists ? final.frame : .zero
            print("WATCH_NATIVE_CANONICAL_CAPTION_DRAG index=\(captionSwipes) before=\(frame) requested=\(direction * distance) after=\(movedFrame)")
            fflush(nil)
        }
        let afterExists = final.exists
        let afterFrame = afterExists ? final.frame : .zero
        let afterHittable = afterExists && final.isHittable
        if !afterHittable || afterFrame.isEmpty {
            let beforeAttachment = XCTAttachment(screenshot: beforeScreenshot)
            beforeAttachment.name = "watch-outcome-viewport-failure"
            beforeAttachment.lifetime = .keepAlways
            add(beforeAttachment)
            capture("watch-native-notification-open-failure")
            let geometry = "WATCH_NATIVE_CANONICAL_CAPTION_FAILURE swipes=\(captionSwipes) before=\(beforeFrame) beforeHittable=\(beforeHittable) after=\(afterFrame) afterExists=\(afterExists) afterHittable=\(afterHittable) viewport=\(receiptViewport)\n"
            var hierarchy = Data(geometry.utf8)
            hierarchy.append(Data("BEFORE\n".utf8))
            hierarchy.append(beforeHierarchy)
            hierarchy.append(Data("\nAFTER\n".utf8))
            var afterHierarchy = Data(app.debugDescription.utf8.prefix(8_000))
            while !afterHierarchy.isEmpty && String(data: afterHierarchy, encoding: .utf8) == nil {
                afterHierarchy.removeLast()
            }
            hierarchy.append(afterHierarchy)
            hierarchy = Data(hierarchy.prefix(16_384))
            while !hierarchy.isEmpty && String(data: hierarchy, encoding: .utf8) == nil {
                hierarchy.removeLast()
            }
            let attachment = XCTAttachment(data: hierarchy, uniformTypeIdentifier: "public.utf8-plain-text")
            attachment.name = "watch-native-notification-open-failure-hierarchy"
            attachment.lifetime = .keepAlways
            add(attachment)
            print(String(data: hierarchy, encoding: .utf8) ?? "")
            fflush(nil)
            XCTFail("Observed canonical caption is not hittable or has an empty frame")
            return
        }
        assertVisible(final, in: app, viewport: receiptViewport)
        capture("watch-native-notification-open-destination")
    }

    private func launch(_ screen: String) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "uk.co.ollie.ironroad.watch")
        self.app = app
        app.launchArguments = ["--watch-master-proof", screen,
            "-AppleLanguages", "(en-GB)", "-AppleLocale", "en_GB"]
        app.launch()
        XCTAssertTrue([162, 198].contains(Int(app.frame.width.rounded())), "Use an actual 162pt or 198pt Watch viewport")
        print("WATCH_NATIVE_VIEWPORT \(app.frame)")
        return app
    }

    @discardableResult
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, viewport: CGRect? = nil) -> Int {
        let usableFrame = viewport ?? app.frame.insetBy(dx: 4, dy: 24)
        for swipes in 0..<12 {
            if element.exists, element.isHittable, usableFrame.contains(element.frame) { return swipes }
            app.swipeUp()
        }
        return 12
    }

    private func assertVisible(_ element: XCUIElement, in app: XCUIApplication, viewport: CGRect? = nil, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.exists, file: file, line: line)
        XCTAssertTrue(element.isHittable, file: file, line: line)
        XCTAssertFalse(element.frame.isEmpty, file: file, line: line)
        let appFrame = app.frame
        let elementFrame = element.frame
        let usableFrame = viewport ?? appFrame.insetBy(dx: 4, dy: 24)
        let fits = usableFrame.contains(elementFrame)
        let geometry = "element=\(elementFrame) app=\(appFrame) usable=\(usableFrame)"
        if !fits {
            print("WATCH_OUTCOME_VIEWPORT_FAILURE \(geometry)")
            fflush(nil)
            capture("watch-outcome-viewport-failure")
            let scrolls = app.scrollViews
            let scrollCount = scrolls.count
            print("WATCH_OUTCOME_SCROLL_VIEWS count=\(scrollCount) recorded=\(min(scrollCount, 8))")
            for index in 0..<min(scrollCount, 8) {
                print("WATCH_OUTCOME_SCROLL_FRAME \(index)=\(scrolls.element(boundBy: index).frame)")
            }
            var hierarchy = Data(app.debugDescription.utf8.prefix(16_384))
            while !hierarchy.isEmpty && String(data: hierarchy, encoding: .utf8) == nil {
                hierarchy.removeLast()
            }
            let attachment = XCTAttachment(data: hierarchy, uniformTypeIdentifier: "public.utf8-plain-text")
            attachment.name = "watch-outcome-viewport-failure-hierarchy"
            attachment.lifetime = .keepAlways
            add(attachment)
            print("WATCH_OUTCOME_VIEWPORT_HIERARCHY " + (String(data: hierarchy, encoding: .utf8) ?? ""))
            fflush(nil)
        }
        XCTAssertTrue(fits, "Element must fit the actual Watch viewport; \(geometry)", file: file, line: line)
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

/// A workout's loot box: opened on the iPhone, which the Watch learns from the server's list, or from the Watch itself.
@MainActor
final class WatchResultBoxUITests: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "uk.co.ollie.ironroad.watch")
    private var action: XCUIElement { app.buttons["watch.outcome.action"] }
    private var chest: XCUIElement { app.buttons["watch.box.chest"] }

    override func setUp() { continueAfterFailure = false }

    private func launch(_ screen: String) {
        app.launchArguments = ["--watch-master-proof", screen]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["watch.outcome.detail"].waitForExistence(timeout: 30))
    }

    private func scroll(to element: XCUIElement) {
        for _ in 0..<12 where !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable, "\(element) cannot be reached")
    }

    private func attachPicture(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// From a result whose box waits to the page with the chest.
    private func goToTheChest(_ screen: String) {
        launch(screen)
        scroll(to: action)
        attachPicture("\(screen)-result")
        XCTAssertEqual(action.label, "Open loot")
        action.tap()
        XCTAssertTrue(chest.waitForExistence(timeout: 10), "The button should lead to the chest")
    }

    func testAResultShowsWhatWasInItsOpenedBoxAndLeadsToTheInventory() {
        launch("box-outcome")
        XCTAssertTrue(app.staticTexts["Lesser Lamp ×2"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Leather Hood"].exists)
        XCTAssertFalse(app.staticTexts["Sealed. Tap to open."].exists)
        scroll(to: action)
        attachPicture("watch-box-open")
        XCTAssertEqual(action.label, "View inventory")
        action.tap()
        XCTAssertTrue(app.descendants(matching: .any)["watch.inventory"].waitForExistence(timeout: 10))
    }

    func testABoxOpensOnTheWatchAndItsResultShowsWhatWasInIt() {
        goToTheChest("box-shut")
        attachPicture("watch-chest-shut")
        XCTAssertFalse(app.staticTexts["Leather Hood"].exists, "A shut chest must not name what is in it")
        chest.tap()
        XCTAssertTrue(app.staticTexts["Lesser Lamp ×2"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Leather Hood"].exists)
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == 'NEW'")).count, 1)
        attachPicture("watch-chest-open")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(action.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Lesser Lamp ×2"].exists)
        scroll(to: action)
        attachPicture("watch-result-afterwards")
        XCTAssertEqual(action.label, "View inventory")
    }

    func testABoxStaysShutWhenTheIPhoneIsAway() {
        goToTheChest("box-away")
        chest.tap()
        XCTAssertTrue(app.staticTexts["Bring your iPhone closer, then tap again."].waitForExistence(timeout: 10))
        attachPicture("watch-chest-phone-away")
        XCTAssertTrue(chest.isHittable)
        XCTAssertFalse(app.staticTexts["Leather Hood"].exists)
    }

    func testTheButtonUnderALongListCanBeReached() {
        goToTheChest("box-long")
        chest.tap()
        XCTAssertTrue(app.staticTexts["Stack-Pin Dirk"].waitForExistence(timeout: 10))
        attachPicture("watch-items-found")
        let inventory = app.buttons["watch.box.inventory"]
        scroll(to: inventory)
        attachPicture("watch-items-found-end")
        inventory.tap()
        XCTAssertTrue(app.descendants(matching: .any)["watch.inventory"].waitForExistence(timeout: 10))
    }
}
