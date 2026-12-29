import IronroadCore
import SwiftUI
import XCTest
@testable import Ironroad

@MainActor
final class PhoneCorrectionPresentationTests: XCTestCase {
    func testDecayDigestDetailNamesForecastWithoutWorkoutReveal() async throws {
        let digest = try phoneDecayDigestFixture()
        let server = MixedInboxHTTPServer(items: [.decayDigest(digest)])
        let client = server.client()
        let inbox = PhoneOutcomeInbox(clientProvider: { client })
        await inbox.handle(userInfo: phonePushPayload(eventID: digest.id), origin: .response)
        XCTAssertEqual(inbox.presentedDetail, .decayDigest(digest))
        let host = try WorkoutViewHost(PhoneWorkoutOutcomeScreen(detail: .decayDigest(digest), inbox: inbox,
            performStoredAction: { _ in }, openAdventureLog: {}))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "decay-digest-detail", until: {
            $0.replacingOccurrences(of: "\\s*→\\s*", with: " → ", options: .regularExpression).contains("now → saturday")
        })
        let normalized = text.replacingOccurrences(of: "\\s*→\\s*", with: " → ", options: .regularExpression)
        // D1/D2 (`nt-decay-warning-ux`): the definite, named copy — "now → saturday" (the
        // fixture's forecastAt, 1970-01-03T00:25Z, is a Saturday in London), the forecast intro
        // "unless you practise, by saturday:" and the named skill's own row, never the old
        // hedged "projected"/"before any new xp" copy decision 23 used.
        XCTAssertTrue(normalized.contains("now → saturday"), normalized)
        XCTAssertTrue(normalized.contains("unless you practise, by saturday:"), normalized)
        XCTAssertTrue(normalized.contains("level 3 → 2"), normalized)
        XCTAssertTrue(normalized.contains("chest"), normalized)
        for absent in ["skip", "workout xp", "reward", "stats at this update", "projected", "before any new xp"] {
            XCTAssertFalse(normalized.contains(absent), normalized)
        }
        let ids = await acknowledgedIDs(on: server, count: 1)
        XCTAssertEqual(ids, [digest.id])
    }

    /// D2 (`nt-decay-warning-ux`) reverses decision 23's "counting rather than
    /// naming" rule this test used to encode, so the banner now names the
    /// skill at risk instead of a bare count.
    func testDecayDigestBannerNamesSkillAndOpensDetail() async throws {
        try ReleaseCheck.leavesOut("reads the words of one notice")
        let digest = try phoneDecayDigestFixture()
        let server = MixedInboxHTTPServer(items: [.decayDigest(digest)])
        let client = server.client()
        let inbox = PhoneOutcomeInbox(clientProvider: { client })
        await inbox.handle(userInfo: phonePushPayload(eventID: digest.id), origin: .foreground)
        let host = try WorkoutViewHost(PhoneOutcomeBanner(content: .decayDigest(digest), renderIdentity: inbox.presentationIdentity,
            open: { inbox.selectBanner() }, dismiss: { inbox.dismissBanner(eventID: digest.id) },
            didRenderCanonical: { await inbox.didRenderCanonical($0) }))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "decay-digest-banner", until: { $0.contains("chest is in atrophy") })
        XCTAssertTrue(text.contains("chest is in atrophy"), text)
        XCTAssertTrue(text.contains("level 3 drops to 2 by saturday"), text)
        inbox.selectBanner()
        XCTAssertEqual(inbox.presentedDetail?.id, digest.id)
        XCTAssertEqual(inbox.presentedDetail?.item?.presentation.category, .decayWarning)
    }

    func testConstructedCorrectionCannotAcknowledgeAReplacementScope() async throws {
        let correction = try phoneCorrectionFixture()
        let server = MixedInboxHTTPServer(items: [.correction(correction)])
        let client = server.client()
        let inbox = PhoneOutcomeInbox(clientProvider: { client })
        await inbox.handle(userInfo: phonePushPayload(eventID: correction.id), origin: .response)
        let old = PhoneWorkoutOutcomeScreen(detail: .correction(correction), inbox: inbox,
            performStoredAction: { _ in }, openAdventureLog: {})
        inbox.configure(clientProvider: { client }, identityProvider: {
            .init(readScope: "replacement-correction-presentation", configurationVersion: 1)
        })
        await inbox.handle(userInfo: phonePushPayload(eventID: correction.id), origin: .response)
        let host = try WorkoutViewHost(old)
        defer { host.close() }
        // Asserting that nothing was acknowledged leaves no condition to wait on,
        // so this one stays a fixed window rather than a poll.
        try await Task.sleep(for: .milliseconds(250))
        let ids = await server.acknowledgedIDs()
        XCTAssertTrue(ids.isEmpty)
        XCTAssertEqual(inbox.presentedDetail, .correction(correction))
    }

    func testCorrectionDetailShowsStoredSignedFactsWithoutReveal() async throws {
        let correction = try phoneCorrectionFixture()
        let server = MixedInboxHTTPServer(items: [.correction(correction)])
        let client = server.client()
        let inbox = PhoneOutcomeInbox(clientProvider: { client })
        await inbox.handle(userInfo: phonePushPayload(eventID: correction.id), origin: .response)
        let host = try WorkoutViewHost(PhoneWorkoutOutcomeScreen(detail: .correction(correction), inbox: inbox,
            performStoredAction: { _ in }, openAdventureLog: {}))
        defer { host.close() }
        let rendered = try await host.renderedText(test: self, name: "neutral-correction-detail", until: showsCorrection)
        let text = rendered.replacingOccurrences(of: "\\s*→\\s*", with: " → ", options: .regularExpression)
        XCTAssertTrue(showsCorrection(text), text)
        XCTAssertTrue(text.contains("level 3 → 2") && text.contains("174 → 83"), text)
        XCTAssertNotNil(text.range(of: "[−-]91", options: .regularExpression), text)
        XCTAssertNotNil(text.range(of: "[vy]iew levels", options: .regularExpression), text)
        for absent in ["skip", "workout xp", "reward", "energy"] { XCTAssertFalse(text.contains(absent), text) }
        let ids = await acknowledgedIDs(on: server, count: 1)
        XCTAssertEqual(ids, [correction.id])
    }

    func testCorrectionBannerRendersAndAcknowledgesStoredCopy() async throws {
        let correction = try phoneCorrectionFixture()
        let server = MixedInboxHTTPServer(items: [.correction(correction)])
        let client = server.client()
        let inbox = PhoneOutcomeInbox(clientProvider: { client })
        await inbox.handle(userInfo: phonePushPayload(eventID: correction.id), origin: .foreground)
        let host = try WorkoutViewHost(PhoneOutcomeBanner(content: .correction(correction), renderIdentity: inbox.presentationIdentity,
            open: { inbox.selectBanner() }, dismiss: { inbox.dismissBanner(eventID: correction.id) },
            didRenderCanonical: { await inbox.didRenderCanonical($0) }))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "neutral-correction-banner", until: showsCorrection)
        XCTAssertTrue(showsCorrection(text), text)
        let ids = await acknowledgedIDs(on: server, count: 1)
        XCTAssertEqual(ids, [correction.id])
    }

    func testCorrectionOnlyInboxRendersItsCanonicalRow() async throws {
        try ReleaseCheck.leavesOut("reads the words and sizes of the list of notices")
        let correction = try phoneCorrectionFixture()
        let server = MixedInboxHTTPServer(items: [.correction(correction)])
        let client = server.client()
        let inbox = PhoneOutcomeInbox(clientProvider: { client })
        await inbox.refresh()
        let host = try WorkoutViewHost(PhoneNotificationOverlay(inbox: inbox, showsBell: true, topInset: 0, availableHeight: 700)
            .onAppear { inbox.openInbox() })
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "correction-only-inbox", until: showsCorrection)
        XCTAssertTrue(showsCorrection(text), text)
        XCTAssertFalse(text.contains("no unseen"), text)
        let ids = await server.acknowledgedIDs()
        XCTAssertTrue(ids.isEmpty)
    }

    /// The server's acknowledgements once at least `count` have landed, or whatever
    /// has landed when `timeout` passes; the caller's assertion reports the shortfall.
    private func acknowledgedIDs(on server: MixedInboxHTTPServer, count: Int,
                                 timeout: Duration = .seconds(5)) async -> [String] {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while true {
            let ids = await server.acknowledgedIDs()
            if ids.count >= count || clock.now >= deadline { return ids }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }
}

/// The stored correction copy every hosted surface must render.
private func showsCorrection(_ text: String) -> Bool {
    text.contains("stats updated") && text.contains("log entry was edited")
}
