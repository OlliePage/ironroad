import Foundation
import Testing

@testable import IronroadCore

@Suite("Diary payloads and book")
struct DiaryBookTests {

    private static let now = Date(timeIntervalSince1970: 1_790_000_000)

    private func outing(
        id: String = "2f1c5c4e-1b1e-4f55-9a55-0d3c3b2d1a10",
        start: TimeInterval = -1_800,
        end: TimeInterval = 0,
        duration: Double = 1_800,
        metres: Double? = 5_000,
        ascent: Double? = 20
    ) -> DiaryOutingPayload {
        DiaryOutingPayload(id: id, kind: .running, startedAt: Self.now.addingTimeInterval(start),
                           endedAt: Self.now.addingTimeInterval(end), durationSeconds: duration,
                           distanceMetres: metres, ascentMetres: ascent)
    }

    // MARK: - Payloads

    @Test("The book, and a content-publish receipt, survive the API's JSON coding unchanged")
    func roundTrip() throws {
        let payload = DiarySamples.review(now: Self.now)
        let decoded = try APIJSONCoding.decode(DiariesPayload.self, from: APIJSONCoding.encode(payload))
        #expect(decoded == payload)

        let submission = DiaryOutingSubmission(outings: [outing()])
        #expect(try APIJSONCoding.decode(DiaryOutingSubmission.self, from: APIJSONCoding.encode(submission)) == submission)

        let receipt = ContentPublishReceipt(version: 3, diaries: 7, tasks: 127, added: ["a.easy.x"], changed: [],
                                            removed: ["old.easy.y"])
        #expect(try APIJSONCoding.decode(ContentPublishReceipt.self, from: APIJSONCoding.encode(receipt)) == receipt)
    }

    @Test("An outing summary is refused for each kind of bad value, with its reason")
    func outingValidation() {
        #expect(outing().validate(now: Self.now) == nil)
        #expect(outing(id: "not-a-uuid").validate(now: Self.now) == "invalid_id")
        #expect(outing(id: "2F1C5C4E-1B1E-4F55-9A55-0D3C3B2D1A10").validate(now: Self.now) == "invalid_id")
        #expect(outing(start: 10, end: 0).validate(now: Self.now) == "invalid_dates")
        #expect(outing(start: 300, end: 400, duration: 100).validate(now: Self.now) == "invalid_dates")
        #expect(outing(duration: 0).validate(now: Self.now) == "invalid_duration")
        #expect(outing(duration: 3_600).validate(now: Self.now) == "invalid_duration")
        #expect(outing(metres: -1).validate(now: Self.now) == "invalid_distance")
        #expect(outing(metres: .infinity).validate(now: Self.now) == "invalid_distance")
        #expect(outing(ascent: 25_000).validate(now: Self.now) == "invalid_ascent")
        #expect(outing(metres: nil, ascent: nil).validate(now: Self.now) == nil)
    }

    @Test("A span longer than the maximum outing length is refused, whatever the submitted duration")
    func outingSpanValidation() {
        // F1: `endedAt − startedAt` beyond `maximumOutingSeconds` is
        // `invalid_dates` even when the submitted `durationSeconds` field is
        // itself plausible.
        let tooLong = outing(start: -172_801, end: 0, duration: 3_600)
        #expect(tooLong.validate(now: Self.now) == "invalid_dates")
        let atTheLimit = outing(start: -172_800, end: 0, duration: 172_800)
        #expect(atTheLimit.validate(now: Self.now) == nil)
    }

    // MARK: - Hand-built catalogues (the plan's Global Constraints: no test
    // here names a real content-file task id or asserts what the built-in
    // list produces).

    /// One diary ("a"), one easy tier of `easyTaskCount` `log_lift` tasks
    /// sharing a single movement — enough structure for `DiaryBook.payload`
    /// to build a real `DiaryPayload`/`DiaryTierPayload` from, with no
    /// evidence needed since these tests hand-build their own standings.
    private static func catalogue(easyTaskCount: Int = 1, rewardQuantity: Int = 1) throws -> DiaryCatalogue {
        let tasks = (0..<easyTaskCount).map { index in
            DiaryTaskRow(id: "a.easy.t\(index)", diaryID: "a", tier: "easy", position: index,
                        text: "Log a working set of the press.", checkKind: "log_lift", movement: "press")
        }
        let document = ContentDocument(
            diaries: [DiaryRow(id: "a", position: 1, name: "Alpha", motto: "Keep moving forward.", icon: "road")],
            movements: [MovementRow(id: "press", types: "weight_reps", allOf: "press")],
            tasks: tasks,
            rewards: [DiaryRewardRow(diaryID: "a", tier: "easy", itemID: "test-item", quantity: rewardQuantity)])
        return try DiaryCatalogue(document: document, knownItemIDs: ["test-item"])
    }

    /// Two diaries whose tasks the sample's own hard-coded workouts and
    /// outings tick directly (`DiarySamples.review`'s bench/squat lifts, and
    /// its unique walking/rowing/stretching outings), built to exercise a
    /// claimed tier, a claimable tier, a strikable task outside both, and a
    /// task that never completes (for `progress`).
    private static func reviewCatalogue() throws -> DiaryCatalogue {
        let document = ContentDocument(
            diaries: [
                DiaryRow(id: "iron", position: 1, name: "Iron", motto: "Keep moving forward.", icon: "barbell"),
                DiaryRow(id: "flow", position: 2, name: "Flow", motto: "Keep moving forward.", icon: "lotus")
            ],
            movements: [
                MovementRow(id: "bench", types: "weight_reps", allOf: "bench press|barbell",
                           noneOf: "incline|decline|close grip", primaryMuscles: "chest"),
                MovementRow(id: "squat", types: "weight_reps", allOf: "squat|barbell",
                           noneOf: "front|box|pause|hack|split|bulgarian|goblet|zercher|overhead|belt",
                           primaryMuscles: "quadriceps")
            ],
            tasks: [
                DiaryTaskRow(id: "iron.easy.bench", diaryID: "iron", tier: "easy", position: 1,
                            text: "Log a working set of the bench press.", checkKind: "log_lift", movement: "bench"),
                DiaryTaskRow(id: "iron.medium.squat", diaryID: "iron", tier: "medium", position: 1,
                            text: "Log a working set of the squat.", checkKind: "log_lift", movement: "squat"),
                DiaryTaskRow(id: "iron.hard.walk", diaryID: "iron", tier: "hard", position: 1,
                            text: "Log a walk.", checkKind: "log_activity", activities: "walking"),
                DiaryTaskRow(id: "iron.elite.run", diaryID: "iron", tier: "elite", position: 1,
                            text: "Cover 50 km in one run.", checkKind: "activity_distance", activities: "running",
                            metres: 50_000),
                DiaryTaskRow(id: "flow.easy.row", diaryID: "flow", tier: "easy", position: 1,
                            text: "Log a row.", checkKind: "log_activity", activities: "rowing"),
                DiaryTaskRow(id: "flow.medium.stretch", diaryID: "flow", tier: "medium", position: 1,
                            text: "Log some stretching.", checkKind: "log_activity", activities: "stretching")
            ],
            rewards: [DiaryRewardRow(diaryID: "iron", tier: "easy", itemID: "sample-item", quantity: 1)])
        return try DiaryCatalogue(document: document, knownItemIDs: ["sample-item"])
    }

    /// `linkedRefs` defaults to just `ref` itself — no known duplicate — so
    /// every existing call site that does not care about the duplicate
    /// cluster keeps working unchanged; a test of that cluster passes its
    /// own set explicitly.
    private func ticked(_ taskID: String, at date: Date, ref: String = "r", summary: String = "s",
                        linkedRefs: Set<String>? = nil) -> DiaryStanding {
        DiaryStanding(taskID: taskID,
                     completion: DiaryCompletion(occurredAt: date, evidenceRef: ref, summary: summary,
                                                 linkedRefs: linkedRefs ?? [ref]),
                     progress: nil)
    }

    private func unticked(_ taskID: String, progress: DiaryProgress? = nil) -> DiaryStanding {
        DiaryStanding(taskID: taskID, completion: nil, progress: progress)
    }

    // MARK: - noticeUpdates

    @Test("noticeUpdates makes one entry for newly-ticked evidence, and none once it is already announced")
    func noticeUpdatesForNewEvidence() {
        let standing = ticked("a.easy.t0", at: Self.now, ref: "ref-1")
        let first = DiaryBook.noticeUpdates(standings: [standing], states: [], at: Self.now)
        #expect(first == [DiaryBook.NoticeState(taskID: "a.easy.t0", evidenceRef: "ref-1", linkedRefs: ["ref-1"],
                                                noticedAt: Self.now, seenAt: nil)])

        let again = DiaryBook.noticeUpdates(standings: [standing], states: first, at: Self.now.addingTimeInterval(60))
        #expect(again.isEmpty)
    }

    @Test("A task that unticks and re-ticks with new evidence earns a fresh notice; unticking alone touches nothing")
    func noticeUpdatesAfterUntickAndRetick() {
        let taskID = "a.easy.t0"
        let firstStates = DiaryBook.noticeUpdates(standings: [ticked(taskID, at: Self.now, ref: "ref-1")], states: [], at: Self.now)

        let untickedAt = Self.now.addingTimeInterval(60)
        let afterUntick = DiaryBook.noticeUpdates(standings: [unticked(taskID)], states: firstStates, at: untickedAt)
        #expect(afterUntick.isEmpty)

        let retickAt = Self.now.addingTimeInterval(120)
        let afterRetick = DiaryBook.noticeUpdates(
            standings: [ticked(taskID, at: retickAt, ref: "ref-2")], states: firstStates, at: retickAt)
        #expect(afterRetick == [DiaryBook.NoticeState(taskID: taskID, evidenceRef: "ref-2", linkedRefs: ["ref-2"],
                                                       noticedAt: retickAt, seenAt: nil)])
    }

    @Test("NoticeState remembers the whole duplicate cluster: a duplicate taking over re-points without a new notice, the originally-announced copy later going away still announces nothing, and a genuinely new activity still announces")
    func noticeStateRemembersTheWholeClusterAcrossACopyGoingAway() {
        let taskID = "a.easy.t0"

        // Copy A ticks first; A and B are the same run's two recordings.
        let announced = DiaryBook.noticeUpdates(
            standings: [ticked(taskID, at: Self.now, ref: "A", linkedRefs: ["A", "B"])], states: [], at: Self.now)
        #expect(announced == [DiaryBook.NoticeState(taskID: taskID, evidenceRef: "A", linkedRefs: ["A", "B"],
                                                     noticedAt: Self.now, seenAt: nil)])

        // B becomes the winning copy of the very same activity: re-pointed,
        // not a new notice — `noticedAt`/`seenAt` carry over from `announced`.
        let repointedAt = Self.now.addingTimeInterval(60)
        let repointed = DiaryBook.noticeUpdates(
            standings: [ticked(taskID, at: repointedAt, ref: "B", linkedRefs: ["A", "B"])],
            states: announced, at: repointedAt)
        #expect(repointed == [DiaryBook.NoticeState(taskID: taskID, evidenceRef: "B", linkedRefs: ["A", "B"],
                                                     noticedAt: Self.now, seenAt: nil)])
        #expect(repointed.first?.noticedAt != repointedAt)   // a re-point, not a fresh announcement

        // A — the copy originally announced — is deleted; only B is left,
        // whose own `linkedRefs` today is just `["B"]`. The state's own
        // remembered cluster still includes "A", so it still overlaps B's,
        // and the state already points at B: no notice.
        let afterADeleted = DiaryBook.noticeUpdates(
            standings: [ticked(taskID, at: repointedAt, ref: "B", linkedRefs: ["B"])],
            states: repointed, at: Self.now.addingTimeInterval(120))
        #expect(afterADeleted.isEmpty)

        // A later, genuinely separate activity (no relation to A or B) still
        // announces fresh, with `noticedAt` equal to the call's own `date`.
        let newActivityAt = Self.now.addingTimeInterval(180)
        let newActivity = DiaryBook.noticeUpdates(
            standings: [ticked(taskID, at: newActivityAt, ref: "C", linkedRefs: ["C"])],
            states: repointed, at: newActivityAt)
        #expect(newActivity == [DiaryBook.NoticeState(taskID: taskID, evidenceRef: "C", linkedRefs: ["C"],
                                                       noticedAt: newActivityAt, seenAt: nil)])
    }

    @Test("A copy folded into the state on a pass that still sees the original is still recognised once that original is later deleted — the union has to happen while both are visible, not after")
    func noticeUpdatesUnionsANewlySeenCopyBeforeTheOriginalIsDeleted() {
        let taskID = "a.easy.t0"

        // A ticks and is announced alone; the judge does not yet know of B.
        let announced = DiaryBook.noticeUpdates(
            standings: [ticked(taskID, at: Self.now, ref: "A", linkedRefs: ["A"])], states: [], at: Self.now)
        #expect(announced == [DiaryBook.NoticeState(taskID: taskID, evidenceRef: "A", linkedRefs: ["A"],
                                                     noticedAt: Self.now, seenAt: nil)])

        // B (a duplicate of A) arrives: still ticked by A, but now aware of
        // B too. `evidenceRef` does not move, but `linkedRefs` must widen to
        // include B now — on this very pass, while A still exists — because
        // once A is gone there is nothing left to recognise B by unless this
        // state already remembers it.
        let foldedInAt = Self.now.addingTimeInterval(60)
        let foldedIn = DiaryBook.noticeUpdates(
            standings: [ticked(taskID, at: Self.now, ref: "A", linkedRefs: ["A", "B"])], states: announced, at: foldedInAt)
        #expect(foldedIn == [DiaryBook.NoticeState(taskID: taskID, evidenceRef: "A", linkedRefs: ["A", "B"],
                                                    noticedAt: Self.now, seenAt: nil)])

        // Applied; A is then deleted and B ticks alone. No entry is dated to
        // this call — nothing is announced, because the state's own
        // `linkedRefs`, widened above, still names B.
        let afterADeletedAt = Self.now.addingTimeInterval(120)
        let afterADeleted = DiaryBook.noticeUpdates(
            standings: [ticked(taskID, at: Self.now, ref: "B", linkedRefs: ["B"])], states: foldedIn, at: afterADeletedAt)
        #expect(afterADeleted.allSatisfy { $0.noticedAt != afterADeletedAt })
    }

    // MARK: - payload: notices

    @Test("A notice acknowledged (seenAt set) does not show, even though the task is still ticked with the same evidence")
    func acknowledgedNoticeIsHidden() throws {
        let catalogue = try Self.catalogue()
        let taskID = catalogue.tasks[0].id
        let state = DiaryBook.NoticeState(taskID: taskID, evidenceRef: "r1", linkedRefs: ["r1"], noticedAt: Self.now, seenAt: Self.now)
        let payload = DiaryBook.payload(catalogue: catalogue, catalogueVersion: 0, standings: [ticked(taskID, at: Self.now, ref: "r1")],
                                        strikes: [], noticeStates: [state], claims: [], evidenceSince: nil)
        #expect(payload.notices.isEmpty)
    }

    @Test("The tier message rides on the notice of the tier's latest completion, once the tier is complete")
    func tierMessageOnLatestCompletion() throws {
        let catalogue = try Self.catalogue(easyTaskCount: 2)
        let earlyID = catalogue.tasks[0].id
        let lateID = catalogue.tasks[1].id
        let early = Self.now.addingTimeInterval(-3_600)
        let standings = [ticked(earlyID, at: early, ref: "r1"), ticked(lateID, at: Self.now, ref: "r2")]
        let states = [
            DiaryBook.NoticeState(taskID: earlyID, evidenceRef: "r1", linkedRefs: ["r1"], noticedAt: early, seenAt: nil),
            DiaryBook.NoticeState(taskID: lateID, evidenceRef: "r2", linkedRefs: ["r2"], noticedAt: Self.now, seenAt: nil)
        ]
        let payload = DiaryBook.payload(catalogue: catalogue, catalogueVersion: 0, standings: standings, strikes: [],
                                        noticeStates: states, claims: [], evidenceSince: nil)
        #expect(payload.notices.map(\.taskID) == [earlyID, lateID])
        #expect(payload.notices.first?.tierMessage == nil)
        #expect(payload.notices.last?.tierMessage != nil)
    }

    @Test("Notices tied on completion date fall back to catalogue order, not array or dictionary iteration order")
    func noticesTieBreakByCatalogueOrderOnEqualDates() throws {
        let catalogue = try Self.catalogue(easyTaskCount: 2)
        let firstID = catalogue.tasks[0].id
        let secondID = catalogue.tasks[1].id
        // Both tick at the exact same instant; only catalogue position (t0
        // before t1) can break the tie.
        let standings = [ticked(secondID, at: Self.now, ref: "r2"), ticked(firstID, at: Self.now, ref: "r1")]
        let states = [
            DiaryBook.NoticeState(taskID: firstID, evidenceRef: "r1", linkedRefs: ["r1"], noticedAt: Self.now, seenAt: nil),
            DiaryBook.NoticeState(taskID: secondID, evidenceRef: "r2", linkedRefs: ["r2"], noticedAt: Self.now, seenAt: nil)
        ]
        let payload = DiaryBook.payload(catalogue: catalogue, catalogueVersion: 0, standings: standings, strikes: [],
                                        noticeStates: states, claims: [], evidenceSince: nil)
        #expect(payload.notices.map(\.taskID) == [firstID, secondID])
    }

    @Test("The live payload echoes a non-zero catalogueVersion, and carries a diary's icon and a reward's own quantity")
    func payloadEchoesVersionIconAndQuantity() throws {
        let catalogue = try Self.catalogue(rewardQuantity: 3)
        let taskID = catalogue.tasks[0].id
        let payload = DiaryBook.payload(catalogue: catalogue, catalogueVersion: 7,
                                        standings: [ticked(taskID, at: Self.now, ref: "r1")], strikes: [],
                                        noticeStates: [], claims: [], evidenceSince: nil)
        #expect(payload.catalogueVersion == 7)
        #expect(payload.diaries.first?.icon == "road")
        let reward = payload.diaries.first?.tiers.first { $0.tier == .easy }?.reward
        #expect(reward?.items.first?.quantity == 3)
    }

    // MARK: - payload: claims and strikes

    @Test("A claimed tier stays claimed, and never claimable again, once one of its tasks unticks")
    func claimSurvivesAnUntick() throws {
        let catalogue = try Self.catalogue(easyTaskCount: 2)
        let firstID = catalogue.tasks[0].id
        let secondID = catalogue.tasks[1].id
        let standings = [ticked(firstID, at: Self.now, ref: "r1"), unticked(secondID)]
        let claim = DiaryBook.StoredClaim(diary: "a", tier: .easy, claimedAt: Self.now.addingTimeInterval(-3_600))
        let payload = DiaryBook.payload(catalogue: catalogue, catalogueVersion: 0, standings: standings, strikes: [],
                                        noticeStates: [], claims: [claim], evidenceSince: nil)
        let tier = payload.diaries.first { $0.id == "a" }?.tiers.first { $0.tier == .easy }
        #expect(tier?.reward.claimedAt == claim.claimedAt)
        #expect(tier?.reward.claimable == false)
        #expect(tier?.completedCount == 1)
        #expect(DiaryBook.tierIsComplete("a", .easy, standings: standings, catalogue: catalogue) == false)
    }

    @Test("A task's strike shows while it is not ticked, and disappears once it ticks again")
    func strikeShowsOnlyWhileUnticked() throws {
        let catalogue = try Self.catalogue()
        let taskID = catalogue.tasks[0].id
        let strike = DiaryBook.Strike(taskID: taskID, evidenceRef: "r1", evidenceSummary: "Struck evidence", struckAt: Self.now)

        let unTickedPayload = DiaryBook.payload(catalogue: catalogue, catalogueVersion: 0, standings: [unticked(taskID)],
                                                strikes: [strike], noticeStates: [], claims: [], evidenceSince: nil)
        let unTickedTask = unTickedPayload.diaries.flatMap(\.tiers).flatMap(\.tasks).first { $0.id == taskID }
        #expect(unTickedTask?.strike == DiaryStrikePayload(evidence: "Struck evidence", struckAt: Self.now))

        let tickedPayload = DiaryBook.payload(catalogue: catalogue, catalogueVersion: 0,
            standings: [ticked(taskID, at: Self.now, ref: "r2")], strikes: [strike], noticeStates: [], claims: [],
            evidenceSince: nil)
        let tickedTask = tickedPayload.diaries.flatMap(\.tiers).flatMap(\.tasks).first { $0.id == taskID }
        #expect(tickedTask?.strike == nil)
    }

    // MARK: - payload: guides

    @Test("An open task carries its guide, a struck one included, and a ticked one carries none")
    func guidesOnOpenTasksOnly() throws {
        let catalogue = try Self.catalogue(easyTaskCount: 3)
        let ids = catalogue.tasks.map(\.id)
        let guides = Dictionary(uniqueKeysWithValues: ids.map { ($0, DiaryGuidePayload(example: nil, note: $0)) })
        let strike = DiaryBook.Strike(taskID: ids[2], evidenceRef: "r1", evidenceSummary: "s", struckAt: Self.now)

        let payload = DiaryBook.payload(
            catalogue: catalogue, catalogueVersion: 0,
            standings: [ticked(ids[0], at: Self.now), unticked(ids[1]), unticked(ids[2])], strikes: [strike],
            noticeStates: [], claims: [], evidenceSince: nil, guides: guides)

        let tasks = payload.diaries.flatMap(\.tiers).flatMap(\.tasks)
        #expect(tasks.map(\.guide) == [nil, guides[ids[1]], guides[ids[2]]])
    }

    @Test("Strike, notice and claim rows for a task, tier or diary the catalogue no longer has are ignored without crashing")
    func orphanRowsIgnored() throws {
        let catalogue = try Self.catalogue()
        let knownTaskID = catalogue.tasks[0].id
        let strike = DiaryBook.Strike(taskID: "ghost.easy.z", evidenceRef: "r", evidenceSummary: "s", struckAt: Self.now)
        let state = DiaryBook.NoticeState(taskID: "ghost.easy.z", evidenceRef: "r", linkedRefs: ["r"], noticedAt: Self.now, seenAt: nil)
        // Two distinct orphan claim shapes: a diary the catalogue does not
        // define at all, and a diary it does define whose named tier simply
        // has no tasks (`a`'s only tier is easy).
        let unknownDiaryClaim = DiaryBook.StoredClaim(diary: "ghost-diary", tier: .easy, claimedAt: Self.now)
        let emptyTierClaim = DiaryBook.StoredClaim(diary: "a", tier: .medium, claimedAt: Self.now)
        let standings = [ticked("ghost.easy.z", at: Self.now, ref: "r"), unticked(knownTaskID)]

        let payload = DiaryBook.payload(catalogue: catalogue, catalogueVersion: 0, standings: standings,
                                        strikes: [strike], noticeStates: [state],
                                        claims: [unknownDiaryClaim, emptyTierClaim], evidenceSince: nil)
        #expect(payload.notices.isEmpty)
        #expect(!payload.diaries.contains { $0.id == "ghost-diary" })
        #expect(payload.diaries.flatMap(\.tiers).flatMap(\.tasks).allSatisfy { $0.id != "ghost.easy.z" })

        // The orphan rows touch nothing about the one real task and tier.
        let knownTask = payload.diaries.flatMap(\.tiers).flatMap(\.tasks).first { $0.id == knownTaskID }
        #expect(knownTask?.strike == nil)
        let knownTier = payload.diaries.first { $0.id == "a" }?.tiers.first { $0.tier == .easy }
        #expect(knownTier?.reward.claimedAt == nil)
    }

    // MARK: - strikeMap, tierIsComplete

    @Test("strikeMap groups strikes by task id")
    func strikeMapGroupsByTask() {
        let strikes = [
            DiaryBook.Strike(taskID: "a", evidenceRef: "1", evidenceSummary: "s", struckAt: Self.now),
            DiaryBook.Strike(taskID: "a", evidenceRef: "2", evidenceSummary: "s", struckAt: Self.now),
            DiaryBook.Strike(taskID: "b", evidenceRef: "3", evidenceSummary: "s", struckAt: Self.now)
        ]
        #expect(DiaryBook.strikeMap(strikes) == ["a": ["1", "2"], "b": ["3"]])
    }

    @Test("tierIsComplete is true only when every task of that tier is ticked now, false for an empty tier")
    func tierIsCompleteFromStandings() throws {
        let catalogue = try Self.catalogue(easyTaskCount: 2)
        let full = [ticked(catalogue.tasks[0].id, at: Self.now, ref: "r1"), ticked(catalogue.tasks[1].id, at: Self.now, ref: "r2")]
        #expect(DiaryBook.tierIsComplete("a", .easy, standings: full, catalogue: catalogue))
        #expect(!DiaryBook.tierIsComplete("a", .easy, standings: Array(full.prefix(1)), catalogue: catalogue))
        #expect(!DiaryBook.tierIsComplete("a", .medium, standings: full, catalogue: catalogue))
    }

    // MARK: - The review sample

    @Test("The review sample, judged against a hand-built catalogue, shows a claimable tier, a claimed tier, progress, a struck task and three notices")
    func reviewSampleShape() throws {
        let catalogue = try Self.reviewCatalogue()
        let payload = DiarySamples.review(now: Self.now, catalogue: catalogue)

        // The sample's diaries and tasks are the catalogue's own, in the
        // catalogue's own order — never a fixed list, which a row Ollie
        // adds in DataGrip would otherwise break (Global Constraints).
        #expect(payload.diaries.map(\.id) == catalogue.diaries.map(\.id))
        #expect(payload.diaries.reduce(0) { $0 + $1.taskCount } == catalogue.tasks.count)

        let tiers = payload.diaries.flatMap(\.tiers)
        let allTasks = tiers.flatMap(\.tasks)
        #expect(tiers.contains { $0.reward.claimable })
        #expect(tiers.contains { $0.reward.claimedAt != nil })
        #expect(allTasks.contains { $0.progress != nil })
        #expect(allTasks.contains { $0.completedAt != nil })
        #expect(allTasks.contains { $0.strike != nil })
        #expect(allTasks.allSatisfy { ($0.guide == nil) == $0.isComplete })
        #expect(payload.notices.count == 3)
    }
}
