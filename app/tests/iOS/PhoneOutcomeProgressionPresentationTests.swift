import IronroadCore
import SwiftUI
import XCTest
@testable import Ironroad

@MainActor
final class PhoneOutcomeProgressionPresentationTests: XCTestCase {
    func testNoLevelUpgradeOpensCompleteFactsImmediately() async throws {
        try ReleaseCheck.leavesOut("reads the words of a workout's result")
        let upgraded = try phoneLevelUpFixture()
        let original = try phoneLevelUpFixture(noLevel: true, id: upgraded.id)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [original.id: original])
        await api.setSeenError(.transport)
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: original.id), origin: .response)
        let host = try WorkoutViewHost(ProgressionDetailHost(inbox: inbox))
        defer { host.close() }
        // Let the original no-level view start its 650ms staged reveal.
        // Upgrade before the first beat, without an intervening OCR pass.
        try await Task.sleep(for: .milliseconds(100))
        await api.setUnseen(try phoneOutcomeList([upgraded], unseenCount: 1))
        await inbox.refresh()
        // Capture on the next layout, well before the original three timer
        // beats could finish. A raised-level receipt opens complete, with no
        // dialog page to continue or skip.
        try await Task.sleep(for: .milliseconds(175))
        let text = try host.renderedText(test: self, name: "no-level-upgrade-immediate-facts")
            .replacingOccurrences(of: "w'orkout", with: "workout")
        XCTAssertTrue(text.contains("workout xp by skill"), text)
        XCTAssertTrue(text.contains("chest"), text)
        XCTAssertTrue(text.contains("workout details"), text)
        XCTAssertNotNil(text.range(of: "[vy]iew le[vy]els", options: .regularExpression), text)
        XCTAssertFalse(text.contains("tap here to continue") || text.contains("skip"), text)
        XCTAssertEqual(inbox.presentedDetail, .canonical(upgraded))
    }

    func testConstructedSchemaTwoDetailCannotAcknowledgeReplacementScope() async throws {
        let outcome = try phoneProgressionOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        let old = PhoneWorkoutOutcomeScreen(detail: .canonical(outcome), inbox: inbox,
            performStoredAction: { _ in }, openAdventureLog: {}, revealImmediately: true)
        inbox.configure(clientProvider: { api }, identityProvider: {
            .init(readScope: "different-progression-scope", configurationVersion: 1)
        })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        let host = try WorkoutViewHost(old)
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(350))
        let marked = await api.markedEventIDs()
        XCTAssertTrue(marked.isEmpty)
        XCTAssertEqual(inbox.presentedDetail, .canonical(outcome))
    }

    func testMountedSameIDUpgradeKeepsCompletedRevealAndUpdatesStats() async throws {
        try ReleaseCheck.leavesOut("a rare moment: a result is put right while it is open")
        let upgraded = try phoneProgressionOutcomeFixture()
        let legacy = try phoneOutcomeFixture(id: upgraded.id)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [legacy.id: legacy])
        await api.setSeenError(.transport)
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: legacy.id), origin: .response)
        let host = try WorkoutViewHost(ProgressionDetailHost(inbox: inbox))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(500))
        let before = try host.renderedText(test: self, name: "before-same-id-progression-upgrade")
        XCTAssertNotNil(before.range(of: "[vy]iew le[vy]els", options: .regularExpression), before)
        await api.setUnseen(try phoneOutcomeList([upgraded], unseenCount: 1))
        await inbox.refresh()
        // Shorter than the first 650ms reveal step: an already-completed
        // celebration must not hide the replacement facts behind a new reveal.
        try await Task.sleep(for: .milliseconds(150))
        let after = try host.renderedText(test: self, name: "after-same-id-progression-upgrade")
            .replacingOccurrences(of: "w'orkout", with: "workout")
        XCTAssertTrue(after.contains("workout details"), after)
        XCTAssertNotNil(after.range(of: "[vy]iew le[vy]els", options: .regularExpression), after)
        XCTAssertFalse(after.contains("skip"), after)
        XCTAssertEqual(inbox.canonicalRevision, 2)
        XCTAssertEqual(inbox.presentedDetail, .canonical(upgraded))
    }

    func testRawAwardAndSignedCollateralStatsRenderSeparately() async throws {
        try ReleaseCheck.leavesOut("reads the words of a workout's result")
        let outcome = try phoneProgressionOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        let host = try WorkoutViewHost(PhoneWorkoutOutcomeScreen(detail: .canonical(outcome), inbox: inbox,
            performStoredAction: { _ in }, openAdventureLog: {}, revealImmediately: true, detailsExpandedInitially: true,
            xpBySkillExpandedInitially: true))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(500))
        let text = try host.renderedText(test: self, name: "raw-award-and-current-stats")
            .replacingOccurrences(of: "\\s*→\\s*", with: " → ", options: .regularExpression)
            .replacingOccurrences(of: "w'orkout", with: "workout")
        XCTAssertTrue(text.contains("+25 xp"), text)
        XCTAssertTrue(text.contains("workout details"), text)
        XCTAssertTrue(text.contains("level 3 → 2") && text.contains("level 1 → 3"), text)
        XCTAssertTrue(text.contains("174 → 83") && text.contains("0 → 174"), text)
        XCTAssertNotNil(text.range(of: "[−-]91", options: .regularExpression), text)
        XCTAssertTrue(text.contains("+174"), text)
        XCTAssertTrue(text.contains("chest") && text.contains("triceps"), text)
        // The TOTAL LEVEL tile left the result on 10 Oct 2026.
        XCTAssertFalse(text.contains("total level") || text.contains("17 → 18"), text)
    }

    func testAFadingSkillThatLostUnderOneXPIsNotListed() async throws {
        try ReleaseCheck.leavesOut("reads the words of a workout's result")
        let outcome = try phoneProgressionOutcomeFixture()
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: APIJSONCoding.encode(outcome)) as? [String: Any])
        var progression = try XCTUnwrap(json["progression"] as? [String: Any])
        var rows = try XCTUnwrap(progression["skills"] as? [[String: Any]])
        let prayer = try XCTUnwrap(rows.firstIndex { $0["skill"] as? String == "prayer" })
        rows[prayer]["totalXPBefore"] = 60.4
        rows[prayer]["totalXPAfter"] = 60.2
        progression["skills"] = rows
        json["progression"] = progression
        let fading = try APIJSONCoding.decode(WorkoutOutcomePayload.self, from: JSONSerialization.data(withJSONObject: json))
        let host = try WorkoutViewHost(PhoneWorkoutOutcomeScreen(detail: .canonical(fading), inbox: PhoneOutcomeInbox(),
            performStoredAction: { _ in }, openAdventureLog: {}, revealImmediately: true, detailsExpandedInitially: true))
        defer { host.close() }
        // Triceps' 0 → 174 is the row directly above the one Prayer would have.
        let text = try await host.renderedText(test: self, name: "fading-skill-not-listed") { $0.contains("+174") }
        XCTAssertTrue(text.contains("+174"), text)
        XCTAssertFalse(text.contains("prayer"), text)
    }

    func testAResultIsDatedByItsWorkoutNotByWhenItWasScored() async throws {
        try ReleaseCheck.leavesOut("reads the words of a workout's result")
        // The workout ended on 1 January; its result was only recorded in July.
        let outcome = try phoneOutcomeFixture(finalizedAt: Date(timeIntervalSince1970: 200 * 86_400))
        let host = try WorkoutViewHost(PhoneWorkoutOutcomeScreen(detail: .canonical(outcome), inbox: PhoneOutcomeInbox(),
            performStoredAction: { _ in }, openAdventureLog: {}, revealImmediately: true))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "result-dated-by-its-workout") { $0.contains("1970") }
        XCTAssertTrue(text.contains("jan"), text)
        XCTAssertFalse(text.contains("jul"), text)
    }
}

@MainActor
private struct ProgressionDetailHost: View {
    @ObservedObject var inbox: PhoneOutcomeInbox
    var body: some View {
        if let detail = inbox.presentedDetail {
            PhoneWorkoutOutcomeScreen(detail: detail, inbox: inbox,
                performStoredAction: { _ in }, openAdventureLog: {})
        }
    }
}
