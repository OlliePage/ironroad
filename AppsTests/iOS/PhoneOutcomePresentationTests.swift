import IronroadCore
import SwiftUI
import Vision
import XCTest
@testable import Ironroad

@MainActor
final class PhoneOutcomePresentationTests: XCTestCase {
    func testReducedMotionRendersCanonicalFacts() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        let sequence = PhoneLevelUpSequence()
        let host = try PhoneOutcomeTestHost(PhoneTestOutcomeDetail(inbox: inbox, reduceMotion: true, sequence: sequence))
        defer { host.close() }
        try await settle()
        finishPhoneLevelUpIntro(sequence)
        try await settle()
        let text = try host.renderedText(test: self, name: "canonical-reduced-motion")
        XCTAssertTrue(text.contains("4 levels gained!"), text)
        XCTAssertTrue(text.contains("chest 1 → 4") && text.contains("triceps 1 → 2"), text)
        XCTAssertTrue(text.contains("497.56"), text)
        XCTAssertTrue(text.contains("374.11"), text)
        XCTAssertTrue(text.contains("123.46"), text)
        XCTAssertTrue(text.contains("chest") && text.contains("triceps"), text)
        XCTAssertTrue(text.contains("15") && text.contains("19"), text)
        let marked = await api.markedEventIDs()
        XCTAssertEqual(marked, [outcome.id])
    }

    func testCanonicalPresentationVariantsRenderStoredFacts() async throws {
        let fixtures = [
            try phoneSingleSkillRenderFixture(id: 11, beforeXP: 0, awardXP: 10,
                title: "Workout complete!", body: "Chest earned 10 XP."),
            try phoneSingleSkillRenderFixture(id: 12, beforeXP: 0, awardXP: 83,
                title: "Level up!", body: "Chest reached level 2. +83 XP."),
            try phoneSingleSkillRenderFixture(id: 13, beforeXP: 13_034_430, awardXP: 1,
                title: "Chest level 99!", body: "Chest reached level 99. +1 XP."),
            try phoneSingleSkillRenderFixture(id: 14, beforeXP: 13_034_431, awardXP: 10,
                title: "Workout complete!", body: "Chest stays at level 99. +10 XP.")
        ]
        for outcome in fixtures {
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                         outcomes: [outcome.id: outcome])
            let inbox = PhoneOutcomeInbox(clientProvider: { api })
            await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
            let sequence = PhoneLevelUpSequence()
            let host = try PhoneOutcomeTestHost(PhoneTestOutcomeDetail(inbox: inbox, reduceMotion: true, sequence: sequence))
            try await settle()
            finishPhoneLevelUpIntro(sequence)
            try await settle()
            let text = try host.renderedText(test: self, name: "canonical-variant-" + outcome.id)
            XCTAssertTrue(text.contains(outcome.presentation.title.lowercased()), text)
            XCTAssertTrue(text.contains(outcome.presentation.body.lowercased()), text)
            XCTAssertTrue(text.contains("+\(Int(outcome.totalXP))"), text)
            XCTAssertTrue(text.contains("\(outcome.totalLevelAfter)"), text)
            XCTAssertFalse(text.contains("100"), "The level cap must not invent a level 100: \(text)")
            host.close()
        }
    }

    func testConstructedDetailCannotAcknowledgeAnotherScope() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        let oldDetail = PhoneWorkoutOutcomeScreen(detail: .canonical(outcome), inbox: inbox,
            performStoredAction: { _ in }, openAdventureLog: {})
        inbox.configure(clientProvider: { api }, identityProvider: {
            .init(readScope: "replacement", configurationVersion: 1)
        })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        let host = try PhoneOutcomeTestHost(oldDetail)
        defer { host.close() }
        try await settle()
        let marked = await api.markedEventIDs()
        XCTAssertTrue(marked.isEmpty)
    }

    func testMountedFallbackBannerRendersCanonicalUpgrade() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome],
                                     outcomeErrors: [outcome.id: .transport])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        let host = try PhoneOutcomeTestHost(PhoneTestOutcomeBanner(inbox: inbox))
        defer { host.close() }
        try await settle()
        let before = await api.markedEventIDs()
        XCTAssertTrue(before.isEmpty)
        await api.setUnseen(try phoneOutcomeList([outcome], unseenCount: 1))
        await inbox.refresh()
        try await settle()
        let marked = await api.markedEventIDs()
        XCTAssertEqual(marked, [outcome.id])
        let text = try host.renderedText(test: self, name: "banner-upgraded-in-place")
        // Vision can read the pixel font's v as y; canonical copy is also
        // pinned by the strict per-skill content tests.
        XCTAssertNotNil(text.range(of: "your chest le[vy]el is now 4", options: .regularExpression), text)
    }

    func testReceiptFailureRemainsVisibleBesideCanonicalRows() async throws {
        let first = try phoneOutcomeFixture()
        let second = try phoneOutcomeFixture(id: phoneEventID(2))
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([first, second], unseenCount: 2))
        await api.setSeenError(.transport)
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.refresh()
        inbox.open(first)
        await inbox.renderCanonicalForTest(first)
        inbox.presentedDetail = nil
        let host = try PhoneOutcomeTestHost(PhoneOutcomeInboxScreen(inbox: inbox, openAdventureLog: {}))
        defer { host.close() }
        try await settle()
        XCTAssertEqual(inbox.outcomes.map(\.id), [second.id])
        let text = try host.renderedText(test: self, name: "receipt-error-with-canonical-row")
        XCTAssertTrue(text.contains("workout receipts need sync"), text)
        XCTAssertTrue(text.contains("your chest level is now 4"), text)
        XCTAssertTrue(text.contains("your triceps level is now 2"), text)
    }

    func testConstructedBannerCannotAcknowledgeAnotherScope() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        let oldBanner = PhoneOutcomeBanner(content: .canonical(outcome),
            renderIdentity: inbox.presentationIdentity, open: {}, dismiss: {},
            didRenderCanonical: { await inbox.didRenderCanonical($0) })
        inbox.configure(clientProvider: { api }, identityProvider: {
            .init(readScope: "replacement", configurationVersion: 1)
        })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        let host = try PhoneOutcomeTestHost(oldBanner)
        defer { host.close() }
        try await settle()
        let marked = await api.markedEventIDs()
        XCTAssertTrue(marked.isEmpty, "An old constructed banner must retain its original scope.")
    }

    func testReceiptNetworkWaitDoesNotBlockReveal() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        await api.holdNextSeen()
        let sequence = PhoneLevelUpSequence()
        let host = try PhoneOutcomeTestHost(PhoneTestOutcomeDetail(inbox: inbox, sequence: sequence))
        defer { host.close(); Task { await api.releaseSeen() } }
        await api.waitForSeenRequest()
        finishPhoneLevelUpIntro(sequence)
        try await settle()
        let text = try host.renderedText(test: self, name: "reveal-with-held-receipt")
        XCTAssertTrue(text.contains("skill xp"), text)
        XCTAssertTrue(text.contains("bench day"), text)
        await api.releaseSeen()
    }

    func testNextDetailResetsRevealBeforeItsReceiptCompletes() async throws {
        let first = try phoneOutcomeFixture()
        let second = try phoneOutcomeFixture(id: phoneEventID(2))
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [first.id: first, second.id: second])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: first.id), origin: .response)
        let sequence = PhoneLevelUpSequence()
        let host = try PhoneOutcomeTestHost(PhoneTestOutcomeDetail(inbox: inbox, sequence: sequence))
        defer { host.close(); Task { await api.releaseSeen() } }
        try await settle()
        finishPhoneLevelUpIntro(sequence)
        try await settle()
        let firstText = try host.renderedText(test: self, name: "first-detail-complete")
        XCTAssertTrue(firstText.contains("skill xp"), firstText)
        await api.holdNextSeen()
        await inbox.handle(userInfo: phonePushPayload(eventID: second.id), origin: .response)
        await api.waitForSeenRequest()
        try await Task.sleep(for: .milliseconds(100))
        let nextText = try host.renderedText(test: self, name: "next-detail-reveal-reset")
        XCTAssertFalse(nextText.contains("skill xp"), nextText)
        await api.releaseSeen()
    }

    func testMountedFallbackAcknowledgesOnlyAfterCanonicalUpgrade() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome],
                                     outcomeErrors: [outcome.id: .transport])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        let sequence = PhoneLevelUpSequence()
        let host = try PhoneOutcomeTestHost(PhoneTestOutcomeDetail(inbox: inbox, reduceMotion: true, sequence: sequence))
        defer { host.close() }
        try await settle()
        let before = await api.markedEventIDs()
        XCTAssertTrue(before.isEmpty)
        await api.setUnseen(try phoneOutcomeList([outcome], unseenCount: 1))
        await inbox.refresh()
        try await settle()
        finishPhoneLevelUpIntro(sequence)
        try await settle()
        let text = try host.renderedText(test: self, name: "fallback-upgraded-in-place")
        XCTAssertTrue(text.contains("497.56"), text)
        let marked = await api.markedEventIDs()
        XCTAssertEqual(marked, [outcome.id])
    }

    func testReceiptFailureAndRemainingBacklogAreVisibleWithNoRows() async throws {
        let outcomes = try (1...20).map { try phoneOutcomeFixture(id: phoneEventID($0)) }
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList(outcomes, unseenCount: 21))
        await api.setSeenError(.transport)
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.refresh(evaluateLaunchRule: true)
        for outcome in outcomes {
            inbox.open(outcome)
            await inbox.renderCanonicalForTest(outcome)
            inbox.presentedDetail = nil
        }
        let host = try PhoneOutcomeTestHost(PhoneOutcomeInboxScreen(inbox: inbox, openAdventureLog: {}))
        defer { host.close() }
        try await settle()
        XCTAssertTrue(inbox.outcomes.isEmpty)
        let text = try host.renderedText(test: self, name: "receipt-retry-backlog")
        XCTAssertTrue(text.contains("workout receipts need sync"), text)
        XCTAssertTrue(text.contains("more unseen outcomes are waiting on the server"), text)
        XCTAssertFalse(text.contains("no unseen workout outcomes"), text)
    }

    func testCurrentRootRefreshesSkillsForNewCanonicalRevisionsOnly() async throws {
        for runsLiveRefreshes in [true, false] {
            let first = try phoneOutcomeFixture()
            let second = try phoneOutcomeFixture(id: phoneEventID(2))
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                         outcomes: [first.id: first, second.id: second])
            let inbox = PhoneOutcomeInbox(clientProvider: { api })
            let settings = ConnectionSettings.preview()
            let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let notifications = PhoneNotificationCoordinator(
                center: PhoneNotificationCenterFake(state: .denied),
                application: PhoneRemoteApplicationFake(),
                installation: NotificationInstallation(platform: .ios, storage: CoordinatorMemoryInstallationStorage()),
                environmentProvider: { nil }, appVersion: "W2-test", inbox: inbox)
            var refreshCount = 0
            let host = try PhoneOutcomeTestHost(PhoneRootScreen(
                viewModel: .preview(), settings: settings,
                energyStore: RecoveryEnergyStore(settings: settings,
                    persistence: RecoveryEnergyPersistence(rootOverride: directory)),
                notifications: notifications, runsLiveRefreshes: runsLiveRefreshes,
                outcomeSkillsRefresh: { refreshCount += 1 }))
            try await settle()
            await inbox.handle(userInfo: phonePushPayload(eventID: first.id), origin: .foreground)
            try await settle()
            XCTAssertEqual(refreshCount, runsLiveRefreshes ? 1 : 0)
            await inbox.handle(userInfo: phonePushPayload(eventID: first.id), origin: .foreground)
            try await settle()
            XCTAssertEqual(refreshCount, runsLiveRefreshes ? 1 : 0)
            await inbox.handle(userInfo: phonePushPayload(eventID: second.id), origin: .foreground)
            try await settle()
            XCTAssertEqual(refreshCount, runsLiveRefreshes ? 2 : 0)
            host.close()
        }
    }

    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(350))
    }
}

private struct PhoneTestOutcomeDetail: View {
    @ObservedObject var inbox: PhoneOutcomeInbox
    var reduceMotion: Bool?
    var sequence: PhoneLevelUpSequence?

    var body: some View {
        if let detail = inbox.presentedDetail {
            PhoneWorkoutOutcomeScreen(detail: detail, inbox: inbox,
                performStoredAction: { _ in }, openAdventureLog: {}, reduceMotionOverride: reduceMotion,
                levelUpSequence: sequence)
        }
    }
}

private struct PhoneTestOutcomeBanner: View {
    @ObservedObject var inbox: PhoneOutcomeInbox

    var body: some View {
        if let banner = inbox.banner {
            PhoneOutcomeBanner(content: banner, renderIdentity: inbox.presentationIdentity,
                open: { inbox.selectBanner() }, dismiss: { inbox.dismissBanner(eventID: banner.id) },
                didRenderCanonical: { await inbox.didRenderCanonical($0) })
        }
    }
}

@MainActor
private final class PhoneOutcomeTestHost {
    let window: UIWindow
    private let previousKeyWindow: UIWindow?

    init<Content: View>(_ content: Content) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        previousKeyWindow = scene.windows.first(where: \.isKeyWindow)
        window = UIWindow(windowScene: scene)
        window.frame = scene.screen.bounds
        window.rootViewController = UIHostingController(rootView: content)
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
    }

    func close() {
        window.isHidden = true
        window.rootViewController = nil
        previousKeyWindow?.makeKeyAndVisible()
    }

    func renderedText(test: XCTestCase, name: String) throws -> String {
        window.layoutIfNeeded()
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
        let image = renderer.image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        let screenshot = XCTAttachment(image: image)
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        test.add(screenshot)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-GB"]
        try VNImageRequestHandler(cgImage: XCTUnwrap(image.cgImage)).perform([request])
        let text = request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ") ?? ""
        let attachment = XCTAttachment(string: text)
        attachment.name = name + "-recognized-text"
        attachment.lifetime = .keepAlways
        test.add(attachment)
        return text.lowercased()
    }
}

private func phoneSingleSkillRenderFixture(
    id: Int, beforeXP: Int, awardXP: Int, title: String, body: String
) throws -> WorkoutOutcomePayload {
    let before = LevelCurve.level(forXP: beforeXP)
    let after = LevelCurve.level(forXP: beforeXP + awardXP)
    let gainsLevel = after > before
    return try WorkoutOutcomePayload(
        id: phoneEventID(id), source: .hevy, sourceWorkoutID: "render-fixture", workoutID: "render-fixture",
        workoutTitle: "Bench Day", occurredAt: Date(timeIntervalSince1970: 100),
        finalizedAt: Date(timeIntervalSince1970: 109),
        energyXP: .init(status: .neutralUnavailable, tier: nil, multiplierNumerator: 1, multiplierDenominator: 1),
        totalXP: Double(awardXP), totalLevelBefore: 14 + before, totalLevelAfter: 14 + after,
        skillAwards: [.init(skill: .chest, xpAwarded: Double(awardXP), totalXPBefore: Double(beforeXP),
            totalXPAfter: Double(beforeXP + awardXP), levelBefore: before, levelAfter: after)],
        reward: nil,
        presentation: .init(contentVersion: 1, category: gainsLevel ? .levelUp : .workoutSummary,
            categoryIdentifier: gainsLevel ? .levelUp : .workoutSummary, title: title, body: body,
            iconToken: .skill(.chest), actionIdentifier: gainsLevel ? .viewLevels : .viewWorkout,
            actionTitle: gainsLevel ? "View levels" : "View workout", route: .workoutOutcome),
        seenAt: nil
    ).validated()
}
