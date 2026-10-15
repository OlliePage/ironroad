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
    func testApprovedDecorationKeepsCanonicalSkillCopyAndParchmentAtPeakAndRest() async throws {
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
            let text = try host.renderedText(test: self, name: "phone-banner-02b-\(elapsed < 1 ? "peak" : "rest")")
            XCTAssertTrue(text.contains("congratulations!"), text)
            XCTAssertTrue(text.contains("your chest level is now 4"), text)
            XCTAssertFalse(text.contains("61") || text.contains("triceps") || text.contains("xp"), text)
        }
    }
}
