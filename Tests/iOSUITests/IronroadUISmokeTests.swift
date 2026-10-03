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
        if testRun?.hasSucceeded == false {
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
        XCTAssertFalse(element("phone.map.node.hearth").isHittable)
        button("phone.route-map.node.hearth").tap()
        XCTAssertTrue(element("phone.route-map.location").label.contains("2 legs ahead"))
        button("phone.route-map.zoom-in").tap()
        XCTAssertEqual(element("phone.route-map.chart").value as? String, "150 per cent")
        button("phone.navigation.skills").tap()
        button("phone.navigation.map").tap()
        XCTAssertEqual(element("phone.route-map.chart").value as? String, "150 per cent")
        button("phone.route-map.locate").tap()
        XCTAssertTrue(element("phone.route-map.location").label.contains("You are here"))
        button("phone.route-map.fit").tap()
        XCTAssertEqual(element("phone.route-map.chart").value as? String, "100 per cent")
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
        for slot in 0..<28 {
            XCTAssertTrue(element("phone.inventory.slot.\(slot)").isHittable)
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
        // Collections opens straight onto the item collection, with Pets as
        // a second section: no menu of links (audit 3 Oct 2026, F45).
        assertVisible("phone.item-log.section")
        assertVisible("phone.pets.section")
        XCTAssertFalse(button("phone.adventure-log.collection.items").exists)
        button("phone.adventure-log.tab.lifts").tap()
        XCTAssertFalse(element("phone.item-log.section").exists)
        button("phone.adventure-log.tab.workouts").tap()
        XCTAssertFalse(element("phone.pets.section").exists)
        button("phone.navigation.inventory").tap()
        assertVisible("phone.inventory.screen")
        XCTAssertFalse(button("phone.inventory.tab.bag").exists)
        XCTAssertFalse(element("phone.pets.section").isHittable)
        button("phone.navigation.adventure-log").tap()
        XCTAssertTrue(button("phone.adventure-log.tab.collections").waitForExistence(timeout: 5))
    }

    func testCollectionsAtLargestAccessibilityTextSize() {
        app.terminate()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        button("phone.navigation.adventure-log").tap()
        button("phone.adventure-log.tab.collections").tap()
        assertVisible("phone.item-log.section")
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "Collections — largest accessibility text size"
        capture.lifetime = .keepAlways
        add(capture)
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
        assertLabel("phone.map.avatar", is: "You are here")
        assertLabel("phone.map.node.gate", is: "Waypoint, reached")
        assertLabel("phone.map.node.banner", is: "Waypoint, ahead")
        assertLabel("phone.map.node.hearth", is: "Campfire, ahead")
        assertLabel("phone.map.node.pedlar", is: "Merchant, ahead")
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
        XCTAssertEqual(den.label, "Den, reached")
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
        // The smoke profile carries no keys, so like every TestFlight build
        // it keeps the picker and the address under Developer settings.
        button("phone.navigation.settings").tap()
        assertVisible("phone.settings.screen")
        button("phone.settings.connection").tap()
        assertVisible("phone.settings.connection.screen")
        openDeveloperSettings()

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

    /// The keyboard once squashed the panel to one line, because the shell
    /// was sized from a keyboard-shortened GeometryReader. The shell now
    /// ignores the keyboard: the rails and the panel keep their frames, and
    /// the panel's content makes room so the focused field stays above it.
    func testKeyboardLeavesTheShellInPlaceAndTheFieldVisible() {
        button("phone.navigation.settings").tap()
        assertVisible("phone.settings.screen")
        button("phone.settings.connection").tap()
        assertVisible("phone.settings.connection.screen")
        openDeveloperSettings()
        // The lowest field in the form, so the keyboard would cover it.
        // A plain text field since F11: keys are not passwords.
        let field = app.textFields["phone.settings.notification-write-key"].firstMatch
        reveal("phone.settings.notification-write-key")
        XCTAssertTrue(field.waitForExistence(timeout: 5))

        let panel = element("phone.shell.overlay")
        let topTab = button("phone.navigation.skills")
        let bottomTab = button("phone.navigation.settings")
        let before = (panel: panel.frame, top: topTab.frame, bottom: bottomTab.frame)
        field.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        // Let the keyboard finish arriving before reading frames.
        usleep(800_000)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Settings with the keyboard open"; shot.lifetime = .keepAlways; add(shot)

        XCTAssertEqual(panel.frame, before.panel, "the keyboard resized the panel")
        XCTAssertEqual(topTab.frame, before.top, "the keyboard moved the top rail")
        XCTAssertEqual(bottomTab.frame, before.bottom, "the keyboard moved the bottom rail")
        XCTAssertLessThanOrEqual(field.frame.maxY, keyboard.frame.minY,
                                 "the focused field is hidden behind the keyboard")
    }

    func testOneSetupCodeFillsInEverything() {
        // The whole point of the code: paste once, and the address and the
        // keys are all there. Four separate pastes is what this replaced.
        button("phone.navigation.settings").tap()
        assertVisible("phone.settings.screen")
        button("phone.settings.connection").tap()
        assertVisible("phone.settings.connection.screen")

        // A build without keys asks for one thing, first, unfolded: the
        // setup code. The address and the three keys stay out of a player's
        // way until Developer settings is opened (audit F08, F09).
        let field = app.textFields["phone.settings.setup-code"].firstMatch
        XCTAssertTrue(
            field.waitForExistence(timeout: 5),
            "a build without keys should show the setup code without opening anything"
        )
        XCTAssertFalse(
            app.textFields["phone.settings.server-url"].firstMatch.exists,
            "the raw server address belongs under Developer settings"
        )
        XCTAssertFalse(
            app.segmentedControls["phone.settings.world"].firstMatch.exists,
            "a build without keys offers no Prod/Dev switch to a player"
        )
        for key in ["phone.settings.read-key", "phone.settings.app-write-key",
                    "phone.settings.notification-write-key"] {
            XCTAssertFalse(app.textFields[key].firstMatch.exists, "\(key) should start folded away")
            XCTAssertFalse(app.secureTextFields[key].firstMatch.exists, "\(key) should never be a password field")
        }
        field.tap()
        // Built by tools/connection/setup_code.py; the same vector
        // SetupCodeTests pins.
        field.typeText(
            "IRONROAD1.eyJhIjoiYXBwa2V5MDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMCIsIm4iOiJub3RpZmtleTAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwIiwiciI6InJlYWRrZXkwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAiLCJ1IjoiaHR0cHM6Ly9pcm9ucm9hZC1kZXYuZmx5LmRldiIsInYiOjF9"
            + "\n"
        )

        // The applied code reports itself beside the field.
        XCTAssertTrue(reveal("phone.settings.setup-code.message").waitForExistence(timeout: 5))

        // The address and the picker live under Developer settings.
        openDeveloperSettings()
        scrollSettingsToTop()

        let serverField = app.textFields["phone.settings.server-url"].firstMatch
        reveal("phone.settings.server-url")
        XCTAssertTrue(
            waitFor(serverField, toHaveValue: "https://ironroad-dev.fly.dev"),
            "the code should fill in the server address without any typing"
        )
        // And it should move the picker to match, rather than leaving the
        // control contradicting the fields.
        let picker = app.segmentedControls
            .matching(identifier: "phone.settings.world")
            .firstMatch
        XCTAssertTrue(picker.buttons["Dev"].isSelected, "the code should select its own world")

        // The keys landed too, proved by what they are for rather than by
        // reading a secure field: Done refuses a form with no access key, so
        // a panel that closes is a panel whose keys were filled in.
        reveal("phone.settings.save")
        button("phone.settings.save").tap()
        XCTAssertTrue(
            element("phone.shell.overlay").waitForNonExistence(timeout: 5),
            "one pasted code should be enough to connect"
        )
        XCTAssertFalse(element("phone.settings.screen").isHittable)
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
        openDeveloperSettings()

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

        // And the refusal must be visible beside the fields, not buried in
        // the footer's small print.
        reveal("phone.settings.save")
        button("phone.settings.save").tap()
        reveal("phone.settings.error")
        assertVisible("phone.settings.error")
        XCTAssertTrue(
            element("phone.settings.connection.screen").exists,
            "a refused save keeps Settings open, so the message can be read"
        )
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

        assertLabel("phone.fight.turn", is: "Turn 1")
        assertIntentIsKindWithoutNumbers()
        element("phone.fight.end-turn").tap()
        let secondTurn = element("phone.fight.turn")
        let advanced = NSPredicate(format: "label == %@", "Turn 2")
        expectation(for: advanced, evaluatedWith: secondTurn)
        waitForExpectations(timeout: 5)
        assertIntentIsKindWithoutNumbers()

        button("phone.navigation.bag").tap()
        assertVisible("phone.fight.bag")
        XCTAssertTrue(element("phone.fight.card.eat-stew").exists)
    }

    /// Intent only (docs/product/2026-09-08-intent-only-combat.md): the demo
    /// bandit is only encountered, so VoiceOver hears the attack kind and
    /// never the move's name or any number.
    private func assertIntentIsKindWithoutNumbers(file: StaticString = #filePath, line: UInt = #line) {
        let intent = element("phone.fight.intent")
        XCTAssertTrue(intent.waitForExistence(timeout: 5), "Missing the intent panel", file: file, line: line)
        let label = intent.label
        XCTAssertTrue(
            label.hasPrefix("Intent: heavy attack.") || label.hasPrefix("Intent: strike."),
            "the intent names its kind: \(label)", file: file, line: line
        )
        XCTAssertTrue(label.contains("Move unknown."), "an encountered move stays unnamed: \(label)", file: file, line: line)
        XCTAssertNil(label.rangeOfCharacter(from: .decimalDigits), "the intent states a number: \(label)", file: file, line: line)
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
    private func reveal(_ identifier: String, attempts: Int = 6) -> XCUIElement {
        let target = element(identifier)
        for _ in 0..<attempts where !target.exists {
            scrollSettingsStep(up: true)
        }
        return target
    }

    /// Scrolls the Settings form back to the developer section's first
    /// row, the world picker, which sits under the connected line.
    private func scrollSettingsToTop() {
        for _ in 0..<5 where !app.segmentedControls["phone.settings.world"].firstMatch.exists {
            scrollSettingsStep(up: false)
        }
    }

    private func scrollSettingsStep(up: Bool) {
        let form = element("phone.settings.connection.screen")
        let start = form.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: up ? 0.80 : 0.45))
        let end = form.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: up ? 0.45 : 0.80))
        // A full-speed swipe skips past the short Server section in the
        // retained panel. A bounded drag preserves reachable rows.
        start.press(forDuration: 0.1, thenDragTo: end)
    }

    /// Opens Developer settings, the fold that holds the world picker (on a
    /// build without keys), the server address and the three key fields.
    /// They are behind it because the ordinary way to connect is one paste.
    private func openDeveloperSettings() {
        let disclosure = button("phone.settings.keys-disclosure")
        // Body weight and connection status precede this control. Scroll
        // through the form to materialize its rows below the first viewport.
        for _ in 0..<6 where !disclosure.exists || !disclosure.isHittable {
            scrollSettingsStep(up: true)
        }
        XCTAssertTrue(
            disclosure.waitForExistence(timeout: 5),
            "the manual route should still be reachable, just not first"
        )
        disclosure.tap()

        // A Form renders only the rows on screen, so what the fold reveals
        // does not exist until it is scrolled to. Nothing to do with whether
        // the fold opened.
        let field = app.textFields["phone.settings.server-url"].firstMatch
        for _ in 0..<5 where !field.exists {
            scrollSettingsStep(up: true)
        }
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
        gate.tap()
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
