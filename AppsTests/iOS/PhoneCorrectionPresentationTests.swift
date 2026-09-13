import IronroadCore
import SwiftUI
import XCTest
@testable import Ironroad

@MainActor
final class PhoneCorrectionPresentationTests: XCTestCase {
    func testConstructedCorrectionCannotAcknowledgeAReplacementScope() async throws {
        let correction = try phoneCorrectionFixture()
        let server = MixedInboxHTTPServer(items: [.correction(correction)])
        let client = server.client()
        let inbox = PhoneOutcomeInbox(clientProvider: { client })
        await inbox.handle(userInfo: phonePushPayload(eventID: correction.id), origin: .response)
        let old = PhoneWorkoutOutcomeScreen(detail: .correction(correction), inbox: inbox,
            performStoredAction: { _ in }, openAdventureLog: {}, reduceMotionOverride: false)
        inbox.configure(clientProvider: { client }, identityProvider: {
            .init(readScope: "replacement-correction-presentation", configurationVersion: 1)
        })
        await inbox.handle(userInfo: phonePushPayload(eventID: correction.id), origin: .response)
        let host = try WorkoutViewHost(old)
        defer { host.close() }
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
            performStoredAction: { _ in }, openAdventureLog: {}, reduceMotionOverride: false))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(150))
        let text = try host.renderedText(test: self, name: "neutral-correction-detail")
            .replacingOccurrences(of: "\\s*→\\s*", with: " → ", options: .regularExpression)
        XCTAssertTrue(text.contains("stats updated") && text.contains("log entry was edited"), text)
        XCTAssertTrue(text.contains("level 3 → 2") && text.contains("174 → 83"), text)
        XCTAssertNotNil(text.range(of: "[−-]91", options: .regularExpression), text)
        XCTAssertNotNil(text.range(of: "[vy]iew levels", options: .regularExpression), text)
        for absent in ["skip", "workout xp", "reward", "energy"] { XCTAssertFalse(text.contains(absent), text) }
        let ids = await server.acknowledgedIDs()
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
        try await Task.sleep(for: .milliseconds(250))
        let text = try host.renderedText(test: self, name: "neutral-correction-banner")
        XCTAssertTrue(text.contains("stats updated") && text.contains("log entry was edited"), text)
        let ids = await server.acknowledgedIDs()
        XCTAssertEqual(ids, [correction.id])
    }

    func testCorrectionOnlyInboxRendersItsCanonicalRow() async throws {
        let correction = try phoneCorrectionFixture()
        let server = MixedInboxHTTPServer(items: [.correction(correction)])
        let client = server.client()
        let inbox = PhoneOutcomeInbox(clientProvider: { client })
        await inbox.refresh()
        let host = try WorkoutViewHost(PhoneNotificationOverlay(inbox: inbox, showsBell: true, topInset: 0, availableHeight: 700)
            .onAppear { inbox.openInbox() })
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(200))
        let text = try host.renderedText(test: self, name: "correction-only-inbox")
        XCTAssertTrue(text.contains("stats updated") && text.contains("log entry was edited"), text)
        XCTAssertFalse(text.contains("no unseen"), text)
        let ids = await server.acknowledgedIDs()
        XCTAssertTrue(ids.isEmpty)
    }
}
