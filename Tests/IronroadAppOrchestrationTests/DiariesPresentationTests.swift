import Foundation
import Testing
import IronroadCore

@testable import IronroadAppOrchestration

@Suite("Diaries presentation")
struct DiariesPresentationTests {
    private static func task(
        id: String, text: String = "Bench press your body mass for 5 repetitions", detail: String? = nil,
        completedAt: Date? = nil, evidence: String? = nil,
        progress: DiaryProgressPayload? = nil, strike: DiaryStrikePayload? = nil
    ) -> DiaryTaskPayload {
        DiaryTaskPayload(id: id, text: text, detail: detail, completedAt: completedAt, evidence: evidence,
                         progress: progress, strike: strike)
    }

    private static func tier(
        _ tier: DiaryTier, tasks: [DiaryTaskPayload], reward: DiaryRewardPayload? = nil
    ) -> DiaryTierPayload {
        let completed = tasks.filter(\.isComplete).count
        return DiaryTierPayload(
            tier: tier, name: DiaryCopy.tierName(tier), tasks: tasks, completedCount: completed,
            taskCount: tasks.count,
            reward: reward ?? DiaryRewardPayload(
                items: [DiaryRewardItemPayload(itemID: "lamp_standard", name: "Lamp (Standard)", quantity: 1)],
                claimable: completed == tasks.count && !tasks.isEmpty, claimedAt: nil
            )
        )
    }

    private static func diary(id: DiaryID = "barbell", icon: String = "barbell", tiers: [DiaryTierPayload]) -> DiaryPayload {
        DiaryPayload(id: id, name: "Barbell", motto: "Iron sharpens iron.", icon: icon, tiers: tiers)
    }

    // MARK: - Tier markers (done / partial / not started)

    @Test("A complete tier marks done; a started tier marks partial with its fraction; an untouched tier marks not started")
    func tierMarkers() {
        let payload = Self.diary(tiers: [
            Self.tier(.easy, tasks: [Self.task(id: "e1", completedAt: Date(), evidence: "done")]),
            Self.tier(.medium, tasks: [
                Self.task(id: "m1", completedAt: Date(), evidence: "done"),
                Self.task(id: "m2"), Self.task(id: "m3"), Self.task(id: "m4"), Self.task(id: "m5"),
            ]),
            Self.tier(.hard, tasks: [Self.task(id: "h1"), Self.task(id: "h2")]),
        ])
        let row = DiariesPresentation.listRow(payload)
        // Elite has no tasks defined at all for this diary, so it gets no
        // marker (review finding 8) — three markers, not four.
        #expect(row.markers.map(\.id) == [.easy, .medium, .hard])
        #expect(row.markers[0].kind == .done)
        #expect(row.markers[0].label == "Easy")
        #expect(row.markers[1].kind == .partial)
        #expect(row.markers[1].label == "Medium 1/5")
        #expect(row.markers[2].kind == .notStarted)
        #expect(row.markers[2].label == "Hard")
    }

    @Test("A diary missing a tier renders only its real tiers, not a segment that can never fill")
    func missingTierRendersNoMarker() {
        let row = DiariesPresentation.listRow(Self.diary(tiers: [
            Self.tier(.easy, tasks: [Self.task(id: "e1", completedAt: Date(), evidence: "done")]),
        ]))
        #expect(row.markers.map(\.id) == [.easy])
        #expect(row.accessibilityLabel == "Barbell, 1 of 1 tasks; Easy complete")
    }

    // MARK: - OSRS-style bar segments (it-diaries-polish)

    @Test("A segment's fill fraction is 1 for a complete tier, the raw proportion for a partial one, 0 for untouched")
    func segmentFillFractions() {
        let payload = Self.diary(tiers: [
            Self.tier(.easy, tasks: [Self.task(id: "e1", completedAt: Date(), evidence: "done")]),
            Self.tier(.medium, tasks: [
                Self.task(id: "m1", completedAt: Date(), evidence: "done"),
                Self.task(id: "m2"), Self.task(id: "m3"), Self.task(id: "m4"), Self.task(id: "m5"),
            ]),
            Self.tier(.hard, tasks: [Self.task(id: "h1"), Self.task(id: "h2")]),
        ])
        let row = DiariesPresentation.listRow(payload)
        #expect(row.markers[0].fillFraction == 1)
        #expect(row.markers[1].fillFraction == 0.2)
        #expect(row.markers[2].fillFraction == 0)
    }

    @Test("A row's fraction text is compact 'done/total'; the row and its count turn complete only when every tier is done")
    func rowFractionAndCompleteness() {
        let incomplete = DiariesPresentation.listRow(Self.diary(tiers: [
            Self.tier(.easy, tasks: [Self.task(id: "e1", completedAt: Date(), evidence: "done"), Self.task(id: "e2")]),
        ]))
        #expect(incomplete.fractionText == "1/2")
        #expect(!incomplete.isComplete)

        let complete = DiariesPresentation.listRow(Self.diary(tiers: [
            Self.tier(.easy, tasks: [Self.task(id: "e1", completedAt: Date(), evidence: "done")]),
        ]))
        #expect(complete.fractionText == "1/1")
        #expect(complete.isComplete)
    }

    @Test("The row's VoiceOver sentence names the diary, its overall count, then each tier's own standing")
    func rowAccessibilityLabel() {
        let payload = Self.diary(tiers: [
            Self.tier(.easy, tasks: [Self.task(id: "e1", completedAt: Date(), evidence: "done")]),
            Self.tier(.medium, tasks: [
                Self.task(id: "m1", completedAt: Date(), evidence: "done"),
                Self.task(id: "m2"), Self.task(id: "m3"),
            ]),
            Self.tier(.hard, tasks: [Self.task(id: "h1")]),
            Self.tier(.elite, tasks: [Self.task(id: "x1")]),
        ])
        let row = DiariesPresentation.listRow(payload)
        #expect(row.accessibilityLabel ==
            "Barbell, 2 of 6 tasks; Easy complete, Medium 1 of 3, Hard not started, Elite not started")
    }

    // MARK: - Counted items (it-diaries-polish task 2)

    @Test("An open counting task with a counted list shows 'Counted: …' naming each lift once, not each equipment template")
    func countedLineShowsOnOpenCountingTask() {
        let row = DiariesPresentation.taskRow(Self.task(
            id: "t4", progress: DiaryProgressPayload(fraction: 0.6, text: "3 of 5 lifts",
                counted: ["Bench Press", "Deadlift", "Bent Over Row"])
        ))
        #expect(row.countedLine == "Counted: Bench Press, Deadlift, Bent Over Row")
    }

    @Test("No counted line when the progress carries no counted list")
    func noCountedLineWithoutAList() {
        let row = DiariesPresentation.taskRow(Self.task(
            id: "t5", progress: DiaryProgressPayload(fraction: 0.5, text: "best 8 of 15 repetitions")
        ))
        #expect(row.countedLine == nil)
    }

    // MARK: - Evidence vs progress vs struck

    @Test("A done task shows its date and evidence; an open task with progress shows its fraction and text")
    func evidenceAndProgress() {
        let doneRow = DiariesPresentation.taskRow(Self.task(
            id: "t1", completedAt: Date(timeIntervalSince1970: 1_756_857_600), // 3 Sep 2025 UTC
            evidence: "Bench Press (Barbell), 80 kg × 5"
        ))
        #expect(doneRow.isDone)
        #expect(doneRow.evidenceLine == "3 Sep 2025 · Bench Press (Barbell), 80 kg × 5")
        #expect(doneRow.swipeAction == .untick)
        #expect(doneRow.struckNote == nil)

        let openRow = DiariesPresentation.taskRow(Self.task(
            id: "t2", progress: DiaryProgressPayload(fraction: 0.8, text: "8 of 10 lifts")
        ))
        #expect(!openRow.isDone)
        #expect(openRow.progressFraction == 0.8)
        #expect(openRow.progressText == "8 of 10 lifts")
        #expect(openRow.swipeAction == .none)
        #expect(openRow.struckNote == nil)
    }

    @Test("A struck task shows as not done, with a note naming the ignored evidence and the standing hint")
    func struckTaskShowsNote() {
        let row = DiariesPresentation.taskRow(Self.task(
            id: "t3",
            strike: DiaryStrikePayload(evidence: "Bench Press (Barbell), 80 kg × 5",
                                      struckAt: Date(timeIntervalSince1970: 1_756_857_600))
        ))
        #expect(!row.isDone)
        #expect(row.evidenceLine == nil)
        #expect(row.swipeAction == .restore)
        #expect(row.struckNote == "Ignored: 3 Sep 2025 · Bench Press (Barbell), 80 kg × 5. " +
                "This won't count for this task. Swipe back to restore.")
    }

    // MARK: - Claimable vs claimed

    @Test("A complete tier with no stored claim is claimable; a stored claim shows its date instead")
    func claimableVsClaimed() {
        let claimableTier = Self.tier(.easy, tasks: [Self.task(id: "e1", completedAt: Date(), evidence: "done")])
        #expect(DiariesPresentation.page(Self.diary(tiers: [claimableTier])).tiers[0].reward.claimable)
        #expect(DiariesPresentation.page(Self.diary(tiers: [claimableTier])).tiers[0].reward.claimedText == nil)

        let claimedTier = Self.tier(
            .easy, tasks: [Self.task(id: "e1", completedAt: Date(), evidence: "done")],
            reward: DiaryRewardPayload(
                items: [DiaryRewardItemPayload(itemID: "lamp_standard", name: "Lamp (Standard)", quantity: 3)],
                claimable: false, claimedAt: Date(timeIntervalSince1970: 1_757_808_000) // 14 Sep 2025 UTC
            )
        )
        let claimedRow = DiariesPresentation.page(Self.diary(tiers: [claimedTier])).tiers[0]
        #expect(!claimedRow.reward.claimable)
        #expect(claimedRow.reward.claimedText == "Claimed 14 Sep 2025")
        #expect(claimedRow.reward.items.first?.text == "Lamp (Standard) × 3")
    }

    // MARK: - Unknown icon

    @Test("An icon outside the app's built-in set shows a plain book")
    func unknownIconFallsBackToBook() {
        #expect(DiariesPresentation.icon("barbell") == "barbell")
        #expect(DiariesPresentation.icon("a-brand-new-icon") == "book")
        let row = DiariesPresentation.listRow(Self.diary(icon: "a-brand-new-icon", tiers: [
            Self.tier(.easy, tasks: [Self.task(id: "e1")])
        ]))
        #expect(row.icon == "book")
    }

    // MARK: - Server order kept

    @Test("Tiers and tasks keep exactly the order the payload sent them in")
    func serverOrderIsKept() {
        let payload = Self.diary(tiers: [
            Self.tier(.elite, tasks: [Self.task(id: "z"), Self.task(id: "a")]),
            Self.tier(.easy, tasks: [Self.task(id: "m"), Self.task(id: "b")]),
        ])
        let page = DiariesPresentation.page(payload)
        #expect(page.tiers.map(\.id) == [.elite, .easy])
        #expect(page.tiers[0].tasks.map(\.id) == ["z", "a"])
        #expect(page.tiers[1].tasks.map(\.id) == ["m", "b"])
    }

    @Test("The diary and tier count text reuses the shared 'N of M tasks' copy")
    func countText() {
        let payload = Self.diary(tiers: [
            Self.tier(.easy, tasks: [Self.task(id: "e1", completedAt: Date(), evidence: "done"), Self.task(id: "e2")]),
        ])
        #expect(DiariesPresentation.listRow(payload).countText == DiaryCopy.taskCount(completed: 1, of: 2))
        #expect(DiariesPresentation.page(payload).tiers[0].countText == DiaryCopy.taskCount(completed: 1, of: 2))
    }
}
