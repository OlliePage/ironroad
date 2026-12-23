import UIKit
import Vision
import XCTest

/// Full app renders, using isolated data and the production screen hierarchy.
/// Attachments are never cropped, repainted or assembled from mockup elements.
@MainActor
final class IronroadNativeReviewTests: XCTestCase {
    private var app: XCUIApplication!

    private func launch() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-inventory-review", "--ironroad-review-equipped"]
        app.launchEnvironment["IRONROAD_REVIEW_BALANCE"] = "8"
        app.launch()
    }
    func testSettingsSimpleControlsStayOnOverview() {
        launch()
        defer { app.terminate() }
        open("settings", screen: "phone.settings.screen")
        for name in ["sleep", "prayer", "decay"] {
            XCTAssertTrue(app.switches["phone.settings.\(name).toggle"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["phone.settings.\(name)"].exists)
        }
        capture("settings-inline-top")
        let decay = app.switches["phone.settings.decay.toggle"]
        let scroll = app.scrollViews["phone.settings.screen"]
        let viewport = scroll.frame.intersection(app.frame).insetBy(dx: 0, dy: 24)
        for _ in 0..<12 {
            if decay.isHittable && viewport.contains(decay.frame) { break }
            let movesUp = decay.frame.midY > viewport.midY
            let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: movesUp ? 0.65 : 0.35))
            let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: movesUp ? 0.45 : 0.55))
            start.press(forDuration: 0.1, thenDragTo: end)
        }
        XCTAssertTrue(decay.isHittable)
        XCTAssertTrue(viewport.contains(decay.frame))
        capture("settings-inline-decay")
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }
    private func open(_ destination: String, screen: String) {
        app.buttons["phone.navigation.\(destination)"].tap()
        XCTAssertTrue(element(screen).waitForExistence(timeout: 5), app.debugDescription)
    }
    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "native-review-\(name)"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// A pushed page's scroll area starts below Back, so its rows clip there
    /// instead of scrolling under the button (Ollie's captures, 25 Sep 2026).
    private func assertBackAbovePage(containing id: String) {
        let back = app.buttons["phone.panel.back"]
        let page = app.scrollViews.containing(.any, identifier: id).firstMatch
        XCTAssertTrue(back.isHittable)
        XCTAssertTrue(page.exists, app.debugDescription)
        XCTAssertGreaterThanOrEqual(page.frame.minY, back.frame.maxY - 1)
        page.swipeUp()
        XCTAssertTrue(back.isHittable)
        XCTAssertGreaterThanOrEqual(page.frame.minY, back.frame.maxY - 1)
    }

    private func assertHomeRoutes() {
        let number = element("phone.home.fitness")
        let routes = element("phone.home.fitness-routes")
        XCTAssertTrue(routes.isHittable)
        XCTAssertLessThan(number.frame.maxX, routes.frame.minX)
        XCTAssertTrue(app.buttons["phone.home.fitness-wiki"].isHittable)
        XCTAssertFalse(element("phone.fitness.guide").exists)
    }

    func testAdventureLogTabsRemainReachableAfterSwitchingAndReopening() {
        launch()
        defer { app.terminate() }
        XCTAssertTrue(element("phone.world.closed-gate").waitForExistence(timeout: 10))
        open("adventure-log", screen: "phone.adventure-log.screen")

        let workouts = app.buttons["phone.adventure-log.tab.workouts"]
        let lifts = app.buttons["phone.adventure-log.tab.lifts"]
        XCTAssertTrue(workouts.waitForExistence(timeout: 5))
        XCTAssertTrue(workouts.isHittable)
        XCTAssertTrue(lifts.isHittable)
        capture("log-workouts-in-shell")

        lifts.tap()
        XCTAssertTrue(element("phone.log.lifts").waitForExistence(timeout: 5))
        XCTAssertTrue(workouts.isHittable)
        XCTAssertTrue(lifts.isHittable)
        capture("log-lifts-in-shell")
        workouts.tap()
        XCTAssertTrue(element("phone.log.lifts").waitForNonExistence(timeout: 5),
                      "Switching to Workouts must replace the Lifts content")

        open("home", screen: "phone.home.screen")
        open("adventure-log", screen: "phone.adventure-log.screen")
        XCTAssertTrue(workouts.isHittable)
        XCTAssertTrue(lifts.isHittable)
        capture("log-reopened-in-shell")
    }

    /// TestFlight build 3581 (8 Oct 2026) showed the Log's tab row smeared by a
    /// system scroll-edge blur after earlier work had already removed the empty
    /// navigation bar. The composited screen (which includes system blur) is
    /// cropped to the tab buttons after every navigation step; each crop must
    /// stay nearly as sharp as the first and still read as the tab names.
    func testAdventureLogTabsStaySharpThroughNavigation() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-activity-receipts"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(element("phone.world.closed-gate").waitForExistence(timeout: 10))
        open("adventure-log", screen: "phone.adventure-log.screen")

        let workouts = app.buttons["phone.adventure-log.tab.workouts"]
        let lifts = app.buttons["phone.adventure-log.tab.lifts"]
        let collections = app.buttons["phone.adventure-log.tab.collections"]
        XCTAssertTrue(collections.waitForExistence(timeout: 5), "The three-tab layout is the reported one.")
        let back = app.buttons["phone.panel.back"]
        let baseline = try assertTabsSharp("baseline", against: nil)

        element("phone.adventure-log.screen").swipeUp()
        element("phone.adventure-log.screen").swipeDown()
        _ = try assertTabsSharp("after-scroll", against: baseline)

        let workout = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Full body")).firstMatch
        XCTAssertTrue(workout.waitForExistence(timeout: 10), app.debugDescription)
        workout.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(workouts.waitForExistence(timeout: 5))
        _ = try assertTabsSharp("after-workout-and-back", against: baseline)

        workout.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.0, dy: 0.5))
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)),
                   withVelocity: .slow, thenHoldForDuration: 0.3)
        if back.exists { back.tap() }
        XCTAssertTrue(workouts.waitForExistence(timeout: 5))
        _ = try assertTabsSharp("after-cancelled-swipe-back", against: baseline)

        lifts.tap()
        XCTAssertTrue(element("phone.log.lifts").waitForExistence(timeout: 5))
        let lift = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "phone.log.lifts.lift.")).firstMatch
        if lift.waitForExistence(timeout: 3) {
            lift.tap()
            XCTAssertTrue(back.waitForExistence(timeout: 5))
            back.tap()
        }
        _ = try assertTabsSharp("after-lift-and-back", against: baseline)

        workouts.tap()
        collections.tap()
        // Both collections are on the tab itself; there is no page to come
        // back from.
        XCTAssertTrue(element("phone.item-log.screen").waitForExistence(timeout: 5))
        XCTAssertTrue(element("phone.pets.screen").exists)
        XCTAssertFalse(back.exists)
        _ = try assertTabsSharp("on-collections", against: baseline)

        workouts.tap()
        open("home", screen: "phone.home.screen")
        open("adventure-log", screen: "phone.adventure-log.screen")
        _ = try assertTabsSharp("after-home-and-reopen", against: baseline)

        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(element("phone.adventure-log.screen").waitForExistence(timeout: 10))
        _ = try assertTabsSharp("after-background", against: baseline)
    }

    /// Tapping a skill tile on a workout lists the exercises that earned it,
    /// largest first, adding up to the tile. Full body's Back is the demo
    /// fixture's Deadlift (112) and Pull-up (44), 156 in all.
    func testWorkoutSkillTileOpensItsXPSources() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-activity-receipts"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(element("phone.world.closed-gate").waitForExistence(timeout: 10))
        open("adventure-log", screen: "phone.adventure-log.screen")

        let workout = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Full body")).firstMatch
        XCTAssertTrue(workout.waitForExistence(timeout: 10), app.debugDescription)
        workout.tap()
        XCTAssertTrue(app.staticTexts["TAP A SKILL"].waitForExistence(timeout: 5), app.debugDescription)
        let tile = app.buttons["phone.workout.skill-tile.back"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(tile.label.contains("156"), tile.label)
        capture("workout-tap-a-skill")
        tile.tap()

        XCTAssertTrue(element("phone.workout.skill-sources").waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["XP SOURCES"].exists)
        XCTAssertTrue(app.staticTexts["FROM 2 OF 5 EXERCISES"].exists, app.debugDescription)
        XCTAssertTrue(app.staticTexts["+156"].exists, app.debugDescription)
        let deadlift = app.buttons["phone.workout.skill-source.exercise-2"]
        let pullUp = app.buttons["phone.workout.skill-source.exercise-3"]
        XCTAssertTrue(deadlift.exists && pullUp.exists, app.debugDescription)
        XCTAssertTrue(deadlift.label.contains("Deadlift") && deadlift.label.contains("+112"), deadlift.label)
        XCTAssertTrue(pullUp.label.contains("Pull-up") && pullUp.label.contains("+44"), pullUp.label)
        XCTAssertLessThan(deadlift.frame.minY, pullUp.frame.minY, "Largest source first")
        XCTAssertFalse(app.buttons["phone.workout.skill-source.exercise-0"].exists, "Bench Press earned no Back XP")
        capture("workout-skill-sources")

        deadlift.tap()
        XCTAssertTrue(app.staticTexts["EXERCISE 3"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["SETS"].exists)
        capture("workout-skill-sources-exercise")

        let back = app.buttons["phone.panel.back"]
        back.tap()
        XCTAssertTrue(element("phone.workout.skill-sources").waitForExistence(timeout: 5), app.debugDescription)
        back.tap()
        XCTAssertTrue(app.buttons["phone.workout.skill-tile.back"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(element("phone.workout.skill-sources").waitForNonExistence(timeout: 5))
    }

    /// With a muscle-memory bonus (20) and an activity no exercise owns (10) on
    /// Back, each has its own card, neither opens anything, and the cards still
    /// add up to the tile: 112 + 44 + 20 + 10 = 186.
    func testWorkoutSkillSourcesShowBonusAndUnownedActivityCards() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-activity-receipts", "--ironroad-skill-sources-review"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(element("phone.world.closed-gate").waitForExistence(timeout: 10))
        open("adventure-log", screen: "phone.adventure-log.screen")

        let workout = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Full body")).firstMatch
        XCTAssertTrue(workout.waitForExistence(timeout: 10), app.debugDescription)
        workout.tap()
        let tile = app.buttons["phone.workout.skill-tile.back"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(tile.label.contains("186"), tile.label)
        tile.tap()

        XCTAssertTrue(element("phone.workout.skill-sources").waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["+186"].exists, app.debugDescription)
        let bonus = element("phone.workout.skill-source.muscle-memory")
        let activity = element("phone.workout.skill-source.activity-demo-unowned-rowing")
        XCTAssertTrue(bonus.exists && activity.exists, app.debugDescription)
        XCTAssertFalse(app.buttons["phone.workout.skill-source.muscle-memory"].exists, "Muscle memory opens nothing")
        XCTAssertFalse(app.buttons["phone.workout.skill-source.activity-demo-unowned-rowing"].exists, "The activity opens nothing")
        XCTAssertTrue(app.staticTexts["BONUS, 11% OF BACK"].exists, app.debugDescription)
        XCTAssertTrue(app.buttons["phone.workout.skill-source.exercise-2"].exists, "Exercises still open their page")
        capture("workout-skill-sources-bonus")
    }

    /// A workout whose Log row wears the rosette names the lift and the gain
    /// before any scrolling, and opens the exercise and the set that made it.
    /// Full body's Deadlift: 100 kg for 5, 110 kg to 116.7 kg.
    func testAWorkoutWithARosetteNamesItsLiftAndOpensTheSetThatMadeIt() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-activity-receipts", "--ironroad-new-best-review"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(element("phone.world.closed-gate").waitForExistence(timeout: 10))
        open("adventure-log", screen: "phone.adventure-log.screen")

        let workout = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Full body")).firstMatch
        XCTAssertTrue(workout.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(workout.descendants(matching: .any)["phone.personal-best.rosette"].firstMatch.exists, app.debugDescription)
        workout.tap()

        let best = app.buttons["phone.workout.new-best.2"]
        XCTAssertTrue(best.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(element("phone.shell.overlay").frame.contains(best.frame), "On screen before any scrolling: \(best.frame)")
        XCTAssertLessThan(best.frame.maxY, app.staticTexts["XP GAINED"].frame.minY, "Before the XP it earned")
        XCTAssertTrue(best.label.contains("Deadlift") && best.label.contains("+6.7 kg"), best.label)
        capture("workout-new-best")

        app.buttons["phone.workout.skill-tile.back"].tap()
        let deadlift = app.buttons["phone.workout.skill-source.exercise-2"]
        XCTAssertTrue(deadlift.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(deadlift.descendants(matching: .any)["phone.personal-best.rosette"].firstMatch.exists, app.debugDescription)
        let pullUp = app.buttons["phone.workout.skill-source.exercise-3"]
        XCTAssertTrue(pullUp.exists, app.debugDescription)
        XCTAssertFalse(pullUp.descendants(matching: .any)["phone.personal-best.rosette"].firstMatch.exists, "Pull-up set none")
        capture("workout-new-best-skill-sources")
        app.buttons["phone.panel.back"].tap()

        XCTAssertTrue(best.waitForExistence(timeout: 5), app.debugDescription)
        best.tap()
        XCTAssertTrue(app.staticTexts["EXERCISE 3"].waitForExistence(timeout: 5), app.debugDescription)
        let mark = element("phone.workout.set.0.new-best")
        XCTAssertTrue(mark.waitForExistence(timeout: 5), app.debugDescription)
        capture("workout-new-best-exercise")
        app.buttons.containing(.any, identifier: "phone.workout.set.0.new-best").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["SET METRICS"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["+6.7 kg"].exists, app.debugDescription)
        capture("workout-new-best-set")
    }

    /// Crops the composited screen to the union of the tab buttons, attaches it,
    /// and returns its sharpness (mean absolute neighbouring-pixel difference).
    @discardableResult
    private func assertTabsSharp(_ step: String, against baseline: Double?) throws -> Double {
        let frames = ["workouts", "lifts", "collections"].map { app.buttons["phone.adventure-log.tab.\($0)"].frame }
        let union = frames.dropFirst().reduce(frames[0]) { $0.union($1) }
        let screenshot = XCUIScreen.main.screenshot().image
        let scale = screenshot.scale
        let region = CGRect(x: union.minX * scale, y: union.minY * scale,
                            width: union.width * scale, height: union.height * scale)
        let cropped = try XCTUnwrap(screenshot.cgImage?.cropping(to: region.integral), step)
        let attachment = XCTAttachment(image: UIImage(cgImage: cropped))
        attachment.name = "log-tabs-\(step)"; attachment.lifetime = .keepAlways; add(attachment)

        let sharpness = Self.sharpness(of: cropped)
        if let baseline {
            XCTAssertGreaterThanOrEqual(sharpness, baseline * 0.6,
                "Tabs blurred \(step): sharpness \(sharpness) against baseline \(baseline)")
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: cropped).perform([request])
        let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string.lowercased() }.joined(separator: " ")
        for name in ["workouts", "lifts", "collections"] {
            XCTAssertTrue(text.contains(name), "Tabs unreadable \(step): \(text)")
        }
        return sharpness
    }

    private static func sharpness(of image: CGImage) -> Double {
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height)
        guard let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return 0 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var total = 0
        for y in 0..<(height - 1) {
            for x in 0..<(width - 1) {
                let here = Int(pixels[y * width + x])
                total += abs(here - Int(pixels[y * width + x + 1])) + abs(here - Int(pixels[(y + 1) * width + x]))
            }
        }
        return Double(total) / Double(max(1, (width - 1) * (height - 1)))
    }

    func testFullAppScreenTour() {
        launch()
        defer { app.terminate() }
        XCTAssertTrue(element("phone.world.closed-gate").waitForExistence(timeout: 10))
        capture("01-closed-world")
        XCTAssertFalse(app.buttons["phone.navigation.map"].isEnabled)
        let top = ["skills", "quests", "inventory", "worn-equipment", "wiki"].map { app.buttons["phone.navigation.\($0)"] }
        XCTAssertTrue(top.allSatisfy { app.frame.contains($0.frame) })
        for pair in zip(top, top.dropFirst()) { XCTAssertLessThan(pair.0.frame.minX, pair.1.frame.minX) }
        // Each of the five is tapped on this tour and has to open its page.
        // `isHittable` cannot stand in for that: since 4 October the system's
        // hit test often finds nothing on the bar, while a tap there works.
        open("wiki", screen: "phone.wiki.index")

        open("home", screen: "phone.home.screen")
        capture("02-home")
        assertHomeRoutes()
        app.buttons["phone.home.fitness-wiki"].tap()
        XCTAssertTrue(element("phone.wiki.article.fitness").waitForExistence(timeout: 5))
        app.buttons["phone.navigation.skills"].tap()
        XCTAssertTrue(app.buttons["phone.skills.chest"].waitForExistence(timeout: 5))
        XCTAssertTrue(element("phone.resources.island").exists)
        XCTAssertFalse(element("phone.fitness.guide").exists)
        XCTAssertTrue(app.buttons["phone.skills.prayer"].isHittable)
        let total = element("phone.skills.total-level")
        XCTAssertTrue(total.isHittable)
        XCTAssertEqual(total.frame.midX, element("phone.skills.grid").frame.midX, accuracy: 3)
        capture("04-skills")
        app.buttons["phone.skills.fitness"].tap()
        XCTAssertTrue(element("phone.fitness.guide").waitForExistence(timeout: 5))
        XCTAssertLessThan(element("phone.fitness.guide").frame.height, app.frame.height * 0.4)
        capture("05-dark-level-guide")
        app.buttons["phone.fitness.read-guide"].tap()
        XCTAssertTrue(element("phone.wiki.article.fitness").waitForExistence(timeout: 5))
        capture("06-wiki-fitness")
        element("phone.wiki.article.fitness").swipeUp()
        capture("07-wiki-fitness-requirements")
        // A visible, local back control returns to the permanent Wiki index.
        element("phone.wiki.article.fitness").swipeDown()
        app.buttons["phone.wiki.back"].tap()
        XCTAssertTrue(app.buttons["phone.wiki.topic.fitness"].waitForExistence(timeout: 5))
        capture("08-wiki-index")
        app.buttons["phone.wiki.topic.kinetics"].tap()
        XCTAssertTrue(element("phone.wiki.article.kinetics").waitForExistence(timeout: 5))
        capture("09-wiki-kinetics")

        // Without a visitor, Challenges opens achievements directly.
        open("quests", screen: "notice-board.achievements")
        capture("10-quests-retained")
        open("inventory", screen: "phone.inventory.screen")
        let coinSlots = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'phone.inventory.slot.' AND identifier CONTAINS '.content.kinetics'"))
        XCTAssertEqual(Set(coinSlots.allElementsBoundByIndex.map(\.identifier)).count, 1)
        capture("11-inventory")
        open("worn-equipment", screen: "phone.equipment.screen")
        XCTAssertTrue(app.buttons["phone.resources.connect"].exists)
        XCTAssertFalse(element("phone.fitness.guide").exists)
        for slot in ["head", "cape", "neck", "ammunition", "weapon", "body", "shield", "legs", "hands", "feet", "ring"] {
            XCTAssertTrue(element("phone.equipment.slot.\(slot)").exists)
        }
        capture("12-equipment")
        element("phone.equipment.screen").swipeUp()
        capture("13-equipment-bonuses")
        open("adventure-log", screen: "phone.adventure-log.screen")
        capture("14-adventure-log")
        app.buttons["phone.notifications.bell"].tap()
        XCTAssertTrue(app.buttons["phone.notifications.mark-all-read"].waitForExistence(timeout: 5))
        capture("15-notifications")
        app.buttons["phone.notifications.bell"].tap()
        open("settings", screen: "phone.settings.screen")
        capture("16-settings")
        XCTAssertTrue(app.buttons["phone.navigation.settings"].exists)
        app.buttons["phone.settings.body-mass"].tap()
        XCTAssertTrue(element("phone.body-mass.screen").waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "phone.panel.back").count, 1)
        capture("19-settings-body-weight")
        app.buttons["phone.panel.back"].tap()
        app.buttons["phone.settings.notifications"].tap()
        XCTAssertTrue(element("phone.settings.notifications.screen").waitForExistence(timeout: 5))
        capture("20-settings-notifications")
        app.buttons["phone.panel.back"].tap()
        app.buttons["phone.settings.connection"].tap()
        XCTAssertTrue(element("phone.settings.connection.screen").waitForExistence(timeout: 5))
        capture("21-settings-connection")
        app.buttons["phone.panel.back"].tap()
        XCTAssertTrue(app.switches["phone.settings.sleep.toggle"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["phone.settings.prayer.toggle"].exists)
        XCTAssertTrue(app.switches["phone.settings.decay.toggle"].exists)
        XCTAssertFalse(app.buttons["phone.settings.sleep"].exists)
        XCTAssertFalse(app.buttons["phone.settings.prayer"].exists)
        XCTAssertFalse(app.buttons["phone.settings.decay"].exists)
        capture("22-settings-inline-toggles")
        app.buttons["phone.settings.whats-new"].tap()
        XCTAssertTrue(element("phone.settings.whats-new.screen").waitForExistence(timeout: 5))
        capture("23-settings-whats-new")
        app.buttons["phone.panel.back"].tap()
        app.buttons["phone.settings.workout-diagnostics"].tap()
        XCTAssertTrue(element("phone.settings.diagnostics.screen").waitForExistence(timeout: 5))
        capture("17-settings-diagnostics")
        open("skills", screen: "phone.skills.screen")
        app.buttons["phone.skills.chest"].tap()
        XCTAssertTrue(element("phone.skill.chest.detail").waitForExistence(timeout: 5))
        capture("18-skill-detail")
        assertBackAbovePage(containing: "phone.skill.chest.hero")
        capture("18b-skill-detail-scrolled")
        app.buttons["phone.navigation.inventory"].tap()
        app.buttons["phone.navigation.skills"].tap()
        XCTAssertTrue(app.buttons["phone.skills.chest"].waitForExistence(timeout: 5))
        XCTAssertFalse(element("phone.skill.chest.detail").exists)
    }

    func testCompactPhoneLayout() {
        launch()
        defer { app.terminate() }
        XCTAssertTrue(element("phone.world.closed-gate").waitForExistence(timeout: 10))
        open("home", screen: "phone.home.screen")
        assertHomeRoutes()
        capture("compact-05-home")
        open("settings", screen: "phone.settings.screen")
        capture("compact-06-settings")
        app.buttons["phone.settings.body-mass"].tap()
        XCTAssertTrue(element("phone.body-mass.screen").waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "phone.panel.back").count, 1)
        capture("compact-07-body-weight")
        app.buttons["phone.panel.back"].tap()
        // The Atrophy row (2eb64c2a, decay pause) added a sixth entry to
        // "YOUR PREFERENCES", pushing "Workout diagnostics" below the fold
        // on this device. Scroll to it first, the same way testFullAppScreenTour's
        // plain .tap() already auto-scrolls to reach it.
        element("phone.settings.screen").swipeUp()
        XCTAssertTrue(app.buttons["phone.settings.workout-diagnostics"].isHittable)
        open("skills", screen: "phone.skills.screen")
        XCTAssertTrue(app.buttons["phone.skills.prayer"].isHittable)
        XCTAssertTrue(element("phone.skills.total-level").isHittable)
        XCTAssertTrue(element("phone.resources.island").exists)
        capture("compact-01-skills")
        // The heading is one button from edge to edge, not only its words.
        app.buttons["phone.skills.fitness"].tap(at: CGVector(dx: 0.06, dy: 0.85))
        let guide = element("phone.fitness.guide")
        XCTAssertTrue(guide.waitForExistence(timeout: 5))
        XCTAssertTrue(app.frame.contains(guide.frame))
        capture("compact-02-guide")
        app.buttons["phone.fitness.read-guide"].tap()
        XCTAssertTrue(element("phone.wiki.article.fitness").waitForExistence(timeout: 5))
        capture("compact-03-wiki")
        open("worn-equipment", screen: "phone.equipment.screen")
        XCTAssertTrue(app.buttons["phone.resources.connect"].exists)
        capture("compact-04-equipment")
    }
}
