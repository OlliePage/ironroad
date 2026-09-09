import IronroadCore
import SwiftUI
import XCTest
@testable import Ironroad

@MainActor
final class PhoneOutcomeProgressionPresentationTests: XCTestCase {
    func testConstructedSchemaTwoDetailCannotAcknowledgeReplacementScope() async throws {
        let outcome = try phoneProgressionOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        let old = PhoneWorkoutOutcomeScreen(detail: .canonical(outcome), inbox: inbox,
            performStoredAction: { _ in }, openAdventureLog: {}, reduceMotionOverride: true)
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
        let upgraded = try phoneProgressionOutcomeFixture()
        let legacy = try phoneOutcomeFixture(id: upgraded.id)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [legacy.id: legacy])
        await api.setSeenError(.transport)
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: legacy.id), origin: .response)
        let sequence = PhoneLevelUpSequence()
        let host = try WorkoutViewHost(ProgressionDetailHost(inbox: inbox, sequence: sequence))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(350))
        finishPhoneLevelUpIntro(sequence)
        try await Task.sleep(for: .milliseconds(150))
        let before = try host.renderedText(test: self, name: "before-same-id-progression-upgrade")
        XCTAssertNotNil(before.range(of: "[vy]iew levels", options: .regularExpression), before)
        await api.setUnseen(try phoneOutcomeList([upgraded], unseenCount: 1))
        await inbox.refresh()
        // Shorter than the first 650ms reveal step: an already-completed
        // celebration must not hide the replacement facts behind a new reveal.
        try await Task.sleep(for: .milliseconds(150))
        let after = try host.renderedText(test: self, name: "after-same-id-progression-upgrade")
        XCTAssertTrue(after.contains("stats at this update"), after)
        XCTAssertNotNil(after.range(of: "[vy]iew levels", options: .regularExpression), after)
        XCTAssertFalse(after.contains("skip"), after)
        XCTAssertEqual(inbox.canonicalRevision, 2)
        XCTAssertEqual(inbox.presentedDetail, .canonical(upgraded))
    }

    func testRawAwardAndSignedCollateralStatsRenderSeparately() async throws {
        let outcome = try phoneProgressionOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        let sequence = PhoneLevelUpSequence()
        let host = try WorkoutViewHost(PhoneWorkoutOutcomeScreen(detail: .canonical(outcome), inbox: inbox,
            performStoredAction: { _ in }, openAdventureLog: {}, reduceMotionOverride: true, levelUpSequence: sequence))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(350))
        finishPhoneLevelUpIntro(sequence)
        try await Task.sleep(for: .milliseconds(150))
        let text = try host.renderedText(test: self, name: "raw-award-and-current-stats")
            .replacingOccurrences(of: "\\s*→\\s*", with: " → ", options: .regularExpression)
        XCTAssertTrue(text.contains("+25 xp"), text)
        XCTAssertTrue(text.contains("stats at this update"), text)
        XCTAssertTrue(text.contains("level 3 → 2") && text.contains("level 1 → 3"), text)
        XCTAssertTrue(text.contains("174 → 83") && text.contains("0 → 174"), text)
        XCTAssertNotNil(text.range(of: "[−-]91", options: .regularExpression), text)
        XCTAssertTrue(text.contains("+174"), text)
        XCTAssertTrue(text.contains("chest") && text.contains("triceps"), text)
        XCTAssertTrue(text.contains("17 → 18"), text)
    }
}

@MainActor
private struct ProgressionDetailHost: View {
    @ObservedObject var inbox: PhoneOutcomeInbox
    let sequence: PhoneLevelUpSequence
    var body: some View {
        if let detail = inbox.presentedDetail {
            PhoneWorkoutOutcomeScreen(detail: detail, inbox: inbox,
                performStoredAction: { _ in }, openAdventureLog: {}, reduceMotionOverride: false, levelUpSequence: sequence)
        }
    }
}
