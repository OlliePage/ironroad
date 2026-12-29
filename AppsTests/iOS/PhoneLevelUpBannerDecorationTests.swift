import IronroadCore
import SwiftUI
import Testing
import XCTest
@testable import Ironroad

@Suite("Finite phone level-up banner decoration")
@MainActor
struct PhoneLevelUpBannerDecorationTests {
    private let identity = PhoneOutcomePresentationIdentity(readScope: "banner-decoration", configurationVersion: 1, generation: 1)

    @Test("Ring fills once; rays and sparks settle within 1.2 seconds")
    func finiteGeometry() {
        let start = PhoneLevelUpBannerFrame(elapsed: 0)
        let peak = PhoneLevelUpBannerFrame(elapsed: 0.4)
        let end = PhoneLevelUpBannerFrame(elapsed: 1.2)
        #expect(start.ringFill == 0 && start.burstOpacity == 0)
        #expect(peak.ringFill > 0 && peak.ringFill < 1 && peak.burstOpacity == 1)
        #expect(end.ringFill == 1 && end.burstOpacity == 0)
        #expect(!peak.rays(width: 360).isEmpty)
        #expect(!peak.sparks(size: CGSize(width: 360, height: 90)).isEmpty)
        #expect(end.rays(width: 360).isEmpty)
        #expect(end.sparks(size: CGSize(width: 360, height: 90)).isEmpty)
    }

    @Test("Advancing the real sequence starts a new effect and ignores the previous finisher")
    func actualPageSequenceAndStaleCompletion() throws {
        let outcome = try phoneLevelUpFixture(multiple: true)
        let sequence = PhoneLevelUpSequence()
        sequence.activate(outcome, identity: identity)
        let chest = try #require(sequence.currentPage)
        var animation = PhoneLevelUpBannerAnimationState()
        let date = Date(timeIntervalSince1970: 100)
        let old = animation.start(page: chest, at: date)
        #expect(animation.isAnimating(page: chest))
        #expect(!sequence.dismissNotice(chest))
        let triceps = try #require(sequence.currentPage)
        #expect(triceps.gain.subject == .skill(.triceps))
        #expect(animation.elapsed(page: triceps, at: date.addingTimeInterval(0.4)) == 0)
        let fresh = animation.start(page: triceps, at: date.addingTimeInterval(0.5))
        animation.finish(token: old)
        animation.cancel(token: old)
        #expect(animation.isAnimating(page: triceps))
        #expect(animation.elapsed(page: triceps, at: date.addingTimeInterval(0.75)) == 0.25)
        animation.finish(token: fresh)
        #expect(!animation.isAnimating(page: triceps))
        #expect(PhoneLevelUpBannerFrame(elapsed: animation.elapsed(page: triceps, at: date)).ringFill == 1)
        #expect(sequence.currentPage == triceps, "Animation cannot consume the actual notice")
    }

    @Test("Same-event upgrades and account/render changes cannot reuse the prior effect")
    func canonicalFactsAndAccountIsolation() throws {
        let outcome = try phoneLevelUpFixture()
        let sequence = PhoneLevelUpSequence()
        let first = try #require(sequence.page(for: outcome, identity: identity))
        let updated = try phoneLevelUpFixture(id: outcome.id, chestLevel: 30)
        let replacements = [
            try #require(sequence.page(for: updated, identity: identity)),
            try #require(sequence.page(for: outcome, identity: .init(readScope: "other-account", configurationVersion: 1, generation: 1))),
            try #require(sequence.page(for: outcome, identity: .init(readScope: identity.readScope, configurationVersion: 2, generation: 2)))
        ]
        for page in replacements {
            var animation = PhoneLevelUpBannerAnimationState()
            let old = animation.start(page: first, at: .distantPast)
            #expect(!animation.isAnimating(page: page))
            #expect(animation.elapsed(page: page, at: .now) == 0)
            let current = animation.start(page: page, at: .now)
            animation.cancel(token: old)
            #expect(animation.isAnimating(page: page))
            animation.cancel(token: current)
            #expect(!animation.isAnimating(page: page))
            #expect(animation.elapsed(page: page, at: .now) == 0)
        }
    }
}

@MainActor
final class PhoneLevelUpBannerDecorationCaptureTests: XCTestCase {
    /// Catches decoration that clips in the actual root overlay, consumes its
    /// receipt when the effect finishes, or obscures a replacement banner.
    /// The API double replaces only the external receipt transport; the inbox,
    /// canonical render acknowledgement, root and banner are production code.
    func testForegroundDecorationSettlesOverTheRealHomeAndKeepsQueuedReceipts() async throws {
        try ReleaseCheck.leavesOut("waits for the sparks round two notices to end")
        let first = try phoneLevelUpFixture(chestLevel: 30)
        let next = try phoneLevelUpFixture(id: phoneEventID(412), chestLevel: 60)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [first.id: first, next.id: next])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        let reads = WorkoutReadFixture()
        defer { reads.removeCache() }
        let settings = reads.settings
        let notifications = PhoneNotificationCoordinator(center: PhoneNotificationCenterFake(state: .denied),
            application: PhoneRemoteApplicationFake(),
            installation: NotificationInstallation(platform: .ios, storage: CoordinatorMemoryInstallationStorage()),
            environmentProvider: { nil }, appVersion: "banner-decoration-test", inbox: inbox)
        let host = try WorkoutViewHost(PhoneRootScreen(viewModel: .preview(), settings: settings,
            energyStore: RecoveryEnergyStore(settings: settings,
                persistence: RecoveryEnergyPersistence(rootOverride: reads.directory.appendingPathComponent("energy")),
                permitsRefresh: { false }),
            notifications: notifications, lampSpends: PhoneLampSpendBook(settings: settings),
            runsLiveRefreshes: false, initialDestination: .home)
            .environment(\.scenePhase, .active)
            .preferredColorScheme(.dark))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(600))
        await inbox.handle(userInfo: phonePushPayload(eventID: first.id), origin: .foreground)
        // Capture the actual running effect, rather than supplying its frame.
        // A busy Mac can take longer than this to show it.
        try await Task.sleep(for: .milliseconds(350))
        let peak = try await host.renderedText(test: self, name: "phone-banner-02b-real-home-running",
            until: { $0.contains("your chest level is now 30") })
        XCTAssertTrue(peak.contains("your chest level is now 30"), peak)
        await inbox.handle(userInfo: phonePushPayload(eventID: next.id), origin: .foreground)
        try await Task.sleep(for: .milliseconds(1200))
        let rest = try await host.renderedText(test: self, name: "phone-banner-02b-real-home-rest",
            until: { $0.contains("your chest level is now 30") })
        XCTAssertTrue(rest.contains("your chest level is now 30"), rest)
        XCTAssertEqual(inbox.banner?.id, first.id, "Finishing the effect cannot consume the notice.")
        let firstMarks = await api.markedEventIDs()
        XCTAssertEqual(firstMarks, [first.id], "Only a mounted canonical receipt is acknowledged.")

        // Use the real callbacks' entry points. Existing banner/sequence tests
        // separately exercise the per-skill dismissal and stale-page boundary.
        inbox.dismissBanner(eventID: first.id)
        let replacement = try await host.renderedText(test: self, name: "phone-banner-02b-real-home-next-workout",
            until: { $0.contains("your chest level is now 60") })
        XCTAssertTrue(replacement.contains("your chest level is now 60"), replacement)
        XCTAssertEqual(inbox.banner?.id, next.id)
        inbox.dismissBanner(eventID: first.id)
        XCTAssertEqual(inbox.banner?.id, next.id, "The prior callback cannot dismiss the queued workout.")
        inbox.selectBanner()
        XCTAssertEqual(inbox.presentedDetail?.id, next.id)
        XCTAssertNil(inbox.banner)
        inbox.presentedDetail = nil
    }

    func testApprovedDecorationKeepsCanonicalSkillCopyAndParchmentAtPeakAndRest() async throws {
        try ReleaseCheck.leavesOut("reads the words of one notice among its sparks")
        let outcome = try phoneLevelUpFixture(multiple: true)
        let sequence = PhoneLevelUpSequence()
        let identity = PhoneOutcomePresentationIdentity(readScope: "banner-capture", configurationVersion: 1, generation: 1)
        sequence.activate(outcome, identity: identity)
        for elapsed in [0.4, 1.2] {
            let page = try XCTUnwrap(sequence.currentPage)
            let notice = try LevelUpNotificationContent.make(eventID: outcome.id,
                subject: page.gain.subject, finalLevel: page.gain.after)
            let host = try WorkoutViewHost(PhoneLevelUpBannerArt(notice: notice,
                frame: PhoneLevelUpBannerFrame(elapsed: elapsed))
                .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(IronroadStyle.background))
            defer { host.close() }
            try await Task.sleep(for: .milliseconds(100))
            let text = try await host.renderedText(test: self, name: "phone-banner-02b-\(elapsed < 1 ? "peak" : "rest")",
                until: { $0.contains("congratulations!") && $0.contains("your chest level is now 4") })
            XCTAssertTrue(text.contains("congratulations!"), text)
            XCTAssertTrue(text.contains("your chest level is now 4"), text)
            XCTAssertFalse(text.contains("61") || text.contains("triceps") || text.contains("xp"), text)
        }
    }
}
