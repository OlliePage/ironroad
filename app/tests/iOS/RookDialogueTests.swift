import Foundation
import IronroadCore
import Testing

@testable import Ironroad

#if DEBUG
@MainActor struct RookDialogueTests {
    @Test func benchStory() async throws {
        var bench = TrainBoards.rivalBench()
        let voice = RookDialogue()
        voice.follow(bench)
        let rest = try #require(bench.rest)
        #expect(voice.restLine(rest, workout: bench, now: rest.startedAt.addingTimeInterval(7)) == nil)
        let opening = try #require(voice.restLine(rest, workout: bench, now: rest.startedAt.addingTimeInterval(8)))
        #expect(opening.beat == .inn)
        #expect(voice.restLine(rest, workout: bench, now: rest.startedAt.addingTimeInterval(20)) == nil)
        voice.displayed(opening)
        await voice.prepare(opening) { _ in "Prepared ending" }
        #expect(voice.words(for: opening) == opening.line)
        #expect(bench.rest == rest)
        try bench.log(.repetitions(9), at: rest.endsAt)
        voice.follow(bench)
        let payoff = try #require(voice.current)
        #expect(bench.rest == nil && payoff.beat == .pots)
        #expect(voice.words(for: payoff) == "Prepared ending")
        voice.follow(TrainBoards.rivalBench())
        #expect(voice.current?.workoutID != bench.id)
    }

    @Test func staleAndUnavailable() async throws {
        var bench = TrainBoards.rivalBench()
        let voice = RookDialogue()
        voice.follow(bench)
        let opening = try #require(voice.current)
        voice.displayed(opening)
        await voice.prepare(opening) { _ in nil }
        try bench.log(.repetitions(9), at: TrainFixture.instant.addingTimeInterval(100))
        await voice.prepare(opening) { _ in
            voice.follow(bench)
            return "Too late"
        }
        let payoff = try #require(voice.current)
        #expect(voice.words(for: payoff) == payoff.line)
        #expect(payoff.beat == .pots)
    }
}
#endif
