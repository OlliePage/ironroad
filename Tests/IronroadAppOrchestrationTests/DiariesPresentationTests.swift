import Foundation
import Testing
import IronroadCore

@testable import IronroadAppOrchestration

@Suite("Diaries presentation")
struct DiariesPresentationTests {
    private static func task(
        id: String, text: String = "Bench press your body mass for 5 repetitions", detail: String? = nil,
        completedAt: Date? = nil, evidence: String? = nil,
        progress: DiaryProgressPayload? = nil, strike: DiaryStrikePayload? = nil, guide: DiaryGuidePayload? = nil
    ) -> DiaryTaskPayload {
        DiaryTaskPayload(id: id, text: text, detail: detail, completedAt: completedAt, evidence: evidence,
                         progress: progress, strike: strike, guide: guide)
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
        DiaryPayload(id: id, name: id.rawValue.capitalized, motto: "Iron sharpens iron.", icon: icon, tiers: tiers)
    }

    private static func book(_ diaries: [DiaryPayload]) -> DiariesPayload {
        DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: diaries, notices: [])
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

    // MARK: - The list's reward tag, total and last finished

    @Test("A row says that a reward is waiting until it is claimed")
    func rowShowsAWaitingReward() {
        func row(_ reward: DiaryRewardPayload) -> DiaryListRow {
            DiariesPresentation.listRow(Self.diary(tiers: [
                Self.tier(.easy, tasks: [Self.task(id: "e1", completedAt: Date(), evidence: "done")], reward: reward),
                Self.tier(.medium, tasks: [Self.task(id: "m1")]),
            ]))
        }
        #expect(row(DiaryRewardPayload(items: [], claimable: true, claimedAt: nil)).rewardWaiting)
        #expect(!row(DiaryRewardPayload(items: [], claimable: false, claimedAt: Date())).rewardWaiting)
    }

    @Test("The total counts every diary's tasks")
    func totalCountsEveryDiary() {
        let done = Date()
        let book = Self.book([
            Self.diary(tiers: [Self.tier(.easy, tasks: [Self.task(id: "a", completedAt: done), Self.task(id: "b")])]),
            Self.diary(id: "road", tiers: [
                Self.tier(.easy, tasks: [Self.task(id: "c", completedAt: done)]),
                Self.tier(.hard, tasks: [Self.task(id: "d"), Self.task(id: "e")]),
            ]),
        ])
        #expect(DiariesPresentation.total(book) == "2/5")
    }

    @Test("The last few finished come newest first and name their diary; one workout's tasks keep the book's order")
    func lastFinishedNewestFirst() {
        func at(_ day: Int) -> Date { Date(timeIntervalSince1970: 1_789_214_400 + Double(day) * 86_400) }
        let book = Self.book([
            Self.diary(tiers: [
                Self.tier(.easy, tasks: [
                    Self.task(id: "first", text: "Bench press", completedAt: at(0)),
                    Self.task(id: "open"),
                    Self.task(id: "newest", text: "Deadlift", completedAt: at(9)),
                ]),
                Self.tier(.medium, tasks: [Self.task(id: "together-1", text: "Squat", completedAt: at(4))]),
            ]),
            Self.diary(id: "road", tiers: [
                Self.tier(.easy, tasks: [Self.task(id: "together-2", text: "Run 5 km", completedAt: at(4))]),
            ]),
        ])
        #expect(DiariesPresentation.lastFinished(book) == [
            DiaryFinishedRow(id: "newest", diary: "barbell", text: "Deadlift", whenText: "Barbell · 21 Sep 2026"),
            DiaryFinishedRow(id: "together-1", diary: "barbell", text: "Squat", whenText: "Barbell · 16 Sep 2026"),
            DiaryFinishedRow(id: "together-2", diary: "road", text: "Run 5 km", whenText: "Road · 16 Sep 2026"),
        ])
        #expect(DiariesPresentation.lastFinished(Self.book([Self.diary(tiers: [
            Self.tier(.easy, tasks: [Self.task(id: "open")]),
        ])])).isEmpty)
    }

    // MARK: - The sheet an open row opens (tf-diary-task-examples)

    @Test("An open row opens a sheet holding its workings: detail, progress and what already counts")
    func openRowOpensItsWorkings() throws {
        let task = Self.task(
            id: "t2", detail: "Each lift counts once.",
            progress: DiaryProgressPayload(fraction: 0.6, text: "3 of 5 lifts",
                                           counted: ["Bench Press", "Deadlift", "Bent Over Row"]))
        #expect(DiariesPresentation.taskRow(task).opensSheet)

        let sheet = try #require(DiariesPresentation.sheet(task))
        #expect(sheet.id == "t2")
        #expect(sheet.text == task.text)
        #expect(sheet.detail == "Each lift counts once.")
        #expect(sheet.progressFraction == 0.6)
        #expect(sheet.progressText == "3 of 5 lifts")
        #expect(sheet.countedLine == "Counted: Bench Press, Deadlift, Bent Over Row")
    }

    @Test("An unticked task still opens a sheet, and a done one opens none")
    func onlyDoneTasksOpenNothing() {
        let struck = Self.task(id: "t3", strike: DiaryStrikePayload(evidence: "e", struckAt: Date()))
        #expect(DiariesPresentation.taskRow(struck).opensSheet)
        #expect(DiariesPresentation.sheet(struck) != nil)

        let done = Self.task(id: "t1", completedAt: Date(), evidence: "done")
        #expect(!DiariesPresentation.taskRow(done).opensSheet)
        #expect(DiariesPresentation.sheet(done) == nil)
    }

    private static func reps(_ names: String?...) -> DiaryExample {
        DiaryExample(rule: .each, target: 5, numbers: names.map {
            .init(unit: .repetitions, name: $0, value: 5, step: 1, minimum: 5, maximum: 100)
        })
    }

    private static let lifts = ["Bench Press (Barbell)", "Bench Press (Dumbbell)"]

    @Test("The example names the first exercise that counts, and the rest follow it with how many more there are")
    func sheetShowsItsGuide() throws {
        let sheet = try #require(DiariesPresentation.sheet(Self.task(id: "t6", guide: DiaryGuidePayload(
            example: Self.reps(nil), note: "Sets with added weight don't count.", exercises: Self.lifts, moreExercises: 2,
            shortfall: "Your best is Pull Up, 4 repetitions. It is 1 rep short."))))
        #expect(sheet.shortfall == "Your best is Pull Up, 4 repetitions. It is 1 rep short.")
        #expect(sheet.example == Self.reps(nil))
        #expect(sheet.exampleExercise == "Bench Press (Barbell)")
        #expect(sheet.exercisesHeading == "Also counts")
        #expect(sheet.exercises == [Self.lifts[1]])
        #expect(sheet.moreExercises == "and 2 more")
        #expect(sheet.note == "Sets with added weight don't count.")
        #expect(sheet.countedLine == nil)
    }

    @Test("Where several lifts add up, or any set will do, every exercise is listed")
    func sheetListsEveryExercise() throws {
        for example in [Self.reps("Squat", "Bench press"), nil] {
            let sheet = try #require(DiariesPresentation.sheet(Self.task(
                id: "t6", guide: DiaryGuidePayload(example: example, note: nil, exercises: Self.lifts))))
            #expect(sheet.exampleExercise == nil)
            #expect(sheet.exercisesHeading == "Exercises that count")
            #expect(sheet.exercises == Self.lifts)
            #expect(sheet.moreExercises == nil)
        }
    }

    @Test("Without a guide, or with an example this build cannot read, the sheet keeps the task's words")
    func sheetWithoutAnExample() throws {
        let bare = try #require(DiariesPresentation.sheet(Self.task(id: "t7", detail: "Any press counts.")))
        #expect(bare.detail == "Any press counts.")
        #expect(bare.example == nil)
        #expect(bare.exercises.isEmpty)
        #expect(bare.moreExercises == nil && bare.shortfall == nil)

        let later = try APIJSONCoding.decode(DiaryExample.self, from: Data(#"{"rule":"a-later-rule","target":5,"numbers":[]}"#.utf8))
        let sheet = try #require(DiariesPresentation.sheet(Self.task(
            id: "t8", guide: DiaryGuidePayload(example: later, note: "Any length counts."))))
        #expect(sheet.example == nil)
        #expect(sheet.note == "Any length counts.")
    }

    @Test("A missing body weight is said once, not in the progress and again in the note")
    func missingBodyWeightSaidOnce() throws {
        let words = "Add your body weight in Settings to count this"
        // A strength standard can have more to say after it.
        for progress in [words, "\(words). 1 set on other equipment doesn't count: this standard needs a barbell."] {
            let sheet = try #require(DiariesPresentation.sheet(Self.task(
                id: "t9", progress: DiaryProgressPayload(fraction: 0, text: progress),
                guide: DiaryGuidePayload(example: nil, note: words))))
            #expect(sheet.progressText == progress)
            #expect(sheet.note == nil)
        }
    }

    // MARK: - Evidence vs progress vs struck

    @Test("A done task shows its date and evidence; an open task with progress shows its fraction")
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
        #expect(openRow.swipeAction == .none)
        #expect(openRow.struckNote == nil)
    }

    @Test("An unticked task shows one concise restore hint")
    func struckTaskShowsNote() {
        let row = DiariesPresentation.taskRow(Self.task(
            id: "t3", detail: "Against your body mass on the day of the set.",
            strike: DiaryStrikePayload(evidence: "Bench Press (Barbell), 80 kg × 5",
                                      struckAt: Date(timeIntervalSince1970: 1_756_857_600))
        ))
        #expect(!row.isDone)
        #expect(row.evidenceLine == nil)
        #expect(row.swipeAction == .restore)
        #expect(row.struckNote == "Unticked · Swipe right to restore")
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

    // MARK: - Achievement points

    @Test("The rank, the points and the way to the next rank read together, over a bar with a part for each rank")
    func achievementScore() throws {
        let ranks = AchievementScore.ranks
        #expect(DiariesPresentation.score(Self.book([])) == nil)

        func row(_ points: Int, reached: Int = 0) throws -> AchievementScoreRow {
            try #require(DiariesPresentation.score(Self.book([]).scoring(AchievementScore.payload(points: points, reached: reached))))
        }
        let none = try row(ranks[0].points - 10)
        #expect(none.rankText == DiaryCopy.noRank && none.fills.dropFirst() == [0, 0, 0, 0, 0])
        #expect(none.nextText == "10 to \(ranks[0].name)" && none.fills[0] > 0.8 && none.fills[0] < 1)

        let climbing = try row(1_135)
        #expect(climbing.rankText == ranks[2].name && climbing.pointsText == "1,135 points")
        #expect(climbing.nextText == "\(ranks[3].points - 1_135) to \(ranks[3].name)")
        #expect(climbing.fills.prefix(3) == [1, 1, 1] && climbing.fills[3] > 0.8 && climbing.fills[3] < 1)

        // The score has fallen out of its third rank, and the rank with it.
        let fallen = try row(ranks[2].points - 10, reached: 3)
        #expect(fallen.rankText == "Back to \(ranks[1].name)" && fallen.nextText == "10 to \(ranks[2].name)")
        #expect(fallen.fills.prefix(2) == [1, 1] && fallen.fills[2] < 1)
        #expect(try row(0, reached: 1).rankText == DiaryCopy.backToNoRank)
        #expect(try row(9_999).nextText == DiaryCopy.highestRank)
    }
}
