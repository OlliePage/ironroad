import Combine
import CoreText
import IronroadCore
import SwiftUI
import XCTest
@testable import Ironroad

@MainActor
final class PhoneOutcomePresentationTests: XCTestCase {
    /// App audit PC2: the sign is a choice of three, and a negative amount
    /// can never be drawn with a "+" (it once could, through `showsSign`).
    func testXPAmountSignNeverPutsAPlusOnANegative() {
        XCTAssertEqual(XPAmount(value: 16435, sign: .gain, showsUnit: false).text, "+16,435")
        XCTAssertEqual(XPAmount(value: 120, sign: .loss, showsUnit: false).text, "−120")
        XCTAssertEqual(XPAmount(value: 16435, sign: .none, showsUnit: false).text, "16,435")
        XCTAssertEqual(XPAmount(value: 1234.5, sign: .none).text, "1,234 XP")
        XCTAssertEqual(XPAmount(value: -120, sign: .gain, showsUnit: false).text, "−120")
        XCTAssertEqual(XPAmount(value: -120, sign: .none, showsUnit: false).text, "−120")
        XCTAssertEqual(XPAmount(value: 0, sign: .gain, showsUnit: false).text, "+0")
        XCTAssertEqual(XPAmount(value: -0.2, sign: .gain, showsUnit: false).text, "+0")
    }

    func testOriginalPowerSkillsReview() async throws {
        let outcome = try powerRewardReviewFixture()
        let rows = try XCTUnwrap(outcome.progression).skills
        let payload = SkillsPayload(skills: rows.map { row in
            .init(skill: row.skill.rawValue, displayName: row.skill.displayName,
                  level: row.levelAfter, earnedXP: row.totalXPAfter, grantedXP: 0,
                  totalXP: row.totalXPAfter, xpToNextLevel: LevelCurve.xpToNextLevel(fromXP: Int(row.totalXPAfter)), progress: 0)
        }, totalLevel: 280)
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://power-review.invalid"
        settings.readKey = "isolated-review"
        let cacheRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: cacheRoot) }
        let model = SkillGridViewModel(settings: settings, cache: .skills(rootURL: cacheRoot),
            request: { _, _ in payload })
        await model.refresh()
        XCTAssertEqual(model.fitnessLevel, 21)
        XCTAssertEqual(model.totalLevel, 280)
        func scrollView(_ view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView { return scroll }
            return view.subviews.lazy.compactMap { scrollView($0) }.first
        }
        for name in ["regular"] {
            let host = try PhoneOutcomeTestHost(NavigationStack {
                PhoneSkillGridScreen(viewModel: model, settings: settings)
                    .padding(.horizontal, 14).navigationTitle("Skills")
            })
            defer { host.close() }
            try await settle()
            let top = try host.renderedText(test: self, name: "original-skills-\(name)-top")
            XCTAssertTrue(top.contains("power") && top.contains("chest"), top)
            XCTAssertFalse(top.contains("primary") || top.contains("ancillary") || top.contains("70%") || top.contains("30%"), top)
            let scroll = try XCTUnwrap(scrollView(host.window))
            scroll.setContentOffset(CGPoint(x: 0, y: max(0, scroll.contentSize.height - scroll.bounds.height)), animated: false)
            try await settle()
            let bottom = try host.renderedText(test: self, name: "original-skills-\(name)-bottom")
            XCTAssertTrue(bottom.contains("prayer") && bottom.contains("280"), bottom)
        }
    }

    func testPowerRewardReview() async throws {
        let outcome = try powerRewardReviewFixture()
        let inbox = PhoneOutcomeInbox(clientProvider: { nil })
        let host = try PhoneOutcomeTestHost(PhoneWorkoutOutcomeScreen(detail: .canonical(outcome), inbox: inbox,
            performStoredAction: { _ in }, openAdventureLog: {}, revealImmediately: true))
        defer { host.close() }
        try await settle()
        let text = try host.renderedText(test: self, name: "power-rewards-top")
        XCTAssertFalse(text.contains("power level"), text)
        XCTAssertTrue(text.contains("skills grown") && text.contains("chest") && text.contains("back"), text)
        XCTAssertFalse(text.contains("stats at this update") || text.contains(".02"), text)
        func scrollView(_ view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView, scroll.contentSize.height > scroll.bounds.height { return scroll }
            return view.subviews.lazy.compactMap { scrollView($0) }.first
        }
        let scroll = try XCTUnwrap(scrollView(host.window))
        scroll.setContentOffset(CGPoint(x: 0, y: max(0, scroll.contentSize.height - scroll.bounds.height)), animated: false)
        try await settle()
        let bottom = try host.renderedText(test: self, name: "power-rewards-xp")
        XCTAssertTrue(bottom.contains("workout details"), bottom)
        XCTAssertFalse(bottom.contains(".11") || bottom.contains(".24") || bottom.contains(".53"), bottom)
    }

    /// Ollie, 10 Oct 2026: a raised-level result opens on its level-up cards
    /// with nothing above them (no Kinetics line, no WORKOUT XP / TOTAL LEVEL
    /// / POWER LEVEL tiles, no lift counts), and the per-skill XP list sits in
    /// a fold that starts closed.
    func testLevelUpResultOpensOnTheCardsWithTheXPListFolded() async throws {
        let outcome = try powerRewardReviewFixture()
        let host = try PhoneOutcomeTestHost(PhoneWorkoutOutcomeScreen(detail: .canonical(outcome),
            inbox: PhoneOutcomeInbox(clientProvider: { nil }),
            performStoredAction: { _ in }, openAdventureLog: {}, revealImmediately: true))
        defer { host.close() }
        try await settle()
        let top = try host.renderedText(test: self, name: "folded-result-top")
        XCTAssertTrue(top.contains("skills grown") && top.contains("chest"), top)
        for removed in ["power level", "total level", "kinetics forged", "in your pouch", "counts"] {
            XCTAssertFalse(top.contains(removed), "\(removed) is no longer on the result: \(top)")
        }
        let bottom = try scrolledToBottom(host, name: "folded-result-bottom")
        XCTAssertTrue(bottom.contains("workout xp by skill") && bottom.contains("workout details"), bottom)
        // Back's +22,856 XP and Glutes' +7,236 XP rows stay folded away.
        XCTAssertFalse(bottom.contains("856") || bottom.contains("236"), bottom)
    }

    /// A run, ride or row inside a Hevy workout is paid under an id of its own, so a workout
    /// of nothing else has no skills to list. Its sentence says what was earned.
    func testAWorkoutOfOneRowIsNotSaidToHaveEarnedNothing() async throws {
        let host = try WorkoutViewHost(PhoneWorkoutOutcomeScreen(detail: .canonical(try phoneRowOnlyOutcomeFixture()),
            inbox: PhoneOutcomeInbox(clientProvider: { nil }),
            performStoredAction: { _ in }, openAdventureLog: {}, revealImmediately: true, detailsExpandedInitially: true))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "row-only-result") {
            $0.contains("743 xp earned") && $0.contains("workout details")
        }
        XCTAssertTrue(text.contains("743 xp earned") && text.contains("workout details"), text)
        XCTAssertFalse(text.contains("no skill xp") || text.contains("xp by skill"), text)
    }

    func testOpeningTheFoldShowsEverySkillsXP() async throws {
        let outcome = try powerRewardReviewFixture()
        let host = try PhoneOutcomeTestHost(PhoneWorkoutOutcomeScreen(detail: .canonical(outcome),
            inbox: PhoneOutcomeInbox(clientProvider: { nil }),
            performStoredAction: { _ in }, openAdventureLog: {}, revealImmediately: true,
            xpBySkillExpandedInitially: true))
        defer { host.close() }
        try await settle()
        func scrollView(_ view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView, scroll.contentSize.height > scroll.bounds.height { return scroll }
            return view.subviews.lazy.compactMap { scrollView($0) }.first
        }
        let scroll = try XCTUnwrap(scrollView(host.window))
        var seen = ""
        for offset in stride(from: CGFloat(0), through: scroll.contentSize.height, by: scroll.bounds.height / 2) {
            scroll.setContentOffset(CGPoint(x: 0, y: min(offset, scroll.contentSize.height - scroll.bounds.height)), animated: false)
            try await settle()
            seen += " " + (try host.renderedText(test: self, name: "opened-fold-\(Int(offset))"))
        }
        // Chest +3,965, Back +22,856 and Glutes +7,236 XP rows.
        XCTAssertTrue(seen.contains("965") && seen.contains("856") && seen.contains("236"), seen)
    }

    /// Ollie, 10 Oct 2026: with no level-ups the XP list is the result, so
    /// its fold starts open.
    func testNoLevelResultKeepsItsHeadlineAndOpensTheXP() async throws {
        let outcome = try phoneSingleSkillRenderFixture(id: 905, beforeXP: 2_000, awardXP: 10,
            title: "Workout complete!", body: "Chest earned XP.")
        XCTAssertEqual(outcome.presentation.category, .workoutSummary)
        let host = try PhoneOutcomeTestHost(PhoneWorkoutOutcomeScreen(detail: .canonical(outcome),
            inbox: PhoneOutcomeInbox(clientProvider: { nil }),
            performStoredAction: { _ in }, openAdventureLog: {}, revealImmediately: true))
        defer { host.close() }
        try await settle()
        let text = try host.renderedText(test: self, name: "no-level-open")
        XCTAssertTrue(text.contains("workout complete") && text.contains("skill xp"), text)
        XCTAssertTrue(text.contains("+10 xp"), "The no-level XP list starts open: \(text)")
        XCTAssertFalse(text.contains("total level"), text)
    }

    /// Ollie, 10 Oct 2026: muscle memory is marked by a green edge on the
    /// boosted skill's level-up card, never by a text tag. Chest (left card)
    /// carries a bonus in this fixture and Triceps (right card) does not, so
    /// the edge's green may only appear on the left; an outcome with no bonus
    /// draws none at all.
    func testMuscleMemoryEdgeMarksOnlyTheBoostedSkillsCard() async throws {
        let outcome = try phoneMuscleMemoryOutcomeFixture()
        let host = try PhoneOutcomeTestHost(PhoneWorkoutOutcomeScreen(detail: .canonical(outcome),
            inbox: PhoneOutcomeInbox(clientProvider: { nil }),
            performStoredAction: { _ in }, openAdventureLog: {}, revealImmediately: true))
        defer { host.close() }
        try await settle()
        let page = try PageReading(host.window)
        XCTAssertFalse(page.text.contains("muscle memory"), "The text tag is gone: \(page.text)")
        let boosted = try edgeGreenPixels(in: page.image)
        XCTAssertGreaterThan(boosted.left, 200, "Chest's card should carry the green edge")
        XCTAssertEqual(boosted.right, 0, "Triceps' card carries no bonus, so no green edge")

        let plainHost = try PhoneOutcomeTestHost(PhoneWorkoutOutcomeScreen(
            detail: .canonical(try phoneOutcomeFixture()), inbox: PhoneOutcomeInbox(clientProvider: { nil }),
            performStoredAction: { _ in }, openAdventureLog: {}, revealImmediately: true))
        defer { plainHost.close() }
        try await settle()
        let plain = try edgeGreenPixels(in: windowPicture(plainHost.window))
        XCTAssertEqual(plain.left + plain.right, 0, "No skill carries a bonus, so no edge is drawn")
    }

    /// Pixels within a small tolerance of `IronroadStyle.progress` (#4CE887),
    /// split by which half of the screen they fall in.
    private func edgeGreenPixels(in image: UIImage) throws -> (left: Int, right: Int) {
        let cg = try XCTUnwrap(image.cgImage)
        let width = cg.width, height = cg.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        var left = 0, right = 0
        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                let r = Int(pixels[i]), g = Int(pixels[i + 1]), b = Int(pixels[i + 2])
                guard abs(r - 0x4C) < 24, abs(g - 0xE8) < 24, abs(b - 0x87) < 24 else { continue }
                if x < width / 2 { left += 1 } else { right += 1 }
            }
        }
        return (left, right)
    }

    func testContainedForgeReview() async throws {
        let outcome = try powerRewardReviewFixture()
        for (name, time) in [("counting", 1.0), ("blow", 5.0), ("result", 40.0)] {
            let receipt = try XCTUnwrap(outcome.kinetics)
            let host = try PhoneOutcomeTestHost(NavigationStack {
                PhoneKineticsForgeView(awards: outcome.skillAwards, totalXP: outcome.totalXP,
                    receipt: receipt, onContinue: {}, previewTime: time)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Close") {} }
                        ToolbarItem(placement: .confirmationAction) { Button("Skip") {} }
                    }
                    .toolbarBackground(IronroadStyle.phoneRail, for: .navigationBar)
                    .toolbarBackground(.visible, for: .navigationBar)
            }.preferredColorScheme(.dark))
            try await settle()
            let text = try host.renderedText(test: self, name: "forge-review-\(name)")
            XCTAssertTrue(text.contains("kinetic forge"), text)
            host.close()
        }
    }

    func testReducedMotionRendersCanonicalFacts() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .response)
        let host = try WorkoutViewHost(PhoneTestOutcomeDetail(inbox: inbox, revealImmediately: true))
        defer { host.close() }
        try await settle()
        try await settle()
        // Read once, because the facts must be there by now, and at 1x, where both arrows are found.
        let page = try PageReading(host.window, scale: 1)
        host.attach(page.image, to: self, name: "canonical-reduced-motion")
        let text = page.text.replacingOccurrences(of: "\\s*→\\s*", with: " → ", options: .regularExpression)
        XCTAssertFalse(text.contains("4 levels gained!"), "A raised-level receipt has no level-count card: \(text)")
        XCTAssertFalse(text.contains("fitness level"), "A legacy receipt has no snapshot for a Fitness tile: \(text)")
        // The stored aggregate body ("Chest 1 → 4 · Triceps 1 → 2") is no
        // longer rendered; the level tiles carry the same recorded facts.
        // OCR reads the card's "Triceps" in this face as "iriceps".
        XCTAssertTrue(text.contains("skills grown") && text.contains("riceps"), text)
        XCTAssertTrue(text.contains("1 → 4") && text.contains("1 → 2"), text)
        XCTAssertTrue(text.contains("chest"), text)
        // Since 10 Oct 2026 the totals tiles are gone and the per-skill XP
        // (+374 and +123) starts folded under its title.
        XCTAssertTrue(text.contains("skill xp"), text)
        XCTAssertFalse(text.contains("498") || text.contains("374") || text.contains("123"), text)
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
            let host = try PhoneOutcomeTestHost(PhoneTestOutcomeDetail(inbox: inbox, revealImmediately: true))
            try await settle()
            try await settle()
            let text = try host.renderedText(test: self, name: "canonical-variant-" + outcome.id)
            if outcome.presentation.category == .levelUp {
                XCTAssertFalse(text.contains(outcome.presentation.title.lowercased()),
                               "A raised-level receipt shows facts, not its stored headline: \(text)")
            } else {
                XCTAssertTrue(text.contains(outcome.presentation.title.lowercased()), text)
                XCTAssertTrue(text.contains(outcome.presentation.body.lowercased()), text)
            }
            // The XP list starts folded; a raised level shows on its card.
            XCTAssertTrue(text.contains("skill xp"), text)
            if let award = outcome.skillAwards.first, award.levelAfter > award.levelBefore {
                XCTAssertTrue(text.contains("\(award.levelAfter)"), text)
            }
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

    func testDeliveryFailureDoesNotRemoveCanonicalTrayRows() async throws {
        let first = try phoneOutcomeFixture()
        let second = try phoneOutcomeFixture(id: phoneEventID(2))
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([first, second], unseenCount: 2))
        await api.setSeenError(.transport)
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.refresh()
        inbox.open(first)
        await inbox.renderCanonicalForTest(first)
        inbox.presentedDetail = nil
        let host = try PhoneOutcomeTestHost(PhoneNotificationOverlay(inbox: inbox, showsBell: true, topInset: 0, availableHeight: 700)
            .onAppear { inbox.openInbox() })
        defer { host.close() }
        try await settle()
        XCTAssertEqual(inbox.outcomes.map(\.id), [second.id])
        let text = try host.renderedText(test: self, name: "receipt-error-with-canonical-row")
        XCTAssertFalse(text.contains("workout receipts need sync"), text)
        XCTAssertTrue(text.contains("chest"), text)
        XCTAssertTrue(text.contains("triceps"), text)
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
        let host = try PhoneOutcomeTestHost(PhoneTestOutcomeDetail(inbox: inbox))
        defer { host.close(); Task { await api.releaseSeen() } }
        await api.waitForSeenRequest()
        try await settle()
        let text = try host.renderedText(test: self, name: "reveal-with-held-receipt")
        XCTAssertTrue(text.contains("skill xp"), text)
        XCTAssertTrue(text.contains("bench day"), text)
        await api.releaseSeen()
    }

    func testNextDetailResetsRevealBeforeItsReceiptCompletes() async throws {
        let first = try phoneOutcomeFixture()
        // A raised-level receipt now opens complete (14 September), so the
        // timed reveal that this test watches restart belongs to a no-level
        // result.
        let second = try phoneLevelUpFixture(noLevel: true, id: phoneEventID(2))
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                     outcomes: [first.id: first, second.id: second])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        await inbox.handle(userInfo: phonePushPayload(eventID: first.id), origin: .response)
        let host = try PhoneOutcomeTestHost(PhoneTestOutcomeDetail(inbox: inbox))
        defer { host.close(); Task { await api.releaseSeen() } }
        try await settle()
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
        let host = try PhoneOutcomeTestHost(PhoneTestOutcomeDetail(inbox: inbox, revealImmediately: true))
        defer { host.close() }
        try await settle()
        let before = await api.markedEventIDs()
        XCTAssertTrue(before.isEmpty)
        await api.setUnseen(try phoneOutcomeList([outcome], unseenCount: 1))
        await inbox.refresh()
        try await settle()
        try await settle()
        let text = try host.renderedText(test: self, name: "fallback-upgraded-in-place")
        XCTAssertTrue(text.contains("skills grown") && text.contains("riceps"), text)
        let marked = await api.markedEventIDs()
        XCTAssertEqual(marked, [outcome.id])
    }

    func testAcknowledgedBacklogRemainsInTrayDuringReceiptFailure() async throws {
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
        let host = try PhoneOutcomeTestHost(PhoneNotificationOverlay(inbox: inbox, showsBell: true, topInset: 0, availableHeight: 700)
            .onAppear { inbox.openInbox() })
        defer { host.close() }
        try await settle()
        XCTAssertTrue(inbox.outcomes.isEmpty)
        let text = try host.renderedText(test: self, name: "receipt-retry-backlog")
        XCTAssertFalse(text.contains("workout receipts need sync"), text)
        XCTAssertTrue(text.contains("notifications"), text)
        XCTAssertEqual(inbox.notifications.count, 20)
        XCTAssertFalse(text.contains("no unseen workout outcomes"), text)
    }

    func testCurrentRootRefreshesSkillsForNewCanonicalRevisionsOnly() async throws {
        for runsLiveRefreshes in [true, false] {
            let fixture = try WorkoutRefreshFixture()
            defer { fixture.close() }
            let first = try phoneOutcomeFixture()
            let second = try phoneOutcomeFixture(id: phoneEventID(2))
            await fixture.outcomesAPI.setOutcome(second)
            let inbox = fixture.inbox
            let settings = fixture.reads.settings
            let notifications = PhoneNotificationCoordinator(
                center: PhoneNotificationCenterFake(state: .denied),
                application: PhoneRemoteApplicationFake(),
                installation: NotificationInstallation(platform: .ios, storage: CoordinatorMemoryInstallationStorage()),
                environmentProvider: { nil }, appVersion: "W2-test", inbox: inbox)
            let initialPass = observeWorkoutPass(fixture.coordinator)
            defer { initialPass.observation.cancel() }
            let host = try PhoneOutcomeTestHost(PhoneRootScreen(
                viewModel: fixture.coordinator.skills, settings: settings,
                energyStore: RecoveryEnergyStore(settings: settings,
                    persistence: RecoveryEnergyPersistence(rootOverride: fixture.reads.directory.appendingPathComponent("energy")),
                    permitsRefresh: { false }),
                notifications: notifications, lampSpends: PhoneLampSpendBook(settings: settings),
                runsLiveRefreshes: runsLiveRefreshes,
                workoutCoordinator: fixture.coordinator, initialDestination: .skills)
                .environment(\.scenePhase, .active))
            defer { host.close() }
            try await settle()
            if runsLiveRefreshes {
                try await awaitWorkoutPass(initialPass.events, phase: "Initial root reads")
                XCTAssertTrue(fixture.coordinator.isActive)
            }
            let initialSkillReads = await fixture.skillsAPI.calls
            let initialHistoryReads = await fixture.historyAPI.calls
            XCTAssertEqual(initialSkillReads, runsLiveRefreshes ? 1 : 0)
            XCTAssertEqual(initialHistoryReads, runsLiveRefreshes ? 1 : 0)

            await fixture.skillsAPI.succeed(workoutSkillsFixture(xp: 174))
            let firstPass = observeWorkoutPass(fixture.coordinator)
            defer { firstPass.observation.cancel() }
            await inbox.handle(userInfo: phonePushPayload(eventID: first.id), origin: .foreground)
            if runsLiveRefreshes {
                try await awaitWorkoutPass(firstPass.events, phase: "First canonical arrival")
                XCTAssertTrue(fixture.coordinator.isActive)
            }
            try await settle()
            let firstSkillReads = await fixture.skillsAPI.calls
            let firstHistoryReads = await fixture.historyAPI.calls
            XCTAssertEqual(firstSkillReads, initialSkillReads + (runsLiveRefreshes ? 1 : 0))
            XCTAssertEqual(firstHistoryReads, initialHistoryReads + (runsLiveRefreshes ? 1 : 0))
            XCTAssertEqual(fixture.coordinator.skills.totalLevel, runsLiveRefreshes ? 17 : 15)
            XCTAssertEqual(inbox.canonicalRevision, 1)

            await inbox.handle(userInfo: phonePushPayload(eventID: first.id), origin: .foreground)
            try await settle()
            let duplicateSkillReads = await fixture.skillsAPI.calls
            let duplicateHistoryReads = await fixture.historyAPI.calls
            XCTAssertEqual(duplicateSkillReads, firstSkillReads)
            XCTAssertEqual(duplicateHistoryReads, firstHistoryReads)
            XCTAssertEqual(inbox.canonicalRevision, 1)

            await fixture.skillsAPI.succeed(workoutSkillsFixture(xp: 276))
            let secondPass = observeWorkoutPass(fixture.coordinator)
            defer { secondPass.observation.cancel() }
            await inbox.handle(userInfo: phonePushPayload(eventID: second.id), origin: .foreground)
            if runsLiveRefreshes {
                try await awaitWorkoutPass(secondPass.events, phase: "Second canonical arrival")
                XCTAssertTrue(fixture.coordinator.isActive)
            }
            try await settle()
            let secondSkillReads = await fixture.skillsAPI.calls
            let secondHistoryReads = await fixture.historyAPI.calls
            XCTAssertEqual(secondSkillReads, initialSkillReads + (runsLiveRefreshes ? 2 : 0))
            XCTAssertEqual(secondHistoryReads, initialHistoryReads + (runsLiveRefreshes ? 2 : 0))
            XCTAssertEqual(fixture.coordinator.skills.totalLevel, runsLiveRefreshes ? 18 : 15)
            XCTAssertEqual(inbox.canonicalRevision, 2)
            host.close()
            try await settle()
            XCTAssertFalse(fixture.coordinator.isActive)
        }
    }

    private func observeWorkoutPass(_ coordinator: PhoneWorkoutRefreshCoordinator)
        -> (events: AsyncStream<Void>, observation: AnyCancellable)
    {
        let signal = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        // Subscribe before the trigger. A completed pass can precede the
        // awaiting test; its signal must survive that scheduling order.
        let observation = coordinator.$isRefreshing.dropFirst().filter { !$0 }.prefix(1).sink { _ in
            signal.continuation.yield(())
            signal.continuation.finish()
        }
        return (signal.stream, observation)
    }

    private func awaitWorkoutPass(_ events: AsyncStream<Void>, phase: String) async throws {
        let completed = try await withThrowingTaskGroup(of: Bool.self) { group in
            group.addTask {
                for await _ in events { return true }
                return false
            }
            group.addTask {
                try await Task.sleep(for: .seconds(5))
                return false
            }
            defer { group.cancelAll() }
            return try await group.next() ?? false
        }
        guard completed else {
            XCTFail("\(phase) did not finish its actual coordinator pass.")
            throw WorkoutReadTestError.timedOut
        }
    }

    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(350))
    }

    private func scrolledToBottom(_ host: PhoneOutcomeTestHost, name: String) throws -> String {
        func scrollView(_ view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView, scroll.contentSize.height > scroll.bounds.height { return scroll }
            return view.subviews.lazy.compactMap { scrollView($0) }.first
        }
        if let scroll = scrollView(host.window) {
            scroll.setContentOffset(CGPoint(x: 0, y: max(0, scroll.contentSize.height - scroll.bounds.height)), animated: false)
            RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        }
        return try host.renderedText(test: self, name: name)
    }
}

private struct PhoneTestOutcomeDetail: View {
    @ObservedObject var inbox: PhoneOutcomeInbox
    var revealImmediately = false

    var body: some View {
        if let detail = inbox.presentedDetail {
            PhoneWorkoutOutcomeScreen(detail: detail, inbox: inbox,
                performStoredAction: { _ in }, openAdventureLog: {}, revealImmediately: revealImmediately)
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
        // As in `WorkoutViewHost`: the app hosted here would open on the welcome.
        PhoneFirstRunHost.markCompleted(.standard)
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
        // A release opens the app as a new install does on this same simulator, once these are over.
        UserDefaults.standard.removeObject(forKey: FirstRunLaunchPolicy.completedKey)
    }

    func renderedText(test: XCTestCase, name: String) throws -> String {
        try recognizedLines(test: test, name: name).map(\.text).joined(separator: " ")
    }

    /// Like `renderedText`, but keeps each recognized line's on-screen
    /// bounding box (Vision's normalized, bottom-left-origin coordinates)
    /// alongside its lowercased text, so a check can tell not just *whether*
    /// a string is visible but *where* — e.g. which row it renders under.
    func recognizedLines(test: XCTestCase, name: String) throws -> [(text: String, box: CGRect)] {
        let page = try PageReading(window)
        test.add(pictureAttachment(page.image, name: name))
        let lines: [(text: String, box: CGRect)] = page.lines.map { line in
            (line.text.replacingOccurrences(of: "w'orkout", with: "workout")
                .trimmingCharacters(in: .whitespaces), line.box)
        }
        let attachment = XCTAttachment(string: lines.map(\.text).joined(separator: " "))
        attachment.name = name + "-recognized-text"
        attachment.lifetime = .keepAlways
        test.add(attachment)
        return lines
    }
}

/// As the server stores it: no XP or skill of the workout's own, the row's in the
/// sentence and in the stats.
private func phoneRowOnlyOutcomeFixture() throws -> WorkoutOutcomePayload {
    let finalizedAt = Date(timeIntervalSince1970: 1_100)
    let rows = Skill.allCases.map { skill in
        let before = skill == .conditioning ? 90_000 : 0, after = skill == .conditioning ? 90_743 : 0
        return WorkoutOutcomeSkillProgression(skill: skill, totalXPBefore: Double(before), totalXPAfter: Double(after),
            levelBefore: LevelCurve.level(forXP: before), levelAfter: LevelCurve.level(forXP: after))
    }
    let totalLevel = rows.reduce(0) { $0 + $1.levelAfter }
    return try WorkoutOutcomePayload(schemaVersion: 2, id: phoneEventID(92), source: .hevy,
        sourceWorkoutID: "evening-row", workoutID: "evening-row", workoutTitle: "Evening row",
        occurredAt: finalizedAt.addingTimeInterval(-100), finalizedAt: finalizedAt,
        energyXP: .init(status: .neutralUnavailable, tier: nil, multiplierNumerator: 1, multiplierDenominator: 1),
        totalXP: 0, totalLevelBefore: totalLevel, totalLevelAfter: totalLevel, skillAwards: [], reward: nil,
        presentation: .init(contentVersion: 3, category: .workoutSummary, categoryIdentifier: .workoutSummary,
            title: "Scored", body: "743 XP earned from Evening row. Current stats updated.", iconToken: .adventureLog,
            actionIdentifier: .viewWorkout, actionTitle: "View the log", route: .workoutOutcome),
        seenAt: nil, progression: .init(asOf: finalizedAt, skills: rows)).validated()
}

/// Chest carries a muscle-memory bonus this session; triceps, scored in the
/// same workout, carries none — so only chest's row should show the tag.
private func phoneMuscleMemoryOutcomeFixture() throws -> WorkoutOutcomePayload {
    let chestAward = 374.10689745911264
    let tricepsAward = 123.45527616150717
    let chestLevelBefore = LevelCurve.level(forXP: 0)
    let chestLevelAfter = LevelCurve.level(forXP: Int(chestAward))
    let tricepsLevelBefore = LevelCurve.level(forXP: 0)
    let tricepsLevelAfter = LevelCurve.level(forXP: Int(tricepsAward))
    return try WorkoutOutcomePayload(
        id: phoneEventID(900), source: .hevy, sourceWorkoutID: "muscle-memory-fixture",
        workoutID: "muscle-memory-fixture", workoutTitle: "Bench Day",
        occurredAt: Date(timeIntervalSince1970: 100), finalizedAt: Date(timeIntervalSince1970: 109),
        energyXP: .init(status: .neutralUnavailable, tier: nil, multiplierNumerator: 1, multiplierDenominator: 1),
        totalXP: chestAward + tricepsAward,
        totalLevelBefore: 13 + chestLevelBefore + tricepsLevelBefore,
        totalLevelAfter: 13 + chestLevelAfter + tricepsLevelAfter,
        skillAwards: [
            .init(skill: .chest, xpAwarded: chestAward, totalXPBefore: 0, totalXPAfter: chestAward,
                  levelBefore: chestLevelBefore, levelAfter: chestLevelAfter, muscleMemoryBonusXP: 100),
            .init(skill: .triceps, xpAwarded: tricepsAward, totalXPBefore: 0, totalXPAfter: tricepsAward,
                  levelBefore: tricepsLevelBefore, levelAfter: tricepsLevelAfter)
        ],
        reward: nil,
        presentation: .init(contentVersion: 1, category: .workoutSummary, categoryIdentifier: .workoutSummary,
            title: "Workout complete!", body: "Chest and triceps earned XP.", iconToken: .skill(.chest),
            actionIdentifier: .viewWorkout, actionTitle: "View workout", route: .workoutOutcome),
        seenAt: nil
    ).validated()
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

private func powerRewardReviewFixture() throws -> WorkoutOutcomePayload {
    let before = [31, 40, 24, 17, 21, 17, 22, 24, 29, 1, 12, 2, 10, 1, 1]
    let after = [33, 45, 28, 20, 24, 20, 24, 26, 33, 1, 12, 2, 10, 1, 1]
    let xp = [3965.11, 22856.50, 3884.28, 1214.24, 1832.19, 1214.24, 1946.06, 2059.88, 7235.53]
    let rows = Skill.allCases.enumerated().map { i, skill in
        WorkoutOutcomeSkillProgression(skill: skill, totalXPBefore: Double(LevelCurve.xp(forLevel: before[i])),
            totalXPAfter: Double(LevelCurve.xp(forLevel: after[i])), levelBefore: before[i], levelAfter: after[i])
    }
    let awards = rows.prefix(9).enumerated().map { i, row in
        WorkoutOutcomeSkillAward(skill: row.skill, xpAwarded: xp[i], totalXPBefore: row.totalXPBefore,
            totalXPAfter: row.totalXPAfter, levelBefore: row.levelBefore, levelAfter: row.levelAfter)
    }
    let date = Date(timeIntervalSince1970: 1_789_827_960)
    let total = xp.reduce(0, +)
    return try WorkoutOutcomePayload(schemaVersion: 2, id: phoneEventID(719), source: .hevy,
        sourceWorkoutID: "review-sample", workoutID: "review-sample", workoutTitle: "Ollie & Chris",
        occurredAt: date, finalizedAt: date,
        energyXP: .init(status: .neutralUnavailable, tier: nil, multiplierNumerator: 1, multiplierDenominator: 1),
        totalXP: total, totalLevelBefore: before.reduce(0, +), totalLevelAfter: after.reduce(0, +),
        skillAwards: awards, reward: nil,
        presentation: .init(contentVersion: 1, category: .levelUp, categoryIdentifier: .levelUp,
            title: "Workout complete!", body: "Your skills have grown.", iconToken: .skill(.chest),
            actionIdentifier: .viewLevels, actionTitle: "View levels", route: .workoutOutcome),
        seenAt: date, progression: .init(asOf: date, skills: rows),
        kinetics: Kinetics.forge(xp: total, bankedUnits: 78_875_000)).validated()
}


@MainActor
extension PhoneOutcomePresentationTests {
    func testWorkoutXPFitUsesRegisteredHouseFontAndRejectsOverflow() throws {
        XCTAssertNotNil(IronroadStyle.runeScapeFontName)
        XCTAssertTrue(PhoneWorkoutXPToastLayout.fits(text: "+1 XP from A.", availableWidth: 264))
        XCTAssertTrue(PhoneWorkoutXPToastLayout.fits(text: "+1 XP from A.\nCurrent stats updated.", availableWidth: 264))
        XCTAssertFalse(PhoneWorkoutXPToastLayout.fits(text: "+1 XP from A.\nCurrent stats updated.\nThird line.", availableWidth: 264))
        let long = "+1 XP from " + String(repeating: "Long workout name ", count: 20) + "uniqueending."
        XCTAssertFalse(PhoneWorkoutXPToastLayout.fits(text: long, availableWidth: 264))
        XCTAssertFalse(PhoneWorkoutXPToastLayout.fits(text: "+1 XP from A.", availableWidth: 50))
        XCTAssertFalse(PhoneWorkoutXPToastLayout.fits(text: "+1 XP from A.", availableWidth: .nan))
    }

    func testSmallWorkoutXPActuallyRendersBeforeReceiptAndExpiresOnce() async throws {
        let outcome = try smallXPOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1),
            outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        inbox.setSmallXPActive(true)
        await inbox.refresh()
        let beforeMount = await api.markedEventIDs()
        XCTAssertEqual(beforeMount, [])
        let feedback = CelebrationFeedbackRecorder()
        let host = try PhoneOutcomeTestHost(
            PhoneWorkoutOutcomeBanner(inbox: inbox, inFight: false)
                .frame(width: 264, height: 250)
                .environment(\.celebrationFeedback, feedback))
        defer { host.close() }
        try await settle()
        let text = try host.renderedText(test: self, name: "workout-xp-small-frozen-copy")
        XCTAssertTrue(text.contains("xp from a"), text)
        let afterMount = await api.markedEventIDs()
        XCTAssertEqual(afterMount, [outcome.id])
        XCTAssertEqual(feedback.sizes, [.small])
        try await Task.sleep(for: .milliseconds(2_100))
        XCTAssertNil(inbox.banner)
        let afterExpiry = await api.markedEventIDs()
        XCTAssertEqual(afterExpiry, [outcome.id])
        XCTAssertEqual(feedback.sizes, [.small])
    }

    func testOverflowUsesOrdinaryBannerAndKeepsFullReceiptAvailable() async throws {
        let title = String(repeating: "Long workout name ", count: 5) + "uniqueending"
        let outcome = try smallXPOutcomeFixture(title: title)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1),
            outcomes: [outcome.id: outcome])
        let inbox = PhoneOutcomeInbox(clientProvider: { api })
        inbox.setSmallXPActive(true)
        await inbox.refresh()
        let feedback = CelebrationFeedbackRecorder()
        let host = try PhoneOutcomeTestHost(
            PhoneWorkoutOutcomeBanner(inbox: inbox, inFight: false)
                .frame(width: 264, height: 250)
                .environment(\.celebrationFeedback, feedback))
        defer { host.close() }
        try await settle()
        let text = try host.renderedText(test: self, name: "workout-xp-overflow-ordinary-banner")
        XCTAssertTrue(text.contains("scored"), text)
        let ordinaryContent = try XCTUnwrap(inbox.banner)
        XCTAssertNil(inbox.smallXPNotice(for: ordinaryContent, identity: inbox.presentationIdentity),
            "After ordinary factual render, widening the viewport cannot announce the old XP as a new small reward.")
        XCTAssertEqual(feedback.sizes, [])
        try await Task.sleep(for: .milliseconds(2_100))
        XCTAssertEqual(inbox.banner, .canonical(outcome), "Overflow fallback keeps the existing native dismissal lifetime.")
        inbox.selectBanner()
        XCTAssertEqual(inbox.presentedDetail?.item?.presentation.body, outcome.presentation.body)
        let afterFallback = await api.markedEventIDs()
        XCTAssertEqual(afterFallback, [outcome.id])
    }
}


@MainActor
extension PhoneOutcomePresentationTests {
    func testActualRootWorkoutXPTwoLinePlacementAndExpiry() async throws {
        let outcome = try smallXPOutcomeFixture(schemaVersion: 2)
        let f = try XPActualRootFixture(outcomes: [outcome], width: 320)
        defer { f.close() }
        try await settle()
        let font = try XCTUnwrap(IronroadStyle.runeScapeFontName.flatMap { UIFont(name: $0, size: 17) })
        let textWidth: CGFloat = 320 - 64 - 66
        let text = NSAttributedString(string: outcome.presentation.body, attributes: [.font: font])
        let frame = CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(text as CFAttributedString), CFRange(location: 0, length: 0),
            CGPath(rect: CGRect(x: 0, y: 0, width: textWidth, height: 400), transform: nil), nil)
        let measured = CTFrameGetLines(frame) as! [CTLine]
        XCTAssertEqual(measured.count, 2)
        let last = CTLineGetStringRange(try XCTUnwrap(measured.last))
        XCTAssertEqual(last.location + last.length, text.length)
        let proof = XCTAttachment(string: "font=\(font.fontName); pointSize=17; toastWidth=256; textWidth=\(textWidth); lines=\(measured.count); body=\(outcome.presentation.body)")
        proof.name = "workout-xp-root-font-measurement"; proof.lifetime = .keepAlways; add(proof)
        await f.inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        // The message slides in over 0.3 s and stays for 2. On a busy Mac 0.35 s
        // caught it still moving.
        try await Task.sleep(for: .milliseconds(800))
        let lines = try f.host.recognizedLines(test: self, name: "workout-xp-root-two-lines")
        let first = try XCTUnwrap(lines.first { $0.text.contains("xp") && $0.text.contains("from") })
        let top = (1 - first.box.maxY) * f.host.window.bounds.height
        let railBottom = f.host.window.safeAreaInsets.top + PhoneShellOverlayLayout.topRailHeight
        XCTAssertGreaterThanOrEqual(top, railBottom + 8)
        XCTAssertLessThan(top, railBottom + 60)
        XCTAssertTrue(lines.map(\.text).joined(separator: " ").contains("current stats updated"))
        XCTAssertEqual(f.feedback.sizes, [.small])
        let marked = await f.api.markedEventIDs()
        XCTAssertEqual(marked, [outcome.id])
        try await waitForXPRoot(f.inbox, eventID: nil)
        // Model expiry starts the root's 0.3-second removal transition.
        try await settle()
        XCTAssertNil(f.inbox.banner)
        let expired = try f.host.renderedText(test: self, name: "workout-xp-root-expired")
        XCTAssertFalse(expired.contains("xp earned from"))
        XCTAssertEqual(f.feedback.sizes, [.small])
    }

    func testActualRootWorkoutXPQueueOrder() async throws {
        let first = try smallXPOutcomeFixture(id: phoneEventID(80), title: "First session")
        let second = try smallXPOutcomeFixture(id: phoneEventID(81), workoutID: "second", title: "Second session")
        let f = try XPActualRootFixture(outcomes: [first, second], width: 320)
        defer { f.close() }
        try await settle()
        await f.inbox.handle(userInfo: phonePushPayload(eventID: first.id), origin: .foreground)
        await f.inbox.handle(userInfo: phonePushPayload(eventID: second.id), origin: .foreground)
        try await settle()
        XCTAssertEqual(f.inbox.banner?.id, first.id)
        let top = try f.host.renderedText(test: self, name: "workout-xp-root-queue-first")
        XCTAssertTrue(top.contains("first session")); XCTAssertFalse(top.contains("second session"))
        try await waitForXPRoot(f.inbox, eventID: second.id)
        // One message fades into the next over 0.3 s, and each stays for 2.
        try await Task.sleep(for: .milliseconds(700))
        let next = try f.host.renderedText(test: self, name: "workout-xp-root-queue-second")
        XCTAssertTrue(next.contains("second session"))
        XCTAssertEqual(f.feedback.sizes, [.small, .small])
        let marked = await f.api.markedEventIDs()
        XCTAssertEqual(marked, [first.id, second.id])
        try await waitForXPRoot(f.inbox, eventID: nil)
        XCTAssertEqual(f.feedback.sizes, [.small, .small])
    }

    func testActualRootWorkoutXPOverflowDoesNotReplayWhenWidened() async throws {
        let outcome = try smallXPOutcomeFixture(title: "Evening conditioning session")
        let f = try XPActualRootFixture(outcomes: [outcome], width: 220)
        defer { f.close() }
        try await settle()
        XCTAssertFalse(PhoneWorkoutXPToastLayout.fits(text: outcome.presentation.body, availableWidth: 156))
        await f.inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        try await settle()
        let narrow = try f.host.renderedText(test: self, name: "workout-xp-root-overflow-narrow")
        XCTAssertTrue(narrow.contains("scored"))
        f.width.value = min(390, f.host.window.bounds.width)
        try await settle()
        XCTAssertTrue(PhoneWorkoutXPToastLayout.fits(text: outcome.presentation.body, availableWidth: f.width.value - 64))
        let wide = try f.host.renderedText(test: self, name: "workout-xp-root-overflow-wide")
        XCTAssertTrue(wide.contains("scored"))
        XCTAssertEqual(f.feedback.sizes, [])
        XCTAssertNil(f.inbox.smallXPNotice(for: try XCTUnwrap(f.inbox.banner), identity: f.inbox.presentationIdentity))
        try await Task.sleep(for: .milliseconds(2100))
        XCTAssertEqual(f.inbox.banner, .canonical(outcome))
        let marked = await f.api.markedEventIDs()
        XCTAssertEqual(marked, [outcome.id])
    }

    private func waitForXPRoot(_ inbox: PhoneOutcomeInbox, eventID: String?) async throws {
        let deadline = Date().addingTimeInterval(4)
        while inbox.banner?.id != eventID && Date() < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertEqual(inbox.banner?.id, eventID)
    }
}

@MainActor
private final class XPActualRootWidth: ObservableObject { @Published var value: CGFloat; init(_ value: CGFloat) { self.value = value } }

private struct XPActualRootContainer: View {
    let root: PhoneRootScreen
    @ObservedObject var width: XPActualRootWidth
    var body: some View {
        root.frame(width: width.value).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .environment(\.scenePhase, .active)
    }
}

@MainActor
private final class XPActualRootFixture {
    let reads = WorkoutReadFixture()
    let api: PhoneOutcomeAPIFake
    let inbox: PhoneOutcomeInbox
    let host: PhoneOutcomeTestHost
    let width: XPActualRootWidth
    let feedback = CelebrationFeedbackRecorder()
    init(outcomes: [WorkoutOutcomePayload], width: CGFloat) throws {
        let settings = reads.settings
        api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
            outcomes: Dictionary(uniqueKeysWithValues: outcomes.map { ($0.id, $0) }))
        let api = api
        inbox = PhoneOutcomeInbox(clientProvider: { api }, identityProvider: { .current(settings) })
        let notifications = PhoneNotificationCoordinator(center: PhoneNotificationCenterFake(state: .denied),
            application: PhoneRemoteApplicationFake(),
            installation: NotificationInstallation(platform: .ios, storage: CoordinatorMemoryInstallationStorage()),
            environmentProvider: { nil }, appVersion: "xp-root-test", inbox: inbox)
        let root = PhoneRootScreen(viewModel: .preview(), settings: settings,
            energyStore: RecoveryEnergyStore(settings: settings,
                persistence: RecoveryEnergyPersistence(rootOverride: reads.directory.appendingPathComponent("energy")),
                permitsRefresh: { false }), notifications: notifications, lampSpends: PhoneLampSpendBook(settings: settings),
            runsLiveRefreshes: false, initialDestination: .home)
        self.width = XPActualRootWidth(width)
        host = try PhoneOutcomeTestHost(XPActualRootContainer(root: root, width: self.width)
            .environment(\.celebrationFeedback, feedback).preferredColorScheme(.dark))
    }
    func close() { host.close(); reads.removeCache() }
}
