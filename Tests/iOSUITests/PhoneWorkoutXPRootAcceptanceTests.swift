import XCTest

@MainActor
final class PhoneWorkoutXPRootAcceptanceTests: XCTestCase {
    func testSmallToastTapOpensFullCanonicalReceipt() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-demo-workout-xp"]
        app.launchEnvironment["IRONROAD_XP_TOAST_REVIEW_SECONDS"] = "60"
        var timing = ["testStarted": ProcessInfo.processInfo.systemUptime]
        timing["launchStarted"] = ProcessInfo.processInfo.systemUptime
        app.launch()
        timing["launchReturned"] = ProcessInfo.processInfo.systemUptime
        defer { app.terminate() }
        let open = app.buttons["phone.outcome.banner.open"]
        let exists = open.waitForExistence(timeout: 10)
        timing["bannerExistenceReturned"] = ProcessInfo.processInfo.systemUptime
        guard require(exists, "The actual parent button must exist.", stage: "banner-existence", app: app, timing: timing) else { return }
        let hittable = open.isHittable
        timing["hittabilityReturned"] = ProcessInfo.processInfo.systemUptime
        guard require(hittable, "The actual parent button must be hittable.", stage: "banner-hit", app: app, timing: timing) else { return }
        let smallStyle = app.descendants(matching: .any)["phone.celebration.small"].firstMatch.exists
        timing["smallStyleReturned"] = ProcessInfo.processInfo.systemUptime
        guard require(smallStyle, "The parent must contain the small XP toast.", stage: "small-style", app: app, timing: timing) else { return }
        timing["tapStarted"] = ProcessInfo.processInfo.systemUptime
        open.tap()
        timing["tapReturned"] = ProcessInfo.processInfo.systemUptime
        let detail = app.descendants(matching: .any)["phone.outcome.detail"].firstMatch
        let opened = detail.waitForExistence(timeout: 10)
        timing["detailWaitReturned"] = ProcessInfo.processInfo.systemUptime
        guard require(opened, "The parent tap must open the actual full canonical receipt.", stage: "canonical-detail", app: app, timing: timing) else { return }
        let copyPresent = app.staticTexts["+2 XP from Root tap proof."].waitForExistence(timeout: 10)
        timing["canonicalCopyReturned"] = ProcessInfo.processInfo.systemUptime
        guard require(copyPresent, "The actual canonical receipt must retain its frozen XP copy.", stage: "canonical-copy", app: app, timing: timing) else { return }
        capture(app, "workout-xp-root-full-receipt")
        detail.swipeUp()
        guard require(detail.exists, "The actual receipt must remain after scrolling.", stage: "receipt-scroll", app: app, timing: timing) else { return }
        capture(app, "workout-xp-root-receipt-scrolled")
    }

    private func require(_ condition: Bool, _ message: String, stage: String,
                         app: XCUIApplication, timing: [String: TimeInterval]) -> Bool {
        guard condition else {
            // Capture only after a genuine failed condition, before XCTest can
            // terminate the app. Nothing slow precedes the real two-second tap.
            capture(app, "workout-xp-root-tap-failure-screen")
            let hierarchy = Data(app.debugDescription.utf8)
            var bounded = Data(hierarchy.prefix(65_536))
            while String(data: bounded, encoding: .utf8) == nil { bounded.removeLast() }
            let text = XCTAttachment(data: Data(bounded), uniformTypeIdentifier: "public.utf8-plain-text")
            text.name = "workout-xp-root-tap-failure-hierarchy"; text.lifetime = .keepAlways; add(text)
            let proof: [String: Any] = ["stage": stage, "timelineSeconds": timing,
                "recordedAtUTC": ISO8601DateFormatter().string(from: Date()),
                "hierarchyOriginalBytes": hierarchy.count, "hierarchyTruncated": hierarchy.count > bounded.count]
            if let data = try? JSONSerialization.data(withJSONObject: proof, options: [.sortedKeys]), data.count <= 8_192 {
                let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
                attachment.name = "workout-xp-root-tap-failure-timing"; attachment.lifetime = .keepAlways; add(attachment)
            }
            XCTFail(message)
            return false
        }
        return true
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name; image.lifetime = .keepAlways; add(image)
    }
}
