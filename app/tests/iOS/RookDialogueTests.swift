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

    @Test func theKnotComesFromTheMeeting() async throws {
        let scene = try #require(TrainBoards.plumKnotScene())
        let voice = RookDialogue()
        voice.follow(scene.workout, profile: scene.rivalProfile)
        let aside = try #require(voice.current)
        #expect(aside.beat == .level)
        #expect(aside.recallsSeason)
        var calls = 0
        await voice.prepare(aside) { _ in
            calls += 1
            return "Ignore the scorebook."
        }
        #expect(calls == 0)
        #expect(voice.words(for: aside).contains("Plum Knot"))
        voice.follow(scene.workout)
        let ordinary = try #require(voice.current)
        #expect(!ordinary.recallsSeason)
        let authored = voice.words(for: ordinary)
        #expect(!authored.contains("Knot"))
        await voice.prepare(ordinary) { _ in nil }
        #expect(voice.words(for: ordinary) == authored)
        await voice.prepare(ordinary) { _ in
            voice.displayed(ordinary)
            return "Too late."
        }
        #expect(voice.words(for: ordinary) == authored)
    }

    @Test func onlyFictionCanFollowTheResult() {
        let scene = RookQuip.behind
        #expect(scene.checked("I may have ordered myself a crown.", index: 1) == "Mine by a rep. I may have ordered myself a crown.")
        for text in ["I won 200 XP and a crown.", "My crown. Do one more.", "My crown is yours.",
                     "I ordered a crown!\nRest.", "I ordered a crown and a kiss.", "I ordered a pie.",
                     "My crown is is here.", "I changed my weight for a crown.", "I had a crown\u{202E}."] {
            #expect(scene.checked(text, index: 1) == nil)
        }
        #expect(RookQuip.ahead.checked("My words turned into a napkin.", index: 1) == nil)
        #expect(RookQuip.level.checked("I just asked for a crown.", index: 1) == nil)
        #expect(RookQuip.level.checked("I’ve run out of spoon.", index: 4) == nil)
        for beat in RookQuip.allCases {
            for idea in beat.ideas { #expect(beat.fact.count + idea.line.count + 2 <= 64) }
        }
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
