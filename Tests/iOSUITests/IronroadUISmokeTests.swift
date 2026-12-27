import XCTest

@MainActor
final class IronroadUISmokeTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false

        app = XCUIApplication()
        // The smoke mode constructs an empty, isolated connection profile and
        // disables root networking, persistence, HealthKit and Energy outbox
        // work. The demo argument opens Skills in the normal shared shell.
        app.launchArguments = [
            "--ironroad-ui-smoke", "--ironroad-demo-world", "--ironroad-demo-skills"
        ]
        app.launch()
    }

    override func tearDownWithError() throws {
        // `hasSucceeded` is not final until the run stops, after tearDown.
        if (testRun?.totalFailureCount ?? 0) > 0 {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "Failed interaction"; shot.lifetime = .keepAlways; add(shot)
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "Failed interaction hierarchy"; tree.lifetime = .keepAlways; add(tree)
        }
        app.terminate()
        app = nil
    }

    func testPrimaryShellNavigation() {
        assertVisible("phone.skills.screen")

        open(
            navigation: "phone.navigation.home",
            screen: "phone.home.screen"
        )
        open(
            navigation: "phone.navigation.inventory",
            screen: "phone.inventory.screen"
        )
        open(
            navigation: "phone.navigation.worn-equipment",
            screen: "phone.equipment.screen"
        )
        open(
            navigation: "phone.navigation.adventure-log",
            screen: "phone.adventure-log.screen"
        )

        button("phone.navigation.settings").tap()
        assertVisible("phone.settings.screen")
        button("phone.navigation.settings").tap()

        XCTAssertTrue(
            element("phone.shell.overlay").waitForNonExistence(timeout: 5),
            "Settings should dismiss when its selected tab is tapped again"
        )
        XCTAssertFalse(element("phone.settings.screen").isHittable)
        assertVisible("phone.map.screen")
    }

    func testWorldMapStaysAvailableAfterClosingThePanel() {
        assertVisible("phone.skills.screen")
        button("phone.navigation.skills").tap()
        assertVisible("phone.map.screen")
    }

    func testNavigationButtonTogglesBackToTheMap() {
        assertVisible("phone.skills.screen")

        app.buttons["phone.navigation.skills"].tap()
        XCTAssertTrue(
            element("phone.map.screen").waitForExistence(timeout: 5),
            "The map should remain after dismissing the overlay"
        )
        XCTAssertTrue(
            element("phone.shell.overlay").waitForNonExistence(timeout: 5),
            "Tapping the open destination should dismiss its overlay"
        )
    }

    func testMapOpensAChartFromBothAnotherPanelAndTheWorldMap() {
        button("phone.navigation.inventory").tap()
        assertVisible("phone.inventory.screen")
        button("phone.navigation.map").tap()
        assertVisible("phone.route-map.screen")
        XCTAssertTrue(element("phone.shell.overlay").exists)
        button("phone.navigation.map").tap()
        XCTAssertTrue(element("phone.shell.overlay").waitForNonExistence(timeout: 5))
        assertVisible("phone.map.screen")
        button("phone.navigation.map").tap()
        assertVisible("phone.route-map.screen")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Parchment Map"; shot.lifetime = .keepAlways; add(shot)
    }

    func testParchmentZoomLandmarksAndRetainedView() {
        button("phone.navigation.map").tap()
        assertVisible("phone.route-map.screen")
        // Retained trees can still exist in XCUITest's UIKit snapshot. Their
        // controls must not receive touches while the chart is displayed.
        XCTAssertFalse(button("phone.skills.chest").isHittable)
        // `isHittable` is true for the world's own hearth, so tap it: there is
        // only parchment above it, and no walk is asked for.
        let hearth = element("phone.map.node.hearth").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let walk = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "phone.journey.")).firstMatch
        hearth.tap()
        XCTAssertFalse(walk.waitForExistence(timeout: 2))
        button("phone.route-map.node.hearth").tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "2 legs ahead")).firstMatch.exists)
        button("phone.route-map.zoom-in").tap()
        XCTAssertTrue(element("phone.route-map.zoom-150").waitForExistence(timeout: 3))
        button("phone.navigation.skills").tap()
        button("phone.navigation.map").tap()
        XCTAssertTrue(element("phone.route-map.zoom-150").waitForExistence(timeout: 3))
        button("phone.route-map.locate").tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "You are here")).firstMatch.waitForExistence(timeout: 3))
        button("phone.route-map.fit").tap()
        XCTAssertTrue(element("phone.route-map.zoom-100").waitForExistence(timeout: 3))
        // With the chart folded away the same tap reaches the world.
        button("phone.navigation.map").tap()
        XCTAssertTrue(element("phone.shell.overlay").waitForNonExistence(timeout: 5))
        hearth.tap()
        XCTAssertTrue(walk.waitForExistence(timeout: 5))
    }

    func testGridsUseThePanelHeightAndAllSkillsRemainReachable() {
        assertVisible("phone.skills.screen")
        XCTAssertFalse(element("phone.skills.group.primary").exists)
        XCTAssertFalse(element("phone.skills.group.ancillary").exists)
        XCTAssertTrue(button("phone.skills.prayer").isHittable)
        XCTAssertGreaterThan(element("phone.skills.grid").frame.height, element("phone.shell.overlay").frame.height * 0.65)
        let skills = XCTAttachment(screenshot: app.screenshot())
        skills.name = "Full skills"; skills.lifetime = .keepAlways; add(skills)
        button("phone.navigation.inventory").tap()
        assertVisible("phone.inventory.screen")
        let first = element("phone.inventory.slot.0")
        let last = element("phone.inventory.slot.27")
        // The inventory screen's test marker is a clear layer over the whole
        // grid, so XCUITest's hit check lands on it rather than on any slot.
        // Reachable here means drawn whole inside the panel, above the
        // summary line, without scrolling.
        let panel = element("phone.shell.overlay").frame
        let summary = element("phone.inventory.summary").frame
        for slot in 0..<28 {
            let frame = element("phone.inventory.slot.\(slot)").frame
            XCTAssertTrue(panel.contains(frame), "Slot \(slot) at \(frame) leaves the panel \(panel)")
            XCTAssertLessThanOrEqual(frame.maxY, summary.minY, "Slot \(slot) runs under the summary line")
        }
        for tab in ["bag", "pets", "log"] {
            XCTAssertFalse(button("phone.inventory.tab.\(tab)").exists)
        }
        XCTAssertGreaterThan(first.frame.union(last.frame).height,
                             element("phone.shell.overlay").frame.height * 0.65)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Full inventory"; shot.lifetime = .keepAlways; add(shot)
    }

    func testCollectionsAndPetsBelongToLogAndReturnToTheirSection() {
        button("phone.navigation.adventure-log").tap()
        assertVisible("phone.adventure-log.screen")
        button("phone.adventure-log.tab.collections").tap()
        // Both collections are on the tab itself, the items first, with no
        // row to tap through. Smoke mode has no server, and each says so.
        let items = element("phone.item-log.screen"), pets = element("phone.pets.screen")
        XCTAssertTrue(items.waitForExistence(timeout: 5), "The tab must open straight onto the item collection.")
        XCTAssertTrue(pets.waitForExistence(timeout: 5), "Pets belong on the same screen.")
        XCTAssertLessThanOrEqual(items.frame.maxY, pets.frame.minY, "Pets belong below the item collection.")
        XCTAssertTrue(app.staticTexts["Connect to your server to see your item log."].isHittable)
        XCTAssertTrue(app.staticTexts["Connect to your server to see your pets."].isHittable)
        for route in ["items", "pets"] {
            XCTAssertFalse(button("phone.adventure-log.collection.\(route)").exists)
        }
        button("phone.adventure-log.tab.lifts").tap()
        XCTAssertTrue(items.waitForNonExistence(timeout: 5))
        button("phone.adventure-log.tab.workouts").tap()
        XCTAssertFalse(pets.exists)
        button("phone.navigation.inventory").tap()
        assertVisible("phone.inventory.screen")
        XCTAssertFalse(button("phone.inventory.tab.bag").exists)
        XCTAssertFalse(pets.exists)
        button("phone.navigation.adventure-log").tap()
        XCTAssertTrue(button("phone.adventure-log.tab.collections").waitForExistence(timeout: 5))
        button("phone.adventure-log.tab.collections").tap()
        XCTAssertTrue(items.waitForExistence(timeout: 5))
        XCTAssertTrue(pets.exists)
    }

    func testSkillsReturnsToOverviewWhenReopened() {
        button("phone.skills.chest").tap()
        assertVisible("phone.skill.chest.detail")
        button("phone.navigation.map").tap()
        assertVisible("phone.route-map.screen")
        button("phone.navigation.skills").tap()
        XCTAssertTrue(button("phone.skills.chest").isHittable)
        XCTAssertFalse(element("phone.skill.chest.detail").exists)
        button("phone.skills.chest").tap()
        button("phone.navigation.skills").tap()
        XCTAssertTrue(element("phone.shell.overlay").waitForNonExistence(timeout: 5))
        button("phone.navigation.skills").tap()
        XCTAssertTrue(button("phone.skills.chest").waitForExistence(timeout: 5))
        XCTAssertFalse(element("phone.skill.chest.detail").exists)
    }

    func testRapidToggleDoesNotLetAnOldCloseHideTheReopenedPanel() {
        button("phone.navigation.skills").tap(withNumberOfTaps: 2, numberOfTouches: 1)
        assertVisible("phone.shell.overlay")
        XCTAssertTrue(button("phone.skills.chest").isHittable)
        button("phone.navigation.skills").tap()
        XCTAssertTrue(element("phone.shell.overlay").waitForNonExistence(timeout: 5))
    }

    func testSwitchingBetweenOverlaysKeepsOneOpen() {
        app.buttons["phone.navigation.quests"].tap()
        // Without a visitor, Challenges opens achievements directly.
        assertVisible("notice-board.achievements")

        app.buttons["phone.navigation.inventory"].tap()
        assertVisible("phone.inventory.screen")
        XCTAssertTrue(
            element("phone.shell.overlay").exists,
            "Switching destinations should swap the overlay, not close it"
        )
    }

    func testAvatarIsPresentOnTheMap() {
        app.buttons["phone.navigation.skills"].tap()
        for id in ["phone.map.avatar", "phone.map.node.gate", "phone.map.node.banner",
                   "phone.map.node.hearth", "phone.map.node.pedlar"] {
            XCTAssertTrue(element(id).waitForExistence(timeout: 5), "Expected \(id) on the map")
        }
    }

    func testTappingTheDenUnderTheAvatarReachesTheFight() {
        // The avatar is drawn on the node it stands on, and that node is the
        // only one that can be fought. A tap on it must reach the coordinator,
        // not the avatar. In smoke mode there is no server, so the coordinator
        // answers with its failure card; the encounter card would mean a
        // server answered. Either proves the tap arrived.
        app.terminate()
        app = XCUIApplication()
        // A local demo journey stands the avatar on the moor den (leg 8).
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-world", "--ironroad-demo-journey-leg=8"]
        app.launch()

        let den = element("phone.map.node.moor")
        XCTAssertTrue(den.waitForExistence(timeout: 5))
        den.tap()

        let reached = NSPredicate { _, _ in
            self.element("phone.fight.failed").exists || self.element("phone.fight.encounter").exists
        }
        expectation(for: reached, evaluatedWith: nil)
        waitForExpectations(timeout: 10)
    }

    func testSkillTilesDoNotDenominateInTheLevelCap() {
        // Every tile used to read `level / 99`. The cap is the same on all
        // fifteen and says nothing; the panel now reads current over base.
        assertVisible("phone.skills.screen")
        let labels = app.descendants(matching: .any)
            .allElementsBoundByIndex
            .compactMap { $0.label.isEmpty ? nil : $0.label }
        let capped = labels.filter { $0.contains("of 99") }
        XCTAssertTrue(
            capped.isEmpty,
            "no skill surface should read against the level cap; found: \(capped.prefix(3))"
        )
    }

    func testSettingsPicksAServerByNameInsteadOfTyping() {
        // Typing the address by hand is what went wrong before. The picker
        // is the fix, so it has to be present and it has to fill the box.
        button("phone.navigation.settings").tap()
        assertVisible("phone.settings.screen")
        button("phone.settings.connection").tap()
        assertVisible("phone.settings.connection.screen")
        button("phone.settings.developer-disclosure").tap()

        let picker = app.segmentedControls
            .matching(identifier: "phone.settings.world")
            .firstMatch
        XCTAssertTrue(
            picker.waitForExistence(timeout: 5),
            "Settings should offer the server worlds by name"
        )

        let field = app.textFields["phone.settings.server-url"].firstMatch
        reveal("phone.settings.server-url")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        // The smoke profile is unconfigured, so Settings opens on the real
        // world with its address already filled in.
        XCTAssertEqual(
            field.value as? String,
            "https://ironroad.fly.dev",
            "an unconfigured phone should open on the real server's address"
        )

        // Choosing the other world swaps the address for its own. The two
        // must never be the same: a dev write reaching the real ledger
        // cannot be undone.
        picker.buttons["Dev"].tap()
        XCTAssertTrue(
            waitFor(field, toHaveValue: "https://ironroad-dev.fly.dev"),
            "choosing Dev should fill in the dev server's own address"
        )

        // And going back restores the real address without any typing.
        picker.buttons["Prod"].tap()
        XCTAssertTrue(
            waitFor(field, toHaveValue: "https://ironroad.fly.dev"),
            "choosing Prod again should restore its address"
        )
    }

    func testConnectionStartsWithStatusAndFoldedDeveloperSettings() {
        button("phone.navigation.settings").tap()
        assertVisible("phone.settings.screen")
        button("phone.settings.connection").tap()
        assertVisible("phone.settings.connection.screen")

        let status = app.staticTexts["phone.settings.connection.status"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertEqual(status.label, "Not connected yet.")
        XCTAssertTrue(app.textFields["phone.settings.setup-code"].firstMatch.isHittable)
        XCTAssertFalse(app.textFields["phone.settings.server-url"].firstMatch.exists)
        XCTAssertFalse(app.segmentedControls["phone.settings.world"].firstMatch.exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Connection starts with status and setup code"
        shot.lifetime = .keepAlways
        add(shot)

        button("phone.settings.developer-disclosure").tap()
        reveal("phone.settings.server-url")
        XCTAssertTrue(app.textFields["phone.settings.server-url"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.segmentedControls["phone.settings.world"].firstMatch.exists)
    }

    func testConnectionWithTwentyResultsWaitsForThePlayer() {
        app.terminate()
        app.launchArguments += ["--ironroad-demo-bundled-worlds=dev", "--ironroad-demo-connection-backlog"]
        app.launch()
        button("phone.navigation.settings").tap()
        button("phone.settings.connection").tap()
        assertVisible("phone.settings.connection.screen")
        press("phone.settings.bundled-connect")
        reveal("phone.settings.connection.status", up: false)
        let waiting = element("phone.outcome.waiting")
        XCTAssertTrue(waiting.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["20 WORKOUT UPDATES"].firstMatch.exists)
        XCTAssertTrue(element("phone.settings.connection.screen").isHittable,
            "Connecting must leave this read-only connection page visible, without opening history.")
        XCTAssertEqual(app.staticTexts["phone.settings.connection.status"].firstMatch.label,
            "Connected to the test world.")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Twenty results wait after connecting"
        shot.lifetime = .keepAlways
        add(shot)
        // SwiftUI propagates this container identifier to its children.
        app.buttons.matching(identifier: "phone.outcome.waiting")
            .matching(NSPredicate(format: "label == %@", "Notifications")).firstMatch.tap()
        XCTAssertFalse(waiting.exists, "Only the player's explicit action opens the inbox.")
        XCTAssertTrue(app.buttons["phone.notifications.entry.evt_00000000000000000000000000000014"]
            .firstMatch.waitForExistence(timeout: 5))
    }

    func testSetupCodeReplacementCanBeCancelledThenConfirmed() throws {
        func code(writeKey: String) throws -> String {
            let data = try JSONSerialization.data(withJSONObject: [
                "v": 1, "u": "https://ironroad-dev.fly.dev", "r": "fixture-read-key",
                "a": writeKey, "n": "fixture-notification-key"
            ], options: [.sortedKeys])
            return "IRONROAD1." + data.base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }
        button("phone.navigation.settings").tap()
        button("phone.settings.connection").tap()
        let field = app.textFields["phone.settings.setup-code"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        // Stay on Connection after the first read-only code. The separate
        // one-paste test covers the full-code Home transition; native tests
        // also cover downgrading full access to read-only access. By its button:
        // once Return has saved a code and this page stays, XCTest waits a minute
        // at every step for an animation to end, on a page that stands still (iOS 27.2).
        field.typeText(try code(writeKey: ""))
        press("phone.settings.setup-code.apply")
        assertVisible("phone.settings.connection.screen")
        let replacementField = app.textFields["phone.settings.setup-code"].firstMatch
        XCTAssertTrue(replacementField.waitForExistence(timeout: 5))
        replacementField.tap()
        replacementField.typeText(try code(writeKey: "fixture-write-key") + "\n")
        let confirm = button("phone.settings.setup-code.confirm-replacement")
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        reveal("phone.settings.setup-code.cancel-replacement")
        // The capture runbook excludes even fictional setup codes. Scroll the
        // input out of the list, which ends below the page's title, and show
        // both choices before preserving the frame.
        let list = app.collectionViews.firstMatch
        for _ in 0..<3 where replacementField.exists && replacementField.frame.maxY > list.frame.minY {
            scrollSettingsStep(up: true)
        }
        // By its place: `isHittable` can be false for a field in plain view.
        XCTAssertTrue(!replacementField.exists || replacementField.frame.maxY <= list.frame.minY,
                      "The setup code would be in the picture.")
        XCTAssertTrue(confirm.isHittable)
        XCTAssertTrue(button("phone.settings.setup-code.cancel-replacement").isHittable)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Replacement waits for confirmation"
        shot.lifetime = .keepAlways
        add(shot)
        button("phone.settings.setup-code.cancel-replacement").tap()
        XCTAssertFalse(confirm.exists)
        XCTAssertTrue(element("phone.settings.connection.screen").exists)

        press("phone.settings.setup-code.apply")
        press("phone.settings.setup-code.confirm-replacement")
        assertVisible("phone.home.screen")
        XCTAssertFalse(confirm.exists)
    }

    func testBundledWorldConnectsWithoutOpeningDeveloperSettings() {
        app.terminate()
        app.launchArguments.append("--ironroad-demo-bundled-worlds")
        app.launch()
        button("phone.navigation.settings").tap()
        button("phone.settings.connection").tap()
        let picker = app.segmentedControls["phone.settings.bundled-world"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.buttons["Test world"].tap()
        let status = app.staticTexts["phone.settings.connection.status"].firstMatch
        XCTAssertEqual(status.label, "Not connected yet.", "A picker change must not save credentials.")
        XCTAssertFalse(app.textFields["phone.settings.server-url"].firstMatch.exists)
        XCTAssertTrue(button("phone.settings.bundled-connect").waitForExistence(timeout: 5))
        press("phone.settings.bundled-connect")
        reveal("phone.settings.connection.status", up: false)
        XCTAssertEqual(status.label, "Connected to the test world.")
        XCTAssertFalse(app.textFields["phone.settings.server-url"].firstMatch.exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Bundled world connected without Developer settings"
        shot.lifetime = .keepAlways
        add(shot)

        reveal("phone.settings.bundled-world")
        picker.buttons["Ironroad"].tap()
        reveal("phone.settings.connection.status", up: false)
        XCTAssertEqual(status.label, "Connected to the test world.")
        press("phone.settings.bundled-connect")
        press("phone.settings.setup-code.cancel-replacement")
        reveal("phone.settings.connection.status", up: false)
        XCTAssertEqual(status.label, "Connected to the test world.")
        press("phone.settings.bundled-connect")
        press("phone.settings.setup-code.confirm-replacement")
        reveal("phone.settings.connection.status", up: false)
        XCTAssertEqual(status.label, "Connected to Ironroad.")
        XCTAssertFalse(app.textFields["phone.settings.server-url"].firstMatch.exists)
    }

    func testASingleBundledWorldHasAnExplicitConnectRoute() {
        app.terminate()
        app.launchArguments.append("--ironroad-demo-bundled-worlds=dev")
        app.launch()
        button("phone.navigation.settings").tap()
        button("phone.settings.connection").tap()
        XCTAssertFalse(app.segmentedControls["phone.settings.bundled-world"].firstMatch.exists)
        XCTAssertTrue(button("phone.settings.bundled-connect").waitForExistence(timeout: 5))
        press("phone.settings.bundled-connect")
        reveal("phone.settings.connection.status", up: false)
        XCTAssertEqual(app.staticTexts["phone.settings.connection.status"].firstMatch.label,
                       "Connected to the test world.")
        XCTAssertFalse(app.textFields["phone.settings.server-url"].firstMatch.exists)
    }

    func testDeveloperKeyFieldDoesNotOfferAStrongPassword() {
        button("phone.navigation.settings").tap()
        button("phone.settings.connection").tap()
        button("phone.settings.developer-disclosure").tap()
        press("phone.settings.keys-disclosure")
        press("phone.settings.read-key")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Strong Password"))
            .firstMatch.waitForExistence(timeout: 2))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Developer key field without password suggestions"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Nothing here reaches Apple or a server (`PhoneSignInReview.swift`).
    func testSigningInWithAppleWaitsThenPlaysThenSignsOut() {
        func capture(_ name: String) {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        button("phone.navigation.settings").tap()
        button("phone.settings.connection").tap()
        let status = app.staticTexts["phone.settings.connection.status"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertEqual(status.label, "Not connected yet.")
        button("phone.settings.developer-disclosure").tap()
        press("phone.settings.sign-in")
        let words = reveal("phone.settings.sign-in.words")
        XCTAssertTrue(words.waitForExistence(timeout: 5))
        XCTAssertEqual(words.label, "AMBER OTTER")
        capture("Sign in with Apple, waiting to be let in")

        press("phone.settings.sign-in")
        assertVisible("phone.home.screen")
        button("phone.navigation.settings").tap()
        button("phone.settings.connection").tap()
        XCTAssertTrue(app.staticTexts["phone.settings.signed-in"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(status.label, "Connected to Ironroad.")
        capture("Signed in with Apple")
        // Their own keys are nobody's to read or change.
        button("phone.settings.developer-disclosure").tap()
        reveal("phone.settings.save")
        capture("Developer settings, signed in")
        XCTAssertFalse(element("phone.settings.server-url").exists)
        XCTAssertFalse(element("phone.settings.keys-disclosure").exists)

        reveal("phone.settings.sign-out", up: false)
        press("phone.settings.sign-out")
        assertVisible("phone.settings.sign-out.confirm")
        capture("Asked before signing out")
        press("phone.settings.sign-out.confirm")
        XCTAssertTrue(app.staticTexts["phone.settings.signed-in"].firstMatch.waitForNonExistence(timeout: 5))
        reveal("phone.settings.connection.status", up: false)
        XCTAssertEqual(status.label, "Not connected yet.")
        capture("Signed out")
    }

    func testPlayingAsANewPlayerGoesFromTheWelcomeToBeingLetIn() {
        func onScreen(_ step: String) {
            XCTAssertTrue(element("phone.firstRun.\(step)").waitForExistence(timeout: 5), step)
        }
        button("phone.navigation.settings").tap()
        button("phone.settings.connection").tap()
        button("phone.settings.developer-disclosure").tap()
        XCTAssertFalse(element("phone.settings.join-as-new").exists)
        app.buttons["Dev"].firstMatch.tap()
        reveal("phone.settings.join-as-new")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Play as a new player"; shot.lifetime = .keepAlways; add(shot)
        press("phone.settings.join-as-new")

        onScreen("gate")
        app.buttons["phone.firstRun.primary"].tap()
        onScreen("levelUp")
        for _ in 0..<3 { app.buttons["phone.firstRun.lift"].tap() }
        XCTAssertTrue(element("phone.firstRun.levelUp.parchment").waitForExistence(timeout: 5))
        app.buttons["phone.firstRun.primary"].tap()
        onScreen("loot")
        app.buttons["phone.firstRun.primary"].tap()
        onScreen("rest")
        app.buttons["phone.firstRun.sleep"].tap()
        app.buttons["phone.firstRun.primary"].tap()
        onScreen("signIn")
        app.buttons["phone.firstRun.apple"].tap()
        onScreen("waiting")
        XCTAssertTrue(app.staticTexts["OTTER"].exists)
        app.buttons["phone.firstRun.let-in"].tap()
        onScreen("weight")
    }

    func testOneSetupCodeConnectsInOnePaste() {
        // The whole point of the code: paste once and the phone is
        // connected. Four separate pastes and then a Save is what this
        // replaced.
        button("phone.navigation.settings").tap()
        assertVisible("phone.settings.screen")
        button("phone.settings.connection").tap()
        assertVisible("phone.settings.connection.screen")

        // The keys stay folded away; the place to paste is the first thing
        // on the page, not inside the fold.
        XCTAssertFalse(
            app.textFields["phone.settings.read-key"].firstMatch.exists,
            "the three keys should start folded away, not in the owner's face"
        )
        let field = app.textFields["phone.settings.setup-code"].firstMatch
        XCTAssertTrue(
            field.waitForExistence(timeout: 5) && field.isHittable,
            "the setup code field should be at the top of Connection, without opening anything"
        )
        field.tap()
        // Built by tools/connection/setup_code.py; the same vector
        // SetupCodeTests pins.
        field.typeText(
            "IRONROAD1.eyJhIjoiYXBwa2V5MDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMCIsIm4iOiJub3RpZmtleTAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwIiwiciI6InJlYWRrZXkwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAiLCJ1IjoiaHR0cHM6Ly9pcm9ucm9hZC1kZXYuZmx5LmRldiIsInYiOjF9"
            + "\n"
        )

        // No Save step: a full code connects and moves on to Home.
        assertVisible("phone.home.screen")
        XCTAssertFalse(element("phone.settings.connection.screen").exists)

        // Connection now describes what was saved, with the picker on the
        // code's own world rather than contradicting the address.
        button("phone.navigation.settings").tap()
        assertVisible("phone.settings.screen")
        button("phone.settings.connection").tap()
        assertVisible("phone.settings.connection.screen")
        let serverField = app.textFields["phone.settings.server-url"].firstMatch
        button("phone.settings.developer-disclosure").tap()
        reveal("phone.settings.server-url")
        XCTAssertTrue(
            waitFor(serverField, toHaveValue: "https://ironroad-dev.fly.dev"),
            "the code should have saved its own server address"
        )
        let picker = app.segmentedControls
            .matching(identifier: "phone.settings.world")
            .firstMatch
        XCTAssertTrue(picker.buttons["Dev"].isSelected, "the code should select its own world")
    }

    func testABadSetupCodeSaysWhatIsWrong() {
        // A wrong paste is an ordinary thing to do. It must say what to do
        // next, and it must not touch the fields it could not fill.
        button("phone.navigation.settings").tap()
        assertVisible("phone.settings.screen")
        button("phone.settings.connection").tap()
        assertVisible("phone.settings.connection.screen")

        let field = app.textFields["phone.settings.setup-code"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        // Return applies it; the button below can be under the keyboard.
        field.typeText("not a setup code\n")

        // A refused code must leave the sheet open, or the message it wrote
        // could never be read.
        XCTAssertTrue(
            element("phone.settings.connection.screen").exists,
            "a refused code must not close Settings"
        )

        let message = reveal("phone.settings.setup-code.message")
        XCTAssertTrue(message.exists, "a refused code must say so")
        // SwiftUI splits a Label into an icon and its text, so the wording
        // lives on a descendant rather than on the identified container.
        let named = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "IRONROAD1")
        ).firstMatch
        XCTAssertTrue(
            named.waitForExistence(timeout: 5),
            "the refusal should name what a code looks like, not just say invalid"
        )
    }

    func testSettingsNeverPassesItsPlaceholderOffAsAValue() {
        // The server field was seeded with the production address as its
        // placeholder, which iOS drew in link blue, so an empty field looked
        // filled and Done refused a form that appeared complete. The smoke
        // profile has no keys; the world picker now supplies an actual URL.
        button("phone.navigation.settings").tap()
        assertVisible("phone.settings.screen")
        button("phone.settings.connection").tap()
        assertVisible("phone.settings.connection.screen")
        button("phone.settings.developer-disclosure").tap()

        let field = app.textFields["phone.settings.server-url"].firstMatch
        reveal("phone.settings.server-url")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        // placeholderValue, not value: an empty field's `value` is empty, so
        // asserting on it passes whatever the placeholder says. Proved by
        // restoring the old placeholder and watching this fail.
        let placeholder = field.placeholderValue ?? ""
        XCTAssertFalse(placeholder.isEmpty, "the server field should carry a format hint")
        XCTAssertFalse(
            placeholder.contains("ironroad.fly.dev"),
            "an empty server field must not display the real address as its placeholder: it reads as filled in"
        )

        // And the refusal must be a row of its own, not buried in the
        // footer's small print.
        reveal("phone.settings.save")
        press("phone.settings.save")
        reveal("phone.settings.error")
        assertVisible("phone.settings.error")
        XCTAssertTrue(
            element("phone.settings.connection.screen").exists,
            "a refused save keeps Settings open, so the message can be read"
        )
    }

    func testARefusedSaveSaysWhyBesideTheButton() {
        // With a key being typed, the address and the row beneath it are out
        // of sight. The reason once went in there, so a refused press only
        // made the page jump.
        button("phone.navigation.settings").tap()
        assertVisible("phone.settings.screen")
        button("phone.settings.connection").tap()
        assertVisible("phone.settings.connection.screen")
        button("phone.settings.developer-disclosure").tap()
        press("phone.settings.server-url")
        press("phone.settings.keys-disclosure")
        press("phone.settings.read-key")
        let lastKey = reveal("phone.settings.app-write-key")
        lastKey.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "Without a keyboard the whole page is in sight, and this proves nothing.")
        lastKey.typeText("a")

        // By their frames: `isHittable` can be false for a row in plain view here.
        func assertInSight(_ row: XCUIElement, _ message: String, line: UInt = #line) {
            let page = element("phone.settings.connection.screen").frame
            XCTAssertTrue(row.waitForExistence(timeout: 5) && row.frame.height > 0
                            && row.frame.minY >= page.minY && row.frame.maxY <= keyboard.frame.minY,
                          "\(message) \(row.exists ? "\(row.frame)" : "Not on the page.")", line: line)
        }
        let save = button("phone.settings.save")
        assertInSight(save, "Save shows above the keyboard.")
        save.tap()
        // The access key is still empty, so the press is refused.
        assertInSight(element("phone.settings.error"), "The reason shows without scrolling.")
        assertInSight(save, "Save stays in reach for the next try.")
    }

    func testDemoFightShowsTheHandAndSwapsMapForBag() {
        // The fight demo is its own launch: a local fight against the bandit
        // that records nothing, in place of the skills overlay setUp opens.
        app.terminate()
        app = XCUIApplication()
        app.launchArguments = [
            "--ironroad-ui-smoke", "--ironroad-demo-fight"
        ]
        app.launch()

        assertVisible("phone.fight.screen")
        XCTAssertTrue(element("phone.fight.card.attack-0").exists)
        XCTAssertTrue(element("phone.fight.card.block").exists)
        XCTAssertTrue(element("phone.fight.card.catch-breath").exists)
        XCTAssertTrue(button("phone.navigation.bag").exists)
        XCTAssertFalse(button("phone.navigation.map").exists)
        XCTAssertFalse(
            button("phone.navigation.skills").exists,
            "the top row folds away in a fight"
        )

        assertLabel("phone.fight.turn", is: "TURN 1")
        assertIntentIsKindWithoutNumbers()
        element("phone.fight.end-turn").tap()
        let secondTurn = element("phone.fight.turn")
        let advanced = NSPredicate(format: "label == %@", "TURN 2")
        expectation(for: advanced, evaluatedWith: secondTurn)
        waitForExpectations(timeout: 5)
        assertIntentIsKindWithoutNumbers()

        button("phone.navigation.bag").tap()
        assertVisible("phone.fight.bag")
        XCTAssertTrue(element("phone.fight.card.eat-stew").exists)
    }

    /// Intent only (docs/product/2026-09-08-intent-only-combat.md): the demo
    /// bandit is only encountered, so the panel shows the attack kind and a
    /// "?" for the move's name, never a number. The panel's identifier sits
    /// on an empty marker behind it (`containerIdentifier`), so its texts are
    /// the ones drawn inside the marker's frame.
    private func assertIntentIsKindWithoutNumbers(file: StaticString = #filePath, line: UInt = #line) {
        let intent = element("phone.fight.intent")
        XCTAssertTrue(intent.waitForExistence(timeout: 5), "Missing the intent panel", file: file, line: line)
        let panel = intent.frame
        let labels = app.staticTexts.allElementsBoundByIndex
            .filter { panel.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
            .map(\.label)
        XCTAssertTrue(labels.contains { ["HEAVY ATTACK", "STRIKE"].contains($0) },
                      "the intent names its kind: \(labels)", file: file, line: line)
        XCTAssertTrue(labels.contains("?"), "an encountered move stays unnamed: \(labels)", file: file, line: line)
        for label in labels {
            XCTAssertNil(label.rangeOfCharacter(from: .decimalDigits),
                         "the intent states a number: \(label)", file: file, line: line)
        }
    }

    private func open(navigation: String, screen: String) {
        let navigationButton = button(navigation)
        XCTAssertTrue(
            navigationButton.waitForExistence(timeout: 5),
            "Missing shell navigation control \(navigation)"
        )
        navigationButton.tap()
        assertVisible(screen)
    }

    private func assertVisible(
        _ identifier: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(
            element(identifier).waitForExistence(timeout: 5),
            "Expected visible surface \(identifier)",
            file: file,
            line: line
        )
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(identifier: identifier)
            .firstMatch
    }

    private func assertLabel(
        _ identifier: String,
        is expectedLabel: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let labelledElement = element(identifier)
        XCTAssertTrue(
            labelledElement.waitForExistence(timeout: 5),
            "Expected labelled element \(identifier)",
            file: file,
            line: line
        )
        XCTAssertEqual(
            labelledElement.label,
            expectedLabel,
            file: file,
            line: line
        )
    }

    /// Scrolls until the named element is on screen, or gives up. A Form
    /// renders only visible rows, so an assertion about one below the fold
    /// or behind the keyboard fails for a reason that has nothing to do with
    /// what is being tested.
    @discardableResult
    private func reveal(_ identifier: String, attempts: Int = 6, up: Bool = true) -> XCUIElement {
        let target = element(identifier)
        for _ in 0..<attempts where !target.exists {
            scrollSettingsStep(up: up)
        }
        return target
    }

    /// Touches a row of the connection page once it is clear of the pill and of
    /// a keyboard: they lie over the foot of the page and take a touch meant for
    /// a row there. The drag keeps to the upper half, above a keyboard.
    private func press(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        let row = element(identifier), form = element("phone.settings.connection.screen")
        let covers = [element("phone.resources.island"), app.keyboards.firstMatch]
        func isClear() -> Bool {
            let foot = covers.filter(\.exists).map(\.frame.minY).min() ?? form.frame.maxY
            return row.exists && !row.frame.isEmpty && row.frame.maxY <= foot
        }
        for _ in 0..<8 {
            if isClear() { return row.tap() }
            form.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo: form.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.2)))
        }
        XCTFail("\(identifier) does not come clear of the pill or the keyboard.", file: file, line: line)
    }

    private func scrollSettingsStep(up: Bool) {
        let form = element("phone.settings.connection.screen")
        let start = form.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: up ? 0.80 : 0.45))
        let end = form.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: up ? 0.45 : 0.80))
        // A full-speed swipe skips past the short Server section in the
        // retained panel. A bounded drag preserves reachable rows.
        start.press(forDuration: 0.1, thenDragTo: end)
    }

    /// A text field's value settles a beat after the picker changes, so this
    /// polls rather than reading once.
    private func waitFor(
        _ field: XCUIElement,
        toHaveValue expected: String,
        timeout: TimeInterval = 5
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            // An empty iOS text field reports its placeholder as its value,
            // so a blank box reads as the placeholder, never as "".
            let value = field.value as? String ?? ""
            if value == expected { return true }
            if expected.isEmpty, value == field.placeholderValue { return true }
            usleep(100_000)
        }
        return false
    }

    private func button(_ identifier: String) -> XCUIElement {
        app.buttons.matching(identifier: identifier).firstMatch
    }
}

/// A casket from the bag and an item from the collection open inside the
/// panel they were tapped in, and the panel's own Back returns to it.
@MainActor
final class IronroadDetailScreenTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws { continueAfterFailure = false }

    override func tearDownWithError() throws {
        if (testRun?.totalFailureCount ?? 0) > 0, let app {
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "Failed interaction hierarchy"; tree.lifetime = .keepAlways; add(tree)
        }
        app?.terminate()
        app = nil
    }

    func testABagCasketOpensSealedInsideTheInventoryAndAsksOnlyWhenTapped() throws {
        launch("--ironroad-inventory-review", "--ironroad-review-art-slots", "--ironroad-demo-inventory")
        app.putThePillAtItsUsualPlace()
        let slot = casketInTheBag
        XCTAssertTrue(slot.waitForExistence(timeout: 10), "The review bag holds a finished scroll's casket.")
        // `isHittable` is false for everything in the bag, so touch the screen where its items are.
        let items = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH 'phone.inventory.slot.' AND identifier CONTAINS '.content.bag:'"))
            .allElementsBoundByIndex.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) }
        slot.tap()

        let page = element("phone.inventory.casket")
        let open = app.buttons["phone.outcome.sealed-reward.open"]
        let error = element("phone.outcome.sealed-reward.error")
        XCTAssertTrue(page.waitForExistence(timeout: 5), "The chest opens inside the inventory panel.")
        XCTAssertTrue(open.waitForExistence(timeout: 5), "It arrives sealed.")
        XCTAssertTrue(element("phone.shell.overlay").frame.insetBy(dx: -1, dy: -1).contains(page.frame),
                      "It must not leave the panel.")
        let controls = [open, app.buttons["phone.outcome.sealed-reward"], app.buttons["phone.panel.back"],
                        element("phone.resources.island")].map { $0.frame.insetBy(dx: -22, dy: -22) }
        let place = try XCTUnwrap(items.first { item in !controls.contains { $0.contains(item) } },
                                  "No item lies clear of the chest's own controls: \(items), \(controls)")
        let item = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: place.x, dy: place.y))
        let menu = app.buttons["phone.inventory.menu.cancel"]
        item.tap()
        XCTAssertFalse(menu.waitForExistence(timeout: 1), "The bag under it takes no touches.")
        XCTAssertFalse(error.exists, "Nothing is asked for until the chest is tapped.")
        capture("bag-casket-sealed")
        assertClearOfThePill(open)

        // The review bag has no server, so a tap can only say what is missing.
        open.tap()
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertTrue(open.exists, "A chest that failed to open can be tapped again.")

        app.buttons["phone.panel.back"].tap()
        XCTAssertTrue(page.waitForNonExistence(timeout: 5))
        XCTAssertTrue(slot.waitForExistence(timeout: 5), "It was not opened, so the casket stays in the bag.")
        item.tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "With the chest gone the same touch reaches the item.")
    }

    func testAnOpenedBagCasketShowsItsItemAndTheWayOutAboveThePill() {
        launch("--ironroad-inventory-review", "--ironroad-review-art-slots", "--ironroad-review-casket-opens",
               "--ironroad-demo-inventory")
        app.putThePillAtItsUsualPlace()
        let slot = casketInTheBag
        XCTAssertTrue(slot.waitForExistence(timeout: 10))
        slot.tap()
        let chest = app.buttons["phone.outcome.sealed-reward"]
        XCTAssertTrue(chest.waitForExistence(timeout: 5))
        chest.tap()
        let takeAll = app.buttons["phone.outcome.reward-done"]
        XCTAssertTrue(takeAll.waitForExistence(timeout: 10), "The answer shows what was inside.")
        XCTAssertTrue(app.staticTexts["STANDARD LAMP"].exists)
        capture("bag-casket-opened")
        assertClearOfThePill(element("phone.outcome.sealed-reward.result"))
        assertClearOfThePill(takeAll)
        takeAll.tap()
        XCTAssertTrue(element("phone.inventory.casket").waitForNonExistence(timeout: 5))
        XCTAssertFalse(slot.exists, "The bag lets go of a casket it has opened.")
    }

    func testAnItemOpensInsideTheCollectionAndBackReturnsToIt() {
        launch("--ironroad-demo-item-log")
        XCTAssertTrue(app.buttons["phone.item-log.ironbound_barbell"].waitForExistence(timeout: 10))
        capture("collections-items-first")
        // Two found items in one row, so both are on the screen at once however long the collection gets.
        let axe = app.buttons["phone.item-log.wood_axe"], cudgel = app.buttons["phone.item-log.moor_cudgel"]
        let window = app.windows.firstMatch
        // The lower half is clear of what the opened item's page shows.
        let lowerHalf = window.frame.divided(atDistance: window.frame.height / 2, from: .minYEdge).remainder
        let isInView = { (card: XCUIElement) in card.exists && lowerHalf.contains(card.frame) }
        for _ in 0..<12 where !isInView(axe) || !isInView(cudgel) {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).press(
                forDuration: 0.1, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
                withVelocity: .default, thenHoldForDuration: 0.2)
        }
        XCTAssertTrue(isInView(axe) && isInView(cudgel), "A touch beside the screen would prove nothing.")

        // `isHittable` can be false for a card that a tap opens, so touch the screen where each card is.
        let place = { (card: XCUIElement) in
            window.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: card.frame.midX, dy: card.frame.midY))
        }
        let whereTheCudgelIs = place(cudgel)
        place(axe).tap()
        let detail = element("phone.adventure-log.collection.detail")
        XCTAssertTrue(detail.waitForExistence(timeout: 5), "The item opens inside the panel, not in a sheet.")
        XCTAssertTrue(app.staticTexts["Found 1 time"].exists)
        capture("item-detail-in-panel")
        whereTheCudgelIs.tap()
        XCTAssertFalse(app.staticTexts["Found 2 times"].waitForExistence(timeout: 1),
                       "The collection under it takes no touches.")
        app.buttons["phone.panel.back"].tap()
        XCTAssertTrue(detail.waitForNonExistence(timeout: 5))
        whereTheCudgelIs.tap()
        XCTAssertTrue(app.staticTexts["Found 2 times"].waitForExistence(timeout: 5),
                      "Back returns to the collection, where it was left.")
    }

    private func launch(_ arguments: String...) {
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke"] + arguments
        app.launch()
    }

    private var casketInTheBag: XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH 'phone.inventory.slot.' AND identifier ENDSWITH '.content.clue:review-casket'"
        )).firstMatch
    }

    private func assertClearOfThePill(_ control: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let pill = element("phone.resources.island").frame, panel = element("phone.shell.overlay").frame
        XCTAssertFalse(pill.isEmpty || control.frame.isEmpty, file: file, line: line)
        XCTAssertFalse(control.frame.intersects(pill),
                       "\(control.identifier) at \(control.frame) lies under the pill at \(pill)", file: file, line: line)
        XCTAssertTrue(panel.contains(control.frame),
                      "\(control.identifier) at \(control.frame) leaves the panel at \(panel)", file: file, line: line)
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }
}

/// Normal workout-release behavior: no opt-in development world.
@MainActor
final class IronroadClosedGateTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke"]
        app.launch()
    }

    override func tearDownWithError() throws { app.terminate() }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testGateReplacesPlayableWorldAndMapIsLocked() {
        let gate = element("phone.world.closed-gate")
        XCTAssertTrue(gate.waitForExistence(timeout: 10))
        XCTAssertFalse(element("phone.map.screen").exists)
        XCTAssertFalse(element("phone.map.node.moor").exists)
        capture("Closed gate")
        // The shell's own marker lies over the gate, so XCTest would tap a
        // corner instead, on the edge of the Skills tab.
        gate.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertFalse(element("phone.fight.encounter").exists)
        app.buttons["phone.navigation.skills"].tap()
        XCTAssertTrue(element("phone.skills.screen").waitForExistence(timeout: 5))
        capture("Skills over gate")
        XCTAssertFalse(app.buttons["phone.navigation.map"].isEnabled)
        XCTAssertFalse(element("phone.shell.close").exists)
        app.buttons["phone.navigation.skills"].tap()
        XCTAssertTrue(element("phone.shell.overlay").waitForNonExistence(timeout: 5))
        XCTAssertTrue(gate.isHittable)
        XCTAssertFalse(element("phone.route-map.screen").exists)
        XCTAssertTrue(element("phone.resources.island").exists)
    }

    func testAPlayersLaunchOpensHomeWithOneConnectButtonAndTheMapLocked() {
        // A player's launch carries no development arguments; this one
        // forces that path beside the smoke profile, which is unconnected.
        app.terminate()
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-home-first"]
        app.launch()

        XCTAssertTrue(element("phone.home.screen").waitForExistence(timeout: 10),
                      "the app should open on Home, not the bare gate")
        let connect = app.buttons["phone.connect-prompt.action"]
        XCTAssertTrue(connect.waitForExistence(timeout: 10), "an unconnected Home should offer CONNECT")
        capture("Unconnected Home")

        // The road is not open yet: the Map tab is there, and locked.
        let map = app.buttons["phone.navigation.map"]
        XCTAssertTrue(map.exists, "the Map tab stays visible")
        XCTAssertFalse(map.isEnabled, "the Map tab stays locked until the road opens")

        // CONNECT lands on the setup code, at the top of Connection.
        connect.tap()
        XCTAssertTrue(element("phone.settings.connection.screen").waitForExistence(timeout: 5))
        let code = app.textFields["phone.settings.setup-code"].firstMatch
        XCTAssertTrue(code.waitForExistence(timeout: 5) && code.isHittable,
                      "the setup code field should be visible without opening Access details")
        capture("Connection from CONNECT")

        // Settings closed and reopened starts on its overview again.
        app.buttons["phone.navigation.settings"].tap()
        XCTAssertTrue(element("phone.shell.overlay").waitForNonExistence(timeout: 5))
        app.buttons["phone.navigation.settings"].tap()
        XCTAssertTrue(element("phone.settings.connection").waitForExistence(timeout: 5))
        XCTAssertFalse(element("phone.settings.connection.screen").exists)
    }

    func testReleasePanelsRemainReachableAndSkillsResets() {
        app.buttons["phone.navigation.skills"].tap()
        XCTAssertTrue(element("phone.skills.screen").waitForExistence(timeout: 5))
        app.buttons["phone.skills.chest"].tap()
        XCTAssertTrue(element("phone.skill.chest.detail").waitForExistence(timeout: 5))
        capture("Compact skill detail")
        app.buttons["phone.navigation.skills"].tap()
        XCTAssertTrue(element("phone.shell.overlay").waitForNonExistence(timeout: 5))
        app.buttons["phone.navigation.skills"].tap()
        XCTAssertTrue(app.buttons["phone.skills.chest"].waitForExistence(timeout: 5))
        XCTAssertFalse(element("phone.skill.chest.detail").exists)
        for (tab, screen) in [
            ("home", "phone.home.screen"),
            ("inventory", "phone.inventory.screen"),
            ("worn-equipment", "phone.equipment.screen"),
            ("adventure-log", "phone.adventure-log.screen"),
            ("settings", "phone.settings.screen")
        ] {
            app.buttons["phone.navigation.\(tab)"].tap()
            XCTAssertTrue(element(screen).waitForExistence(timeout: 5))
            capture(tab)
        }
        app.buttons["phone.navigation.settings"].tap()
        XCTAssertTrue(element("phone.shell.overlay").waitForNonExistence(timeout: 5))
        XCTAssertTrue(element("phone.world.closed-gate").isHittable)
    }
}
