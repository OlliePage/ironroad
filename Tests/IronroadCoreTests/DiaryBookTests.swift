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

    @Test("The book survives the API's JSON coding unchanged")
    func roundTrip() throws {
        let payload = DiarySamples.review(now: Self.now)
        let decoded = try APIJSONCoding.decode(DiariesPayload.self, from: APIJSONCoding.encode(payload))
        #expect(decoded == payload)

        let submission = DiaryOutingSubmission(outings: [outing()])
        #expect(try APIJSONCoding.decode(DiaryOutingSubmission.self, from: APIJSONCoding.encode(submission)) == submission)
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

    // MARK: - The book

    private func standing(_ id: String, done: Bool = false, progress: String? = nil) -> DiaryStanding {
        DiaryStanding(taskID: id,
                      completion: done ? DiaryCompletion(occurredAt: Self.now, evidenceRef: "w", summary: "fresh") : nil,
                      progress: progress.map { DiaryProgress(fraction: 0.5, text: $0) })
    }

    private func stored(_ id: String, daysAgo: Double, seen: Bool = true) -> DiaryBook.StoredCompletion {
        let at = Self.now.addingTimeInterval(-daysAgo * 86_400)
        return DiaryBook.StoredCompletion(taskID: id, completedAt: at, summary: "stored \(id)", seenAt: seen ? at : nil)
    }

    private func tier(_ payload: DiariesPayload, _ diary: DiaryID, _ tier: DiaryTier) -> DiaryTierPayload? {
        payload.diaries.first { $0.id == diary }?.tiers.first { $0.tier == tier }
    }

    @Test("A stored tick stands even when the judge no longer sees it")
    func storedCompletionWins() {
        let payload = DiaryBook.payload(
            standings: [standing("barbell.easy.squat", progress: "gone from the trace")],
            completions: [stored("barbell.easy.squat", daysAgo: 3)],
            claims: [], evidenceSince: nil)
        let task = tier(payload, "barbell", .easy)?.tasks.first { $0.id == "barbell.easy.squat" }
        #expect(task?.completedAt == Self.now.addingTimeInterval(-3 * 86_400))
        #expect(task?.evidence == "stored barbell.easy.squat")
        #expect(task?.progress == nil)
    }

    @Test("A tier can be claimed only when every task is done and nothing has been claimed")
    func claimable() {
        let easy = DiaryCatalogue.builtIn.tasks(in: "road", tier: .easy).map(\.id)
        let partial = DiaryBook.payload(standings: [], completions: easy.dropLast().map { stored($0, daysAgo: 1) },
                                        claims: [], evidenceSince: nil)
        #expect(tier(partial, "road", .easy)?.reward.claimable == false)
        #expect(tier(partial, "road", .easy)?.completedCount == easy.count - 1)

        let complete = DiaryBook.payload(standings: [], completions: easy.map { stored($0, daysAgo: 1) },
                                         claims: [], evidenceSince: nil)
        #expect(tier(complete, "road", .easy)?.reward.claimable == true)
        #expect(tier(complete, "road", .easy)?.isComplete == true)
        #expect(tier(complete, "road", .easy)?.reward.items.map(\.name) == ["Lesser Lamp"])

        let claimedAt = Self.now.addingTimeInterval(-3_600)
        let claimed = DiaryBook.payload(standings: [], completions: easy.map { stored($0, daysAgo: 1) },
                                        claims: [DiaryBook.StoredClaim(diary: "road", tier: .easy, claimedAt: claimedAt)],
                                        evidenceSince: nil)
        #expect(tier(claimed, "road", .easy)?.reward.claimable == false)
        #expect(tier(claimed, "road", .easy)?.reward.claimedAt == claimedAt)
        #expect(DiaryBook.tierIsComplete("road", .easy, completions: Set(easy)))
        #expect(!DiaryBook.tierIsComplete("road", .easy, completions: Set(easy.dropFirst())))
    }

    @Test("Notices list unseen ticks in the order they happened, and the tier's last tick carries its message")
    func notices() {
        let easy = DiaryCatalogue.builtIn.tasks(in: "mobility", tier: .easy).map(\.id)
        let completions = [
            stored(easy[0], daysAgo: 9),
            stored(easy[2], daysAgo: 1, seen: false),
            stored(easy[1], daysAgo: 5, seen: false),
            stored(easy[3], daysAgo: 0.5, seen: false),
            stored("barbell.easy.squat", daysAgo: 2, seen: false)
        ]
        let payload = DiaryBook.payload(standings: [], completions: completions, claims: [], evidenceSince: nil)
        #expect(payload.notices.map(\.taskID) == [easy[1], "barbell.easy.squat", easy[2], easy[3]])
        #expect(payload.notices.last?.tierMessage == "Congratulations! You have completed all of the easy tasks in the Mobility Diary.")
        #expect(payload.notices.dropLast().allSatisfy { $0.tierMessage == nil })
        #expect(payload.notices.first?.message == "Well done! You have completed an easy task in the Mobility Diary.")
        #expect(payload.removingNotices([easy[1]]).notices.count == 3)
    }

    @Test("Completions for tasks no longer in the catalogue are kept out of the book")
    func unknownCompletionsIgnored() {
        let payload = DiaryBook.payload(standings: [], completions: [stored("retired.easy.task", daysAgo: 1, seen: false)],
                                        claims: [], evidenceSince: nil)
        #expect(payload.notices.isEmpty)
        #expect(payload.diaries.flatMap(\.tiers).allSatisfy { $0.completedCount == 0 })
    }

    @Test("The review book is judged by the real rules and shows every state a screen needs")
    func reviewSample() {
        let payload = DiarySamples.review(now: Self.now)
        // The sample's diaries are the catalogue's diaries, in the
        // catalogue's own order — not a fixed list of seven names, which a
        // row Ollie adds in DataGrip would otherwise break (Global
        // Constraints).
        #expect(payload.diaries.map(\.id) == DiaryCatalogue.builtIn.diaries.map(\.id))
        let tiers = payload.diaries.flatMap(\.tiers)
        #expect(tiers.contains { $0.reward.claimable })
        #expect(tiers.contains { $0.reward.claimedAt != nil })
        #expect(tiers.flatMap(\.tasks).contains { $0.progress != nil })
        #expect(tiers.flatMap(\.tasks).contains { $0.completedAt != nil })
        #expect(payload.notices.count == 3)
        #expect(payload.diaries.reduce(0) { $0 + $1.taskCount } == DiaryCatalogue.builtIn.tasks.count)
        let barbellEasy = tier(payload, "barbell", .easy)
        #expect(barbellEasy?.isComplete == true)
        #expect(barbellEasy?.reward.claimedAt != nil)
    }
}
