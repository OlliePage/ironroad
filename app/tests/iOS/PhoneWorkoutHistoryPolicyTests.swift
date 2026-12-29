import IronroadCore
import SwiftUI
import UIKit
import XCTest
@testable import Ironroad

@MainActor
final class PhoneWorkoutHistoryPolicyTests: XCTestCase {
    /// Production card with injected, locally constructed ledger facts. This is
    /// component rendering proof, not a live account or server fixture capture.
    func testEnergyCardRendersShortTitleAndPublishedNeutralForecast() async throws {
        try ReleaseCheck.leavesOut("reads the words about Energy on a page")
        let now = RecoveryEnergyPreviewFixtures.now
        let raw = "Reintro - Full Body A (4 to 6 weeks)"
        let event = RecoveryEnergyEvent(id: "energy-card-render", kind: .workout, effectiveAt: now,
            requestedDelta: -30, title: raw, detail: nil, sleepDurationSeconds: nil)
        let snapshot = RecoveryEnergyDeviceSnapshot(storeInstanceID: "energy-card-render", revision: 1,
            balance: 0, band: .low,
            entries: [.init(event: event, balanceBefore: 30, appliedDelta: -30, balanceAfter: 0)],
            sleepState: .notEnabled, refreshedAt: now)
        let host = try WorkoutViewHost(NavigationStack {
            PhoneEnergyCard(store: .preview(snapshot: snapshot), latestPolicy: .energyEvidence,
                publishedPolicy: .published(policy: .immediateNeutral))
                .padding(18)
        })
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "PC7-component-Energy-short-title-neutral",
            until: { $0.contains("full body a") && $0.contains("next workout") })
            .replacingOccurrences(of: "\u{0440}", with: "p")
        XCTAssertTrue(text.contains("full body a"), text)
        XCTAssertTrue(text.contains("next workout") && text.contains("full xp"), text)
        XCTAssertFalse(text.contains("reintro") || text.contains("4 to 6 weeks") || text.contains("0.25"), text)
    }

    /// 238 points is the card's width on a 320-point phone. It broke 100 into 10
    /// and 0 there, which reads as "10 /100 0", and WORKOUTS into WORKOUT and S.
    func testEnergyCardBreaksNoFigureAndNoWordOnTheNarrowestPhone() async throws {
        try ReleaseCheck.leavesOut("measures words on a narrower iPhone than the one it is for")
        let card = PhoneEnergyCard(store: .preview(snapshot: .init(storeInstanceID: "energy-card-narrow", revision: 1,
            balance: 100, band: .energized, entries: [], sleepState: .notEnabled,
            refreshedAt: RecoveryEnergyPreviewFixtures.now)), latestPolicy: .energyEvidence)
        let host = try WorkoutViewHost(NavigationStack { card.frame(width: 238) })
        defer { host.close() }
        func isWhole(_ text: String) -> Bool {
            text.filter { !$0.isWhitespace }.contains("100/100") && text.contains("workouts")
        }
        let text = try await host.renderedText(test: self, name: "energy-card-238", until: isWhole)
        XCTAssertTrue(isWhole(text), text)
    }

    /// The guide behind the Power level is as wide on every iPhone. It broke
    /// Conditioning into Conditionin and g beside a figure of five digits.
    func testPowerGuideBreaksNoSkillsName() async throws {
        try ReleaseCheck.leavesOut("reads a skill's name in the Power guide")
        let guide = FitnessLevelGuide(levelsBySkill: [.chest: 62, .back: 64, .shoulders: 58, .biceps: 55, .triceps: 57,
            .forearms: 44, .quads: 61, .hamstrings: 52, .glutes: 54, .calves: 38, .core: 47, .endurance: 66,
            .conditioning: 49, .flexibility: 33, .prayer: 45])
        let route = try XCTUnwrap(guide.routes.prefix(3).first { $0.skill == .conditioning })
        XCTAssertTrue((10_000...99_999).contains(route.xpNeeded), "\(route.xpNeeded)")
        let host = try WorkoutViewHost(PhoneFitnessGuide(guide: guide, openWiki: {}))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "power-guide", until: { $0.contains("conditioning") })
        XCTAssertTrue(text.contains("conditioning"), text)
        XCTAssertTrue(text.contains("levels"), "The figures keep their place: \(text)")
    }

    /// The Energy page names a workout as the Energy card on Home does.
    func testEnergyPageListsAWorkoutByItsShortTitle() async throws {
        try ReleaseCheck.leavesOut("reads the words about Energy on a page")
        let now = RecoveryEnergyPreviewFixtures.now
        let events = [("a", "Upper - A"), ("b", "Reintro - Full Body A (4 to 6 weeks)")].map { id, title in
            RecoveryEnergyEvent(id: "energy-page-\(id)", kind: .workout, effectiveAt: now,
                requestedDelta: -30, title: title, detail: nil, sleepDurationSeconds: nil)
        }
        let snapshot = RecoveryEnergyDeviceSnapshot(storeInstanceID: "energy-page-render", revision: 1,
            balance: 0, band: .low,
            entries: [.init(event: events[0], balanceBefore: 60, appliedDelta: -30, balanceAfter: 30),
                      .init(event: events[1], balanceBefore: 30, appliedDelta: -30, balanceAfter: 0)],
            sleepState: .notEnabled, refreshedAt: now)
        let host = try WorkoutViewHost(NavigationStack {
            PhoneEnergyDetailScreen(store: .preview(snapshot: snapshot), latestPolicy: .energyEvidence)
        })
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "PC7-component-Energy-page-short-title",
            until: { $0.contains("full body a") && $0.contains("upper") })
        XCTAssertTrue(text.contains("full body a"), text)
        XCTAssertTrue(text.contains("upper"), "A name is more than its last letter: \(text)")
        XCTAssertFalse(text.contains("reintro") || text.contains("4 to 6 weeks"), text)
    }

    func testEquippedCatalogueBoostRendersBeforeFigureWithoutScrolling() async throws {
        try ReleaseCheck.leavesOut("looks at where a boost stands on Equipment")
        let host = try WorkoutViewHost(PhoneEquipmentScreen(viewModel: .preview(equipped: true)))
        defer { host.close() }
        let page = try await host.renderedPage(test: self, name: "PC7-component-equipped-boost",
            until: { $0.contains("barbell lifts") })
        let text = page.text
        XCTAssertTrue(text.contains("chest") && text.contains("+5%") && text.contains("barbell lifts"), text)
        let boost = try XCTUnwrap(page.lines.first { $0.text.contains("+5%") })
        XCTAssertGreaterThan(boost.box.midY, 0.5, "The actual boost row must be visible in the upper half before the figure")
    }

    /// F34 of the 3 October audit: only the weapon slot could ever fill. The boots are
    /// the one brown thing in the middle of the page and the shield the one on the
    /// right; empty slots, rails and stone are grey.
    func testEquipmentDrawsTheBootsAndShieldWornFromTheBag() async throws {
        try ReleaseCheck.leavesOut("counts brown points on Equipment")
        let worn: [WornSlot: ItemID] = [.feet: "wayfarer_boots", .shield: "wayfarer_shield"]
        let defence = WornLoadout(equipment: nil, bagWorn: worn).totalDefence
        let host = try WorkoutViewHost(PhoneEquipmentScreen(viewModel: .preview(), bagWorn: worn))
        defer { host.close() }
        let page = try await host.renderedPage(test: self, name: "PC10-component-equipment-worn-from-bag",
            until: { $0.contains("defence \(defence)") })
        XCTAssertTrue(page.text.contains("defence \(defence)"), page.text)
        let brown = try brownPixelsBelowHeadings(in: page.image)
        XCTAssertEqual(brown[0], 0, "Nothing is worn on the left, so an empty slot must not count as art")
        XCTAssertGreaterThan(brown[1], 500, "The feet slot must show the boots")
        XCTAssertGreaterThan(brown[2], 500, "The shield slot must show the shield")
    }

    func testHomeAndScrolledHomeKeepCurrentForecastAndSavedOutcomeDistinct() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let now = RecoveryEnergyPreviewFixtures.now
        let raw = "Reintro - Full Body A (4 to 6 weeks)"
        let outcome = try decodedOutcome(source: "cachedSnapshot", status: .applied)
        let debit = RecoveryEnergyWorkoutDebit(workoutID: "home-energy-truth", occurredAt: now,
            title: raw, cost: 22, formulaVersion: 1)
        let summary = WorkoutSummaryPayload(id: debit.workoutID, title: raw,
            startedAt: now.addingTimeInterval(-3600), endedAt: now, exerciseCount: 1,
            attributions: [.init(skill: .chest, xp: outcome.awardedXP)], detailsAvailable: true,
            recoveryEnergyDebit: debit, recoveryEnergyXP: outcome)
        let event = RecoveryEnergyEvent(id: debit.workoutID, kind: .workout, effectiveAt: now,
            requestedDelta: -22, title: raw, detail: nil, sleepDurationSeconds: nil)
        let snapshot = RecoveryEnergyDeviceSnapshot(storeInstanceID: "home-energy-truth", revision: 1,
            balance: 0, band: .low,
            entries: [.init(event: event, balanceBefore: 22, appliedDelta: -22, balanceAfter: 0)],
            sleepState: .notEnabled, refreshedAt: now)
        let host = try await homeHost(fixture, workout: summary, energy: snapshot)
        defer { host.close() }
        let top = try await host.renderedText(test: self, name: "PC7-component-Home-current-neutral-forecast",
            until: { $0.contains("next workout") && $0.contains("full body a") })
            .replacingOccurrences(of: "\u{0440}", with: "p")
        XCTAssertTrue(top.contains("next workout") && top.contains("full xp"), top)
        XCTAssertTrue(top.contains("full body a"), top)
        func scrollViews(_ view: UIView) -> [UIScrollView] {
            (view as? UIScrollView).map { [$0] } ?? [] + view.subviews.flatMap(scrollViews)
        }
        let scroll = try XCTUnwrap(scrollViews(host.window).filter { $0.isScrollEnabled }
            .max { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height })
        XCTAssertGreaterThan(scroll.contentSize.height, scroll.bounds.height + 20)
        let initialOffset = scroll.contentOffset.y
        try host.scrollMainContentToBottom()
        XCTAssertGreaterThan(scroll.contentOffset.y, initialOffset + 20, "The capture must exercise actual scrolling")
        let bottom = try await host.renderedText(test: self, name: "PC7-component-Home-scrolled-saved-outcome",
            until: { self.containsMultiplier($0, value: "0.75") })
            .replacingOccurrences(of: "\u{0440}", with: "p")
        XCTAssertTrue(containsMultiplier(bottom, value: "0.75"), bottom)
        XCTAssertTrue(bottom.contains("workout xp"), bottom)
    }

    /// F17 of the 3 October audit. At the panel's 348 points a six-figure award
    /// leaves this title about 127 of them, which is three lines.
    func testHomeShowsTheWholeLatestWorkoutTitleBesideASixFigureAward() async throws {
        try ReleaseCheck.leavesOut("reads the words and sizes on Home")
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let now = RecoveryEnergyPreviewFixtures.now
        let workout = WorkoutSummaryPayload(id: "home-long-title", title: "Reintro - Full Body A (4 to 6 weeks)",
            startedAt: now.addingTimeInterval(-3600), endedAt: now, exerciseCount: 1,
            attributions: [.init(skill: .chest, xp: 226_857)], detailsAvailable: true)
        let host = try await homeHost(fixture, workout: workout, energy: RecoveryEnergyPreviewFixtures.noHistory, width: 348)
        defer { host.close() }
        _ = try await host.renderedText(test: self, name: "F17-Home-top", until: { $0.contains("next workout") })
        try host.scrollMainContentToBottom()
        let text = try await host.renderedText(test: self, name: "F17-Home-whole-workout-title",
            until: { $0.contains("weeks") })
        XCTAssertTrue(text.contains("weeks"), "The title's last word is cut off: \(text)")
        // Vision reads the house face's pixel comma as a stop, a space or nothing.
        XCTAssertNotNil(text.range(of: #"226[,.\s]*857"#, options: .regularExpression), text)
    }

    /// The three suggested routes at the 348 points the panel leaves on a
    /// 402-point phone, the 321 on a 375-point one and the 266 on a 320-point
    /// one: first with the longest skill name among them, then with rows that
    /// only just fit beside their figures on the 375-point phone.
    func testHomeShowsEveryRoutesNameAndFigureWhole() async throws {
        try ReleaseCheck.leavesOut("reads the words and sizes on Home")
        let read = WorkoutReadFixture()
        defer { read.removeCache() }
        let close = read.skills(api: ControlledWorkoutRead(SkillsPayload(skills: Skill.allCases.map { skill in
            let level = [.hamstrings, .glutes, .endurance].contains(skill) ? 30 : skill.powerGroup == .primary ? 40 : 35
            let xp = Double(LevelCurve.xp(forLevel: level))
            return .init(skill: skill.rawValue, displayName: skill.displayName, level: level, earnedXP: xp,
                         grantedXP: 0, totalXP: xp, xpToNextLevel: nil, progress: 0)
        }, totalLevel: 0)))
        await close.refresh()
        let now = RecoveryEnergyPreviewFixtures.now
        let workout = WorkoutSummaryPayload(id: "home-routes", title: "Legs A", startedAt: now.addingTimeInterval(-3600),
            endedAt: now, exerciseCount: 1, attributions: [.init(skill: .quads, xp: 900)], detailsAvailable: true)
        for (name, grid) in [("home-suggested-routes", SkillGridViewModel.preview()), ("home-close-routes", close)] {
            let routes = FitnessLevelGuide(
                levelsBySkill: Dictionary(uniqueKeysWithValues: grid.snapshots.map { ($0.skill, $0.level) }),
                totalXPBySkill: Dictionary(uniqueKeysWithValues: grid.snapshots.map { ($0.skill, $0.totalXP) })).routes.prefix(3)
            XCTAssertTrue(routes.contains { $0.skill == (grid === close ? .hamstrings : .conditioning) && $0.xpNeeded > 9_999 }, "\(routes)")
            // Vision reads the house face's pixel comma as a stop, a space or nothing.
            let parts = routes.flatMap {
                [$0.skill.displayName.lowercased(),
                 XPFormat.whole(Double($0.xpNeeded)).replacingOccurrences(of: ",", with: #"[,.\s]*"#) + #"\s*xp"#]
            }
            func isWhole(_ part: String, in text: String) -> Bool { text.range(of: part, options: .regularExpression) != nil }
            for width in [348, 321, 266] as [CGFloat] {
                let fixture = WorkoutReadFixture()
                defer { fixture.removeCache() }
                let host = try await homeHost(fixture, workout: workout, energy: RecoveryEnergyPreviewFixtures.noHistory, width: width, skills: grid)
                defer { host.close() }
                let text = try await host.renderedText(test: self, name: "\(name)-\(Int(width))",
                    until: { text in parts.allSatisfy { isWhole($0, in: text) } })
                for part in parts { XCTAssertTrue(isWhole(part, in: text), "\(part) at \(width) points: \(text)") }
            }
        }
    }

    /// An entry from Apple Health has no exercises to count and is missing
    /// nothing, so Home's card reads as its Log row does. 266 points is what a
    /// 320-point phone leaves the panel.
    func testHomeSaysWhereAnAppleHealthEntryWasRecorded() async throws {
        try ReleaseCheck.leavesOut("reads the words and sizes on Home")
        for width in [nil, 266] as [CGFloat?] { try await checkHomeSaysWhereAnAppleHealthEntryWasRecorded(width: width) }
    }

    private func checkHomeSaysWhereAnAppleHealthEntryWasRecorded(width: CGFloat?) async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let ended = Date(timeIntervalSince1970: 1_792_068_900)
        let ride = WorkoutSummaryPayload(id: "activity-health-ride", title: "Cycling",
            startedAt: ended.addingTimeInterval(-900), endedAt: ended, exerciseCount: 0,
            attributions: [.init(skill: .endurance, xp: 3_210)], detailsAvailable: false)
        let history = fixture.history(api: ControlledWorkoutRead(.init(workouts: [ride])))
        await history.refresh()
        let sync = PhoneWorkoutSyncStatusViewModel(settings: fixture.settings,
            cache: .syncStatus(rootURL: fixture.directory),
            request: { _, _ in WorkoutSyncPayload(configured: true).withLivePolicy(.immediateNeutral) })
        let host = try WorkoutViewHost(NavigationStack {
            PhoneHomeScreen(viewModel: .preview(), settings: fixture.settings, energyStore: .preview(snapshot: .initial()),
                history: history, syncStatus: sync, unseenOutcomeCount: 0, openOutcomeInbox: {}, refreshWorkoutProgress: {})
                .frame(width: width)
        })
        defer { host.close() }
        let size = width.map { "-\(Int($0))" } ?? ""
        _ = try await host.renderedText(test: self, name: "home-above-an-apple-health-entry\(size)",
            until: { $0.contains("your progress") })
        try host.scrollMainContentToBottom()
        let text = try await host.renderedText(test: self, name: "home-latest-from-apple-health\(size)",
            until: { $0.contains("cycling") && $0.contains("health") && $0.filter { !$0.isWhitespace }.contains("15m") })
        // The line wraps beside the XP figure, so its words are read one by one.
        // Vision can read Apple as Aople.
        XCTAssertTrue(text.contains("recorded") && text.contains("health"), text)
        XCTAssertTrue(text.filter { !$0.isWhitespace }.contains("15m"), text)
        XCTAssertFalse(text.contains("exercises"), text)
        XCTAssertFalse(text.contains("summary only"), text)
    }

    func testDiaryTaskSheetRendersActualDumbbellExclusionProgress() async throws {
        try ReleaseCheck.leavesOut("reads the words of one achievement")
        let catalogue = DiaryCatalogue.builtIn
        let task = try XCTUnwrap(catalogue.tasks.first { $0.id == "barbell.medium.standard-bench-100pc" })
        let now = RecoveryEnergyPreviewFixtures.now
        let set = DiarySetEvidence(workoutID: "diary-render", startedAt: now.addingTimeInterval(-3600), occurredAt: now,
            exerciseIndex: 0, setIndex: 0, templateID: "3601968B", title: "Bench Press (Dumbbell)",
            templateType: "weight_reps", primaryMuscleGroup: "chest", isCustom: false, setType: "normal",
            weightKilograms: 30, repetitions: 8, durationSeconds: nil, distanceMetres: nil)
        let standing = try XCTUnwrap(DiaryJudge.evaluate(DiaryEvidence(sets: [set], bodyMass: { _ in
            BodyMassReading(kilograms: 80, measuredAt: nil, source: .configured)
        }, now: now), tasks: [task]).first)
        let progress = try XCTUnwrap(standing.progress)
        let row = DiaryTaskPayload(id: task.id, text: task.text, detail: nil, completedAt: nil, evidence: nil,
            progress: .init(fraction: progress.fraction, text: progress.text), strike: nil)
        let host = try WorkoutViewHost(PhoneDiaryTaskSheet(sheet: try XCTUnwrap(DiariesPresentation.sheet(row)),
                                                            example: .constant(nil)))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "PC7-component-diary-dumbbell-exclusion",
            until: { $0.contains("this standard needs a barbell") })
        XCTAssertTrue(text.contains("this standard needs a barbell"), text)
        XCTAssertTrue(text.contains("other equipment"), text)
        XCTAssertNil(standing.completion)
    }

    func testCurrentNeutralForecastKeepsSavedReducedWorkoutReceipt() async throws {
        let forecast = try XCTUnwrap(EnergyExplainer.forecastHeadline(balance: 0,
            published: .published(policy: .immediateNeutral), fallback: .energyEvidence, canWrite: true))
        XCTAssertEqual(forecast, "NEXT WORKOUT · FULL XP")
        let outcome = try decodedOutcome(source: "cachedSnapshot", status: .applied)
        let host = try WorkoutViewHost(PhoneWorkoutXPContext(debit: nil, outcome: outcome))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "saved-workout-versus-current-forecast",
            until: { self.containsMultiplier($0, value: "0.75") })
            .replacingOccurrences(of: "\u{0440}", with: "p")
        XCTAssertTrue(text.contains("workout xp"), text)
        XCTAssertTrue(containsMultiplier(text, value: "0.75"), text)
        XCTAssertFalse(text.contains("next workout"), text)
        XCTAssertEqual(outcome.receiptCopy.explanation, nil)
    }

    func testSettledImmediateHistoryShowsNoRestatingNoticeAndNoEnergyCost() async throws {
        try ReleaseCheck.leavesOut("reads the words about Energy on a page")
        let text = try await renderedHistory(policy: .immediateNeutral, status: .neutralUnavailable,
            name: "immediate-history")
        XCTAssertFalse(text.contains("workout xp recorded"), text)
        XCTAssertFalse(text.contains("xp was added when this workout arrived"), text)
        XCTAssertFalse(text.contains("energy cost") || text.contains("recovery details"), text)
    }

    func testLegacyAndEvidenceHistoryShowOnlyTheMultiplier() async throws {
        try ReleaseCheck.leavesOut("reads the words about Energy on a page")
        for policy: WorkoutXPFinalizationPolicy? in [nil, .energyEvidence] {
            for status: RecoveryEnergyXPStatus in [.pending, .neutralUnavailable] {
                let text = try await renderedHistory(policy: policy, status: status,
                    name: "evidence-history-\(policy?.rawValue ?? "legacy")-\(status.rawValue)")
                XCTAssertTrue(text.contains("energy cost"), text)
                XCTAssertEqual(text.contains("1.00"), status == .neutralUnavailable, text)
                XCTAssertFalse(text.contains("verif") || text.contains("recovery details"), text)
                XCTAssertFalse(text.contains("workout xp recorded"), text)
                // F42 of the 3 October audit: a small "ENERGY UNAVAILABLE · BASE XP" note
                // sat beside the Energy the same receipt had just taken.
                XCTAssertFalse(text.contains("unavailable"), text)
                if status == .pending {
                    let pattern = try NSRegularExpression(pattern: #"base\s*xp\s*is\s*recorded"#)
                    XCTAssertEqual(pattern.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text)), 1,
                        "The empty XP breakdown owns one pending sentence; the Energy context must not repeat it: \(text)")
                }
            }
        }
    }

    func testImmediatePendingHistoryDoesNotAskForEnergyVerification() async throws {
        try ReleaseCheck.leavesOut("reads the words about Energy on a page")
        let text = try await renderedHistory(policy: .immediateNeutral, status: .pending,
            name: "immediate-history-processing")
        XCTAssertTrue(text.contains("your workout is being processed"), text)
        XCTAssertFalse(text.contains("energy") || text.contains("evidence"), text)
    }

    func testMultiplierLabelsUseTwoDecimalsAndTierColour() {
        let cases: [(RecoveryEnergyXPTier, Int, Int, String)] = [
            (.freshLegs, 11, 10, "\u{00D7}1.10"), (.normal, 1, 1, "\u{00D7}1.00"),
            (.lowEnergy, 3, 4, "\u{00D7}0.75"), (.exhausted, 1, 4, "\u{00D7}0.25")]
        for (tier, numerator, denominator, label) in cases {
            let outcome = RecoveryEnergyXPOutcomePayload(status: .applied, preWorkoutBalance: 80, tier: tier,
                multiplier: .init(numerator: numerator, denominator: denominator), formulaVersion: 1,
                baseXP: 1234.5, awardedXP: 1543.2, finalizationPolicy: nil)
            XCTAssertEqual(outcome.multiplierLabel, label)
            XCTAssertEqual(outcome.multiplierColour, outcome.colour)
        }
    }

    func testPendingMultiplierIsAMutedDash() {
        let outcome = RecoveryEnergyXPOutcomePayload(status: .pending, preWorkoutBalance: nil, tier: nil,
            multiplier: .init(numerator: 1, denominator: 1), formulaVersion: 1,
            baseXP: 452, awardedXP: 452, finalizationPolicy: .energyEvidence)
        XCTAssertEqual(outcome.multiplierLabel, "\u{00D7}\u{2014}")
        XCTAssertEqual(outcome.multiplierColour, IronroadStyle.muted)
    }

    func testCachedEstimateReceiptIsOnlyTheMultiplierAtEveryBalance() {
        for balance in [0, 22, 89, 100] {
            let tier = RecoveryEnergyXPCalculator.tier(for: balance)
            let multiplier = RecoveryEnergyXPCalculator.multiplier(for: tier)
            let outcome = RecoveryEnergyXPOutcomePayload(status: .applied, preWorkoutBalance: balance,
                tier: tier, multiplier: multiplier, formulaVersion: 1, baseXP: 452,
                awardedXP: multiplier.applying(to: 452), finalizationPolicy: .energyEvidence,
                evidenceSource: "cachedSnapshot")
            XCTAssertEqual(outcome.multiplierLabel, "\u{00D7}" + String(format: "%.2f", multiplier.value))
            for banned in ["Started at", "\u{2192}", "ORIGINAL", "/100"] {
                XCTAssertFalse(outcome.multiplierLabel.contains(banned), banned)
            }
        }
    }

    func testProvisionalReceiptIsFullXPMultiplier() throws {
        let outcome = try decodedOutcome(source: "none", status: .neutralUnavailable)
        XCTAssertEqual(outcome.multiplierLabel, "\u{00D7}1.00")
        XCTAssertEqual(outcome.multiplierColour, IronroadStyle.cream)
    }

    func testEvidenceSourceDoesNotChangeTheMultiplier() throws {
        for source: String? in [nil, "futureSource", "cachedSnapshot"] {
            let applied = try decodedOutcome(source: source, status: .applied)
            XCTAssertEqual(applied.multiplierLabel, "\u{00D7}0.75")
        }
    }

    func testCachedAndProvisionalHistoryRenderTheirMultiplierWithoutAnEnergyDebit() async throws {
        try ReleaseCheck.leavesOut("reads the words about Energy on a page")
        for (source, status, shown) in [("cachedSnapshot", RecoveryEnergyXPStatus.applied, "0.75"),
                                        ("none", RecoveryEnergyXPStatus.neutralUnavailable, "1.00")] {
            let outcome = try decodedOutcome(source: source, status: status)
            let host = try WorkoutViewHost(PhoneWorkoutXPContext(debit: nil, outcome: outcome))
            defer { host.close() }
            let text = try await host.renderedText(test: self, name: "energy-history-\(source)",
                until: { self.containsMultiplier($0, value: shown) })
                .replacingOccurrences(of: "\u{0440}", with: "p")
            XCTAssertTrue(containsMultiplier(text, value: shown), text)
            XCTAssertFalse(text.contains("started at") || text.contains("original") || text.contains("/100"), text)
            XCTAssertFalse(text.contains("energy cost"), text)
        }
    }

    func testCachedAndProvisionalHistoryKeepEnergyCostAndRenderMultiplier() async throws {
        try ReleaseCheck.leavesOut("reads the words about Energy on a page")
        for (source, status, shown) in [("cachedSnapshot", RecoveryEnergyXPStatus.applied, "0.75"),
                                        ("none", RecoveryEnergyXPStatus.neutralUnavailable, "1.00")] {
            let outcome = try decodedOutcome(source: source, status: status)
            let text = try await renderedHistory(policy: .energyEvidence, status: status,
                name: "energy-history-with-debit-\(source)", outcome: outcome)
            XCTAssertTrue(text.contains("energy cost"), text)
            XCTAssertTrue(text.contains(shown), text)
            XCTAssertFalse(text.contains("started at") || text.contains("original") || text.contains("/100"), text)
        }
    }

    func testEnergyChecksDoNotChangeTheOriginalMultiplier() throws {
        for source in ["serverReestimate", "phoneAttestation"] {
            let original = try decodedOutcome(source: "cachedSnapshot", status: .applied)
            let checked = RecoveryEnergyXPOutcomePayload(status: original.status,
                preWorkoutBalance: original.preWorkoutBalance, tier: original.tier,
                multiplier: original.multiplier, formulaVersion: original.formulaVersion,
                baseXP: original.baseXP, awardedXP: original.awardedXP,
                finalizationPolicy: original.finalizationPolicy, evidenceSource: original.evidenceSource,
                energyChecks: [.init(id: "check", checkedAt: Date(), source: source, fromTier: .lowEnergy,
                    toTier: .normal, fromBalance: 22, fromProvisional: false, toBalance: 48,
                    xpChange: 113, levelKept: false)])
            XCTAssertEqual(checked.multiplierLabel, original.multiplierLabel)
            XCTAssertEqual(checked.awardedXP, original.awardedXP)
        }
    }

    func testEnergyReceiptCopyIsRegisteredAndPassesDisplayPolicy() throws {
        let labels = try [decodedOutcome(source: "cachedSnapshot", status: .applied),
            decodedOutcome(source: "none", status: .neutralUnavailable),
            RecoveryEnergyXPOutcomePayload(status: .pending, preWorkoutBalance: nil, tier: nil,
                multiplier: .init(numerator: 1, denominator: 1), formulaVersion: 1,
                baseXP: 452, awardedXP: 452, finalizationPolicy: .energyEvidence)].map(\.multiplierLabel)
        let registered = DisplayCopyRegistry.allDisplayStrings()
            .filter { $0.context == "energyReceipt" }.map(\.text)
        for text in labels + [EnergyExplainer.fullXPForNow] {
            XCTAssertTrue(registered.contains(text), text)
            XCTAssertTrue(DisplayCopyPolicy.violations(in: text, context: "energyReceipt").isEmpty, text)
        }
    }

    func testEnergyCheckRowsRenderSignedChangesWithoutClipping() async throws {
        let checks: [RecoveryEnergyCheckPayload] = [
            .init(id: "up", checkedAt: Date(), source: "phoneAttestation", fromTier: .lowEnergy, toTier: .normal,
                  fromBalance: 22, toBalance: 48, xpChange: 113.08, levelKept: false),
            .init(id: "down", checkedAt: Date(), source: "serverReestimate", fromTier: .normal, toTier: .exhausted,
                  fromBalance: 44, fromProvisional: false, toBalance: 7, xpChange: -186.1, levelKept: true),
            .init(id: "zero", checkedAt: Date(), source: "serverReestimate", fromTier: nil, toTier: .exhausted,
                  fromProvisional: true, toBalance: 7, xpChange: 0, levelKept: true),
            .init(id: "down-uncapped", checkedAt: Date(), source: "phoneAttestation", fromTier: .normal, toTier: .exhausted,
                  fromBalance: 44, toBalance: 7, xpChange: -240, levelKept: false)
        ]
        XCTAssertEqual(checks[0].historyLine, "Energy check · started at 48, not about 22 · +113 XP")
        XCTAssertEqual(checks[1].historyLine, "Energy check · started at about 7, not about 44 · −186 XP · level kept")
        XCTAssertEqual(checks[0].historyDirection, .increase)
        XCTAssertEqual(checks[1].historyDirection, .decrease)
        XCTAssertEqual(checks[2].historyDirection, .unchanged)
        let host = try WorkoutViewHost(VStack(spacing: 14) {
            ForEach(checks) { PhoneEnergyCheckRow(check: $0) }
        }.padding(16).frame(width: 320).background(IronroadStyle.background))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "task12-energy-check-up-down-zero", until: { $0.contains("186") && $0.contains("240") })
            .replacingOccurrences(of: "\u{0440}", with: "p")
        XCTAssertTrue(text.contains("113"), text)
        XCTAssertTrue(text.contains("186"), text)
        XCTAssertTrue(text.contains("about 44"), text)
        XCTAssertNotNil(text.range(of: "le[vy]el\\s*kept", options: .regularExpression), text)
    }

    func testSkillHistoryRowsShowSignedCheckAndOrdinaryAdjustment() async throws {
        let rows: [SkillLedgerEntryPayload] = [
            .init(id: "down", workoutID: "w", workoutTitle: "Energy check", occurredAt: Date(), exerciseIndex: nil,
                exerciseTitle: nil, setCount: 0, xp: -186, kind: "energy_check", detailsAvailable: false,
                energyCheck: .init(id: "down", checkedAt: Date(), source: "phoneAttestation", fromTier: .normal,
                    toTier: .exhausted, fromBalance: 44, toBalance: 7, xpChange: -186, levelKept: true)),
            .init(id: "adjustment", workoutID: "projection:4", workoutTitle: "Progression adjustment", occurredAt: Date(),
                exerciseIndex: nil, exerciseTitle: nil, setCount: 0, xp: -42, kind: "projection_adjustment", detailsAvailable: false)
        ]
        let host = try WorkoutViewHost(VStack(spacing: 14) {
            ForEach(rows) { PhoneSkillLedgerEntryRow(entry: $0, skill: .chest) }
        }.padding(16).frame(width: 320).background(IronroadStyle.background))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "task12-skill-history-signed", until: { $0.contains("186") })
            .replacingOccurrences(of: "\u{0440}", with: "p")
        XCTAssertTrue(text.contains("186"), text)
        XCTAssertTrue(text.contains("42"), text)
        XCTAssertNotNil(text.range(of: "le[vy]el\\s*kept", options: .regularExpression), text)
        XCTAssertFalse(text.contains("+186") || text.contains("+42"), text)
        XCTAssertEqual(EnergyHistoryPresentation.signedXP(0), "0")
        XCTAssertEqual(EnergyHistoryPresentation.signedXP(-0.2), "0")
        XCTAssertEqual(EnergyHistoryPresentation.colour(-0.2), EnergyHistoryPresentation.colour(0))
    }

    /// F25 of the 3 October audit: three rows fit above the resource bar only while a
    /// row whose lift takes two lines stays within 96 points.
    func testSkillHistoryRowWithATwoLineLiftStaysShort() {
        let row = UIHostingController(rootView: historyRow(routine: "Reintro - Full Body A (4 to 6 weeks)"))
        let height = row.sizeThatFits(in: CGSize(width: 319, height: CGFloat.infinity)).height
        XCTAssertGreaterThan(height, 60, "The row did not lay out")
        XCTAssertLessThanOrEqual(height, 96)
    }

    /// The routine shares its line with the day. One that fits is shown whole, a long
    /// one by its short title, and one with no short title keeps a line to itself.
    func testSkillHistoryRowsCutNoRoutineOffBesideTheDay() async throws {
        try ReleaseCheck.leavesOut("reads the words of a skill's history")
        let routines = ["Reintro - Full Body A (4 to 6 weeks)", "Upper - A", "Conditioning workout",
                        "Lower Body Strength - B"]
        let host = try WorkoutViewHost(VStack(spacing: 10) {
            ForEach(routines, id: \.self) { self.historyRow(routine: $0) }
        })
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "F25-skill-history-rows", until: {
            $0.contains("full body a") && $0.contains("upper") && $0.contains("conditioning workout")
                && $0.contains("lower body strength") && $0.components(separatedBy: "2026").count > routines.count
        })
        XCTAssertTrue(text.contains("full body a"), text)
        XCTAssertFalse(text.contains("reintro"), "A routine too long for the row uses its short title: \(text)")
        XCTAssertTrue(text.contains("upper"), "A routine that fits is shown whole: \(text)")
        XCTAssertTrue(text.contains("conditioning workout"), text)
        XCTAssertTrue(text.contains("lower body strength"), "A name too long for the day's line is not cut to a letter: \(text)")
        XCTAssertEqual(text.components(separatedBy: "2026").count - 1, routines.count, "Every row keeps its day: \(text)")
    }

    func testEnergyHistoryCopyIsRegisteredAndPassesDisplayPolicy() {
        _ = EnergyHistoryPresentation.registration
        let strings = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "energyHistory" }
        XCTAssertGreaterThan(strings.count, 10)
        for string in strings { XCTAssertTrue(DisplayCopyPolicy.violations(in: string.text, context: string.context).isEmpty, string.text) }
    }

    /// Home over one saved workout while the server pays full XP. `width` is the
    /// panel's content width; nil fills the window.
    private func homeHost(_ fixture: WorkoutReadFixture, workout: WorkoutSummaryPayload, energy: RecoveryEnergyDeviceSnapshot,
                          width: CGFloat? = nil, skills: SkillGridViewModel = .preview()) async throws -> WorkoutViewHost {
        let history = fixture.history(api: ControlledWorkoutRead(.init(workouts: [workout])))
        await history.refresh()
        let sync = PhoneWorkoutSyncStatusViewModel(settings: fixture.settings,
            cache: .syncStatus(rootURL: fixture.directory),
            request: { _, _ in WorkoutSyncPayload(configured: true).withLivePolicy(.immediateNeutral) })
        await sync.refresh()
        return try WorkoutViewHost(NavigationStack {
            PhoneHomeScreen(viewModel: skills, settings: fixture.settings, energyStore: .preview(snapshot: energy),
                history: history, syncStatus: sync, unseenOutcomeCount: 0, openOutcomeInbox: {}, refreshWorkoutProgress: {})
                .frame(width: width, height: 560)
        })
    }

    /// One set-by-set row at the history list's own width on a 402-point phone.
    private func historyRow(routine: String) -> some View {
        PhoneSkillLedgerEntryRow(entry: .init(id: routine, workoutID: "w", workoutTitle: routine,
            occurredAt: RecoveryEnergyPreviewFixtures.now, exerciseIndex: 0, exerciseTitle: "Bench Press (Dumbbell)",
            setCount: 5, xp: 16_435, kind: "earned", detailsAvailable: true), skill: .chest, showsSetDisclosure: true)
            .frame(width: 319)
    }

    /// Leather and wood pixels in the left, middle and right thirds of the window,
    /// leaving out its top third, where the amber headings are.
    private func brownPixelsBelowHeadings(in image: UIImage) throws -> [Int] {
        let cg = try XCTUnwrap(image.cgImage)
        let width = cg.width, height = cg.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        var thirds = [0, 0, 0]
        for y in (height / 3)..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                let red = Int(pixels[i]), green = Int(pixels[i + 1]), blue = Int(pixels[i + 2])
                if red > green + 30, green > blue + 10 { thirds[x * 3 / width] += 1 }
            }
        }
        return thirds
    }

    private func decodedOutcome(source: String?, status: RecoveryEnergyXPStatus,
                                policy: WorkoutXPFinalizationPolicy? = .energyEvidence) throws
        -> RecoveryEnergyXPOutcomePayload {
        let applied = status == .applied
        let outcome = RecoveryEnergyXPOutcomePayload(status: status,
            preWorkoutBalance: applied ? 22 : nil, tier: applied ? .lowEnergy : nil,
            multiplier: applied ? .init(numerator: 3, denominator: 4) : .init(numerator: 1, denominator: 1),
            formulaVersion: 1, baseXP: 452, awardedXP: applied ? 339 : 452,
            finalizationPolicy: policy, evidenceSource: source)
        return try JSONDecoder().decode(RecoveryEnergyXPOutcomePayload.self,
            from: JSONEncoder().encode(outcome)).validated()
    }

    /// Vision reads the visible decimal in the 15pt house face as a space in
    /// the no-debit receipt. Exact decimal formatting is guarded separately by
    /// testMultiplierLabelsUseTwoDecimalsAndTierColour; no digits are ignored.
    private func containsMultiplier(_ text: String, value: String) -> Bool {
        let parts = value.split(separator: ".").map(String.init)
        guard parts.count == 2 else { return false }
        let pattern = #"(?<![0-9])"# + NSRegularExpression.escapedPattern(for: parts[0])
            + #"(?:\.|\s+)"# + NSRegularExpression.escapedPattern(for: parts[1]) + #"(?![0-9])"#
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    private func renderedHistory(policy: WorkoutXPFinalizationPolicy?, status: RecoveryEnergyXPStatus,
                                 name: String, outcome: RecoveryEnergyXPOutcomePayload? = nil) async throws -> String {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let summary = WorkoutSummaryPayload(id: "policy-history", title: "Stored workout",
            startedAt: date.addingTimeInterval(-1800), endedAt: date, exerciseCount: 1,
            attributions: status == .pending ? [] : [.init(skill: .chest, xp: outcome?.awardedXP ?? 83)], detailsAvailable: true,
            recoveryEnergyDebit: .init(workoutID: "policy-history", occurredAt: date,
                title: "Stored workout", cost: 8, formulaVersion: 1),
            recoveryEnergyXP: outcome ?? .init(status: status, preWorkoutBalance: nil, tier: nil,
                multiplier: .init(numerator: 1, denominator: 1), formulaVersion: 1,
                baseXP: 83, awardedXP: 83, finalizationPolicy: policy))
        // Exercise the real decoded history payload and row. Its stored policy
        // alone decides how a saved workout's finalization is explained.
        let payload = try JSONDecoder().decode(WorkoutListPayload.self,
            from: JSONEncoder().encode(WorkoutListPayload(workouts: [summary])))
        let model = fixture.history(api: ControlledWorkoutRead(payload))
        await model.refresh()
        let host = try WorkoutViewHost(PhoneAdventureLogScreen(settings: fixture.settings,
            unseenOutcomeCount: 0, openOutcomeInbox: {}, viewModel: model))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(350))
        // The house pixel face's p reads to OCR as a Cyrillic р
        // (PhoneLevelUpPresentationTests narrows the same confusable).
        return try host.renderedText(test: self, name: name)
            .replacingOccurrences(of: "\u{0440}", with: "p")
    }
}
