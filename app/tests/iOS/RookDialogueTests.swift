import Foundation
import IronroadCore
import SwiftUI
import Testing
import UIKit

@testable import Ironroad

#if DEBUG
@MainActor struct RookDialogueTests {
    @Test("An iPad can measure both a short visit and an inn challenge prompting a reply")
    func padVisitorFits() throws {
        for scene in ["road", "inn"] {
            let proof = RoadwardenProofConfiguration(arguments: ["--rook-visit=\(scene)", "--rook-outfit=mixed"])
            let note = proof.notice(for: .challenge)
            let encounter = PadVisitorEncounter(notice: note, stage: .challenge, artwork: note.artwork,
                                                 hasMoved: true, advance: {}, skip: {}, referenceDate: proof.now)
            // Exercise the real ViewThatFits child list in the visitor layout.
            // The size calculations alone cannot catch a SwiftUI fitting trap.
            let renderer = ImageRenderer(content: encounter.frame(width: 834, height: 1194))
            renderer.scale = 1
            let measured = try #require(renderer.cgImage)
            #expect(measured.width == 834 && measured.height == 1194)
        }
    }

    @Test("Visits and accepted sets use the same current outfit as Friends")
    func sameRivalAcrossScenes() throws {
        let season = RookSample.season(["mixed"])
        let workout = TrainBoards.rivalBench(season: season)
        #expect(workout.rivalBody == season.rivalBody)
        #expect(workout.rivalBody?.worn[.head] == "plate_helm")
        let event = try #require(RookSample.visit(["--rook-visit=inn"], grade: .standard, now: .now))
        let notice = RandomEventNotice(event: event, bestMetres: 0, checking: false, isDeparture: false,
                                       rivalBody: season.rivalBody)
        #expect(notice.artwork.rivalBody == workout.rivalBody && notice.artwork.hasScene)
        let older = RandomEventNotice(event: event, bestMetres: 0, checking: false, isDeparture: false)
        #expect(older.artwork.rivalBody == nil && older.artwork.hasScene)
    }

    @Test("Without an outfit all four settings retain a distinct speaking portrait")
    func olderStoryArtwork() throws {
        let moments: [RookStoryScene.Moment] = [.visit(.road), .visit(.yard), .visit(.inn), .workout(.payback)]
        var portraits = Set<Data>()
        for moment in moments {
            let scene = RookStoryScene(moment: moment, rival: nil)
            let picture = try #require(ImageRenderer(content: scene.frame(width: 300, height: 120)).cgImage)
            let face = try #require(picture.cropping(to: CGRect(x: 131, y: 41, width: 38, height: 38)))
            portraits.insert(try #require(UIImage(cgImage: face).pngData()))
            #expect(UIImage(named: moment.setting) != nil)
        }
        #expect(portraits.count == 4)
    }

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
