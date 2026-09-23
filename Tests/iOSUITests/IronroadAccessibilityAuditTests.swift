import XCTest

/// Check (c) of docs/superpowers/specs/2026-09-23-accessibility-design.md:
/// Apple's accessibility audit over the skill grid, the map, Home with the
/// Energy card and the demo fight, reached with the existing DEBUG launch
/// arguments. Every issue is attached to the run; only the excluded types
/// below are allowed through, each for the reason given.
@MainActor
final class IronroadAccessibilityAuditTests: XCTestCase {
    private var app: XCUIApplication!

    /// Audit types this node does not hold the screens to, and why.
    static let excluded: [(type: XCUIAccessibilityAuditType, reason: String)] = [
        (.dynamicType, "The pixel game font is drawn at fixed sizes by the approved visual standard; "
            + "Dynamic Type layouts beyond the existing two-column grid are out of this node's scope."),
        (.textClipped, "Follows from the fixed-size game font above: labels shrink with minimumScaleFactor "
            + "rather than wrap, which the audit reports as clipping."),
        (.contrast, "The muted and subdued text tones are the approved palette (docs/art/visual-standard.md); "
            + "changing them is a visual-standard decision, not this node's.")
    ]

    override func setUpWithError() throws {
        continueAfterFailure = true
        app = XCUIApplication()
    }

    override func tearDownWithError() throws {
        app.terminate()
        app = nil
    }

    func testSkillGridMapAndHomePassTheAudit() throws {
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-world", "--ironroad-demo-skills"]
        app.launch()

        XCTAssertTrue(element("phone.skills.screen").waitForExistence(timeout: 10))
        try audit("skills")

        app.buttons["phone.navigation.skills"].tap()
        let avatar = element("phone.map.avatar")
        XCTAssertTrue(avatar.waitForExistence(timeout: 5))
        XCTAssertEqual(avatar.label, "You are here")
        XCTAssertTrue((avatar.value as? String ?? "").contains("in The Lowlands."),
                      "the avatar says where it stands: \(avatar.value ?? "nil")")
        try audit("map")

        app.buttons["phone.navigation.home"].tap()
        let energy = element("phone.energy.card")
        XCTAssertTrue(energy.waitForExistence(timeout: 5))
        XCTAssertTrue(energy.label.hasPrefix("Energy, "), "the card speaks its balance: \(energy.label)")
        XCTAssertFalse(energy.label.contains("×"), "the XP tier is spoken in words: \(energy.label)")
        try audit("home")
    }

    func testDemoFightPassesTheAudit() throws {
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-fight"]
        app.launch()

        XCTAssertTrue(element("phone.fight.screen").waitForExistence(timeout: 10))
        try audit("fight")
    }

    private func audit(_ screen: String) throws {
        var reported: [String] = []
        try app.performAccessibilityAudit { issue in
            let element = issue.element.map { "\($0.identifier) \"\($0.label)\"" } ?? "no element"
            let excused = Self.excluded.contains { $0.type == issue.auditType }
            reported.append("\(excused ? "excluded" : "FAILED") \(Self.name(issue.auditType)) "
                + "\(element): \(issue.compactDescription)")
            return excused
        }
        let record = XCTAttachment(string: reported.isEmpty ? "No issues." : reported.joined(separator: "\n"))
        record.name = "Accessibility audit: \(screen)"
        record.lifetime = .keepAlways
        add(record)
        print("Accessibility audit \(screen):\n" + reported.joined(separator: "\n"))
    }

    static func name(_ type: XCUIAccessibilityAuditType) -> String {
        let names: [(XCUIAccessibilityAuditType, String)] = [
            (.contrast, "contrast"), (.elementDetection, "element detection"), (.hitRegion, "hit region"),
            (.sufficientElementDescription, "element description"), (.dynamicType, "Dynamic Type"),
            (.textClipped, "clipped text"), (.trait, "trait")
        ]
        return names.first { $0.0 == type }?.1 ?? "audit type \(type.rawValue)"
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }
}
