import IronroadCore
import SwiftUI
import UIKit
import XCTest
@testable import Ironroad

@MainActor
final class PhoneLevelUpNotificationPresentationTests: XCTestCase {
    func testCanonicalGainedLevelBannerShowsOnlyFirstSkillFinalLevel() async throws {
        let outcome = try phoneLevelUpFixture(multiple: true)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        let host = try WorkoutViewHost(PhoneOutcomeBanner(content: .canonical(outcome),
            renderIdentity: inbox.presentationIdentity, open: {}, dismiss: {},
            didRenderCanonical: { await inbox.didRenderCanonical($0) })
            .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(IronroadStyle.background))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertGreaterThan(try notificationPaperFraction(in: host.window), 0.035)
        let text = try host.renderedText(test: self, name: "phone-parchment-level-up-banner")
        XCTAssertTrue(text.contains("your chest level is now 4"), text)
        XCTAssertFalse(text.contains("triceps") || text.contains("359") || text.contains("levels gained"), text)
        XCTAssertFalse(text.contains("continue"), "Notification cards contain only their message: \(text)")
        let marked = await api.markedEventIDs()
        XCTAssertEqual(marked, [outcome.id])
    }

    func testCanonicalGainedLevelTrayNamesFinalLevelsWithoutCountingThem() async throws {
        let outcome = try phoneLevelUpFixture(multiple: true)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1))
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.refresh()
        let host = try WorkoutViewHost(PhoneNotificationOverlay(inbox: inbox, showsBell: true, topInset: 0, availableHeight: 700)
            .onAppear { inbox.openInbox() })
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertLessThan(try notificationPaperFraction(in: host.window), 0.015)
        let text = try host.renderedText(test: self, name: "phone-parchment-level-up-inbox")
        XCTAssertFalse(text.contains("levels gained") || text.contains("stored workout result"),
                       "The stored level-count aggregate is not shown in the tray: \(text)")
        XCTAssertTrue(text.contains("congratulations!"), text)
        XCTAssertTrue(text.contains("chest 4") && text.contains("triceps 2") && !text.contains("new levels"), text)
        XCTAssertTrue(text.contains("notifications"), text)
        let marked = await api.markedEventIDs()
        XCTAssertTrue(marked.isEmpty, "A list row must not acknowledge a receipt.")
    }

    func testNoLevelAndCorrectionBannersKeepNeutralSurfaces() async throws {
        let contents: [PhoneOutcomeBannerContent] = [
            .canonical(try phoneLevelUpFixture(noLevel: true)),
            .correction(try phoneCorrectionFixture())
        ]
        for content in contents {
            let host = try WorkoutViewHost(PhoneOutcomeBanner(content: content,
                renderIdentity: .init(readScope: "neutral-notification-style", configurationVersion: 0, generation: 0),
                open: {}, dismiss: {}, didRenderCanonical: { _ in })
                .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(IronroadStyle.background))
            try await Task.sleep(for: .milliseconds(200))
            XCTAssertLessThan(try notificationPaperFraction(in: host.window), 0.015)
            host.close()
        }
    }

    func testNoLevelAndCorrectionInboxRowsKeepNeutralSurfaces() async throws {
        let items: [ProgressionInboxItem] = [
            .outcome(try phoneLevelUpFixture(noLevel: true)), .correction(try phoneCorrectionFixture())
        ]
        for item in items {
            let server = MixedInboxHTTPServer(items: [item])
            let client = server.client()
            let inbox = PhoneOutcomeInbox(clientProvider: { client })
            await inbox.refresh()
            let host = try WorkoutViewHost(PhoneNotificationOverlay(inbox: inbox, showsBell: true, topInset: 0, availableHeight: 700)
            .onAppear { inbox.openInbox() })
            try await Task.sleep(for: .milliseconds(200))
            XCTAssertLessThan(try notificationPaperFraction(in: host.window), 0.015)
            let marked = await server.acknowledgedIDs()
            XCTAssertTrue(marked.isEmpty)
            host.close()
        }
    }

    func testEnvelopeWordsCannotOptIntoCanonicalParchmentOrSeen() async throws {
        let envelope = CachedNotificationEnvelope(eventID: phoneEventID(304),
            title: "4 levels gained!", body: "Chest reached level 4.", receivedAt: Date())
        var acknowledgements = 0
        let host = try WorkoutViewHost(PhoneOutcomeBanner(content: .connectionRequired(eventID: envelope.id, envelope: envelope),
            renderIdentity: .init(readScope: "unconnected", configurationVersion: 0, generation: 0),
            open: {}, dismiss: {}, didRenderCanonical: { _ in acknowledgements += 1 })
            .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(IronroadStyle.background))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertLessThan(try notificationPaperFraction(in: host.window), 0.015)
        XCTAssertEqual(acknowledgements, 0)
    }

    func testConnectionFallbackBannerKeepsTheStrictPreviewSkillIcon() async throws {
        for skill in [Skill.chest, .triceps] {
            let payload = try phoneLevelUpPreviewPayload(skill: skill, finalLevel: skill == .chest ? 30 : 2)
            var invalid = payload
            invalid["icon_token"] = "skill.unknown"
            let generic = try await fallbackPixels(payload: invalid, banner: true,
                name: "phone-fallback-banner-generic-\(skill.rawValue)")
            let valid = try await fallbackPixels(payload: payload, banner: true,
                name: "phone-fallback-banner-\(skill.rawValue)")
            assertOnlyIconChanged(generic, valid, maximumSize: 50)
        }
    }

    func testOfflineAndUnavailableDetailsKeepTheStrictPreviewSkillIcon() async throws {
        for (failure, label) in [(WorkoutOutcomeClientError.transport, "offline"), (.notFound, "unavailable")] {
            for skill in [Skill.chest, .triceps] {
                let payload = try phoneLevelUpPreviewPayload(skill: skill, finalLevel: skill == .chest ? 30 : 2)
                var invalid = payload
                invalid["icon_token"] = "skill.unknown"
                let generic = try await fallbackPixels(payload: invalid, banner: false, failure: failure,
                    name: "phone-fallback-\(label)-generic-\(skill.rawValue)")
                let valid = try await fallbackPixels(payload: payload, banner: false, failure: failure,
                    name: "phone-fallback-\(label)-\(skill.rawValue)")
                assertOnlyIconChanged(generic, valid, maximumSize: 78)
            }
        }
    }

    func testLargeJumpShowsOneChestThirtyMessage() async throws {
        let outcome = try phoneLevelUpFixture(chestLevel: 30)
        let sequence = PhoneLevelUpSequence()
        let host = try WorkoutViewHost(PhoneOutcomeBanner(content: .canonical(outcome),
            renderIdentity: .init(readScope: "large-jump", configurationVersion: 0, generation: 0),
            open: {}, dismiss: {}, didRenderCanonical: { _ in }, levelUps: sequence)
            .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(IronroadStyle.background))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(sequence.currentPage?.count, 2)
        XCTAssertEqual(sequence.currentPage?.gain.after, 30)
        let text = try host.renderedText(test: self, name: "phone-banner-chest-30")
        XCTAssertTrue(text.contains("your chest level is now 30"), text)
        XCTAssertFalse(text.contains("29") || text.contains("xp") || text.contains("triceps"), text)
        XCTAssertNil(text.range(of: "[vy]iew levels", options: .regularExpression), text)
    }

    func testBannerSequenceEndsWithTheFitnessCongratulations() async throws {
        // Chest alone to level 60 lifts weighted Power from 1 to 7.
        let outcome = try phoneLevelUpFixture(chestLevel: 60)
        let sequence = PhoneLevelUpSequence()
        let host = try WorkoutViewHost(PhoneOutcomeBanner(content: .canonical(outcome),
            renderIdentity: .init(readScope: "fitness-sequence", configurationVersion: 0, generation: 0),
            open: {}, dismiss: {}, didRenderCanonical: { _ in }, levelUps: sequence)
            .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(IronroadStyle.background))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(200))
        let chest = try XCTUnwrap(sequence.currentPage)
        XCTAssertEqual(chest.gain.subject, .skill(.chest))
        XCTAssertEqual(chest.count, 2)
        let first = try host.renderedText(test: self, name: "phone-banner-sequence-1-chest-60")
        XCTAssertTrue(first.contains("your chest level is now 60"), first)
        XCTAssertFalse(first.contains("fitness"), first)
        XCTAssertFalse(sequence.dismissNotice(chest), "Dismissing the skill reveals the Fitness notice.")
        try await Task.sleep(for: .milliseconds(200))
        let fitness = try XCTUnwrap(sequence.currentPage)
        XCTAssertEqual(fitness.gain.subject, .fitness)
        XCTAssertEqual(fitness.number, 2)
        let second = try host.renderedText(test: self, name: "phone-banner-sequence-2-fitness-2")
        XCTAssertTrue(second.contains("your power level is now 7"), second)
        XCTAssertFalse(second.contains("chest") || second.contains("xp"), second)
        XCTAssertTrue(sequence.dismissNotice(fitness), "Fitness is the last notice.")
        XCTAssertNil(sequence.currentPage)
    }

    func testTrayRowNamesTheFitnessLevelLast() async throws {
        let outcome = try phoneLevelUpFixture(chestLevel: 60)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1))
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.refresh()
        let host = try WorkoutViewHost(PhoneNotificationOverlay(inbox: inbox, showsBell: true, topInset: 0, availableHeight: 700)
            .onAppear { inbox.openInbox() })
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(250))
        let text = try host.renderedText(test: self, name: "phone-tray-row-fitness")
        XCTAssertTrue(text.contains("congratulations!"), text)
        XCTAssertTrue(text.contains("chest 60") && text.contains("power level 7") && !text.contains("new levels"), text)
        XCTAssertFalse(text.contains("levels gained") || text.contains("level up!"), text)
        let marked = await api.markedEventIDs()
        XCTAssertTrue(marked.isEmpty, "A list row must not acknowledge a receipt.")
    }

    func testSeenSuccessKeepsRemainingSkillAndOnlyOneCanonicalReceipt() async throws {
        let outcome = try phoneLevelUpFixture(multiple: true)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        await api.holdNextSeen()
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        let sequence = PhoneLevelUpSequence()
        let host = try WorkoutViewHost(NotificationBannerHost(inbox: inbox, sequence: sequence))
        defer { host.close() }
        await api.waitForSeenRequest()
        let first = try XCTUnwrap(sequence.currentPage)
        XCTAssertEqual(first.gain.subject, .skill(.chest))
        XCTAssertFalse(sequence.dismissNotice(first))
        await api.releaseSeen()
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(inbox.banner?.id, outcome.id)
        XCTAssertEqual(sequence.currentPage?.gain.subject, .skill(.triceps))
        XCTAssertEqual(sequence.currentPage?.number, 2)
        XCTAssertFalse(sequence.dismissNotice(first))
        XCTAssertEqual(sequence.currentPage?.gain.subject, .skill(.triceps), "A stale dismissal cannot consume a later page.")
        let text = try host.renderedText(test: self, name: "phone-banner-triceps-after-seen")
        XCTAssertTrue(text.contains("your triceps level is now 2"), text)
        XCTAssertFalse(text.contains("chest") || text.contains("xp"), text)
        let marked = await api.markedEventIDs()
        XCTAssertEqual(marked, [outcome.id])
    }

    func testDismissingEachSkillThenRevealsNextWorkoutAndRejectsOldActions() async throws {
        let first = try phoneLevelUpFixture(multiple: true)
        let next = try phoneLevelUpFixture(id: phoneEventID(305), chestLevel: 30)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [first.id: first, next.id: next])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: first.id), origin: .foreground)
        await inbox.handle(userInfo: phonePushPayload(eventID: next.id), origin: .foreground)
        let sequence = PhoneLevelUpSequence()
        let host = try WorkoutViewHost(NotificationBannerHost(inbox: inbox, sequence: sequence))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(200))
        let oldPage = try XCTUnwrap(sequence.currentPage)
        if sequence.dismissNotice(oldPage) { inbox.dismissBanner(eventID: first.id) }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(inbox.banner?.id, first.id)
        XCTAssertEqual(sequence.currentPage?.gain.subject, .skill(.triceps))
        let second = try XCTUnwrap(sequence.currentPage)
        if sequence.dismissNotice(second) { inbox.dismissBanner(eventID: first.id) }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(inbox.banner?.id, next.id)
        XCTAssertEqual(sequence.currentPage?.gain.after, 30)
        XCTAssertFalse(sequence.dismissNotice(oldPage))
        XCTAssertEqual(sequence.currentPage?.gain.after, 30)
        XCTAssertEqual(sequence.currentPage?.number, 1)
        let text = try host.renderedText(test: self, name: "phone-banner-dismiss-all-next-workout")
        XCTAssertTrue(text.contains("your chest level is now 30"), text)
        XCTAssertFalse(text.contains("triceps"), text)
    }

    private func fallbackPixels(
        payload: [AnyHashable: Any], banner: Bool,
        failure: WorkoutOutcomeClientError? = nil, name: String
    ) async throws -> NotificationPixels {
        let id = try XCTUnwrap(payload["event_id"] as? String)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
            outcomeErrors: failure.map { [id: $0] } ?? [:])
        let inbox = PhoneOutcomeInbox(clientProvider: { failure == nil ? nil : api })
        await inbox.handle(userInfo: payload, origin: banner ? .foreground : .response)
        let view: AnyView
        if banner {
            let content = try XCTUnwrap(inbox.banner)
            XCTAssertNil(content.item)
            view = AnyView(PhoneOutcomeBanner(content: content, renderIdentity: inbox.presentationIdentity,
                open: {}, dismiss: {}, didRenderCanonical: { await inbox.didRenderCanonical($0) })
                .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(IronroadStyle.background))
        } else {
            let detail = try XCTUnwrap(inbox.presentedDetail)
            XCTAssertNil(detail.item)
            view = AnyView(PhoneWorkoutOutcomeScreen(detail: detail, inbox: inbox,
                performStoredAction: { _ in }, openAdventureLog: {}))
        }
        let host = try WorkoutViewHost(view.preferredColorScheme(.dark))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(220))
        _ = try host.renderedText(test: self, name: name)
        let pixels = try NotificationPixels(window: host.window)
        let seen = await api.markedEventIDs()
        XCTAssertTrue(seen.isEmpty, "A preview icon must never acknowledge canonical content.")
        XCTAssertTrue(inbox.outcomes.isEmpty)
        XCTAssertEqual(inbox.unseenCount, 0)
        return pixels
    }

    private func assertOnlyIconChanged(
        _ generic: NotificationPixels, _ valid: NotificationPixels, maximumSize: Int,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(generic.width, valid.width, file: file, line: line)
        XCTAssertEqual(generic.values.count, valid.values.count, file: file, line: line)
        var points: [(x: Int, y: Int)] = []
        for offset in stride(from: 0, to: min(generic.values.count, valid.values.count), by: 4) {
            if (0..<3).contains(where: { abs(Int(generic.values[offset + $0]) - Int(valid.values[offset + $0])) > 8 }) {
                let pixel = offset / 4
                points.append((pixel % valid.width, pixel / valid.width))
            }
        }
        XCTAssertGreaterThan(points.count, 100, "Validated skill art must replace the generic book.", file: file, line: line)
        if let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
           let minY = points.map(\.y).min(), let maxY = points.map(\.y).max() {
            XCTAssertLessThanOrEqual(maxX - minX + 1, maximumSize, "Only the icon may change.", file: file, line: line)
            XCTAssertLessThanOrEqual(maxY - minY + 1, maximumSize, "Only the icon may change.", file: file, line: line)
        }
    }
}

private struct NotificationPixels {
    let width: Int
    let values: [UInt8]

    @MainActor
    init(window: UIWindow) throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let cgImage = try XCTUnwrap(image.cgImage)
        let width = cgImage.width
        let height = cgImage.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        self.width = width
        values = pixels
    }
}

func phoneLevelUpPreviewPayload(skill: Skill, eventID: String = phoneEventID(306), finalLevel: Int = 30) throws -> [AnyHashable: Any] {
    let notice = try LevelUpNotificationContent.make(eventID: eventID, skill: skill, finalLevel: finalLevel)
    return ["schema_version": 1, "event_id": eventID, "route": "workout_outcome",
            "level_up_version": 1, "notification_id": notice.notificationID,
            "final_level": finalLevel, "icon_token": "skill." + skill.rawValue,
            "aps": ["category": WorkoutOutcomeCategoryIdentifier.levelUp.rawValue,
                    "alert": ["title": notice.title, "body": notice.body]]]
}

private struct NotificationBannerHost: View {
    @ObservedObject var inbox: PhoneOutcomeInbox
    let sequence: PhoneLevelUpSequence

    var body: some View {
        Group {
            if let banner = inbox.banner {
                PhoneOutcomeBanner(content: banner, renderIdentity: inbox.presentationIdentity,
                    open: { inbox.selectBanner() }, dismiss: { inbox.dismissBanner(eventID: banner.id) },
                    didRenderCanonical: { await inbox.didRenderCanonical($0) }, levelUps: sequence)
                    .padding(16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(IronroadStyle.background)
    }
}

/// Checks actual light paper coverage in a mounted dark phone surface. The old
/// gold text/icons occupy too few pixels to satisfy this visible-style contract.
@MainActor
func notificationPaperFraction(in window: UIWindow) throws -> Double {
    window.layoutIfNeeded()
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
        window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    let cgImage = try XCTUnwrap(image.cgImage)
    let width = cgImage.width, height = cgImage.height
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    try pixels.withUnsafeMutableBytes { bytes in
        let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    var matching = 0
    for offset in stride(from: 0, to: pixels.count, by: 4) {
        if (175...235).contains(Int(pixels[offset])),
           (165...220).contains(Int(pixels[offset + 1])),
           (130...190).contains(Int(pixels[offset + 2])) { matching += 1 }
    }
    return Double(matching) / Double(width * height)
}
