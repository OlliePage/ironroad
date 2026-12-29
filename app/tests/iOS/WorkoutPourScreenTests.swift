import Foundation
import IronroadCore
import SwiftUI
import Testing
import UIKit

@testable import Ironroad

/// The pour of a saved workout: when it plays, and that it plays once.
@Suite("The pour of a workout into its skills")
@MainActor
struct WorkoutPourScreenTests {
    private struct Gone: Error {}
    private static let six = Date(timeIntervalSince1970: 1_798_394_400)

    private func summary(hasDistance: Bool = false, lastXP: Double = 11_571) -> WorkoutFinishSummary {
        WorkoutFinishSummary(workoutID: "ironroad-push-a", title: "Push A", minutes: 52, sets: 16, lastXP: lastXP, setsBeaten: 0,
                             skills: [.chest, .triceps, .shoulders], hasDistance: hasDistance)
    }

    @Test("Its clock is the time it began, so an app that was away comes back to the end")
    func theClockIsAStoredTime() {
        var now = Self.six
        let model = WorkoutPourModel(outcome: TrainLogBoards.pushAResult(hasChest: true), summary: summary(), pours: true, now: { now })
        #expect(model.elapsed(at: now) == 0)
        model.start()
        now += 3
        model.start()
        #expect(model.elapsed(at: Self.six + 2) == 2)
        #expect(model.plan.frame(at: model.elapsed(at: Self.six + 300)).isFinished)
        model.finishNow()
        #expect(model.plan.frame(at: model.elapsed(at: Self.six + 1)).isFinished)
    }

    @Test("One already opened elsewhere stands finished, with no banner to celebrate")
    func seenElsewhereOpensFinished() throws {
        let result = TrainLogBoards.pushAResult(hasChest: true)
        let seen = WorkoutPourModel(outcome: result, summary: summary(), pours: false)
        #expect(seen.plan.frame(at: seen.elapsed(at: Self.six)).isFinished)
        let chest = try #require(seen.plan.levelUps.first)
        #expect(!seen.celebrates(chest))
        // Each banner is felt once, though the page is drawn again, and none after a tap to the end.
        let pouring = WorkoutPourModel(outcome: result, summary: summary(), pours: true)
        #expect([pouring.celebrates(chest), pouring.celebrates(chest)] == [true, false])
        pouring.finishNow()
        #expect(!pouring.celebrates(pouring.plan.levelUps[1]))
    }

    @Test("A won pet has its banner after the last level, and is felt once")
    func aWonPet() throws {
        let result = TrainLogBoards.pushAResult(hasChest: true, pets: [.chest])
        let model = WorkoutPourModel(outcome: result, summary: summary(), pours: true)
        let times = Array(stride(from: 0.0, to: 60, by: 0.1))
        let last = times.last { model.plan.frame(at: $0).banner != nil }
        let pet = times.first { model.plan.frame(at: $0).pet == .chest }
        #expect(try #require(last) < #require(pet))
        #expect([model.celebratesPets(), model.celebratesPets()] == [true, false])
        // A tap to the end passes the banner over, and the page still gives its feel.
        let tapped = WorkoutPourModel(outcome: result, summary: summary(), pours: true)
        tapped.finishNow()
        #expect(tapped.celebratesPets())
        // One that was opened elsewhere has been felt.
        #expect(!WorkoutPourModel(outcome: result, summary: summary(), pours: false).celebratesPets())
        #expect(!WorkoutPourModel(outcome: TrainLogBoards.pushAResult(hasChest: true), summary: summary(), pours: true).celebratesPets())
    }

    /// An iPhone's page is 402 wide, with 12 at each side of the banner.
    @Test("The banner of a won pet says each of its two sentences on one line, whichever pet it is")
    func petBannerOnOneLine() throws {
        let face = try #require(IronroadStyle.runeScapeFontName)
        func font(_ size: CGFloat) throws -> UIFont { try #require(UIFont(name: face, size: size)) }
        func width(_ words: String, _ font: UIFont) -> CGFloat { (words as NSString).size(withAttributes: [.font: font]).width }
        let room = PourBanner.room(in: 402 - 24, isPad: false), title = try font(PourBanner.titleSize(isPad: false))
        for pet in Skill.allCases {
            #expect(width(PetWinPresentation.title(pet), title) <= room, "\(pet)")
        }
        #expect(width(PetWinPresentation.note(pets: 1), try font(PourBanner.wordsSize(isPad: false))) <= room)
    }

    /// A workout of nothing but a row is paid under an id of the row's own.
    @Test("A workout with no XP of its own still names the pet it won")
    func onlyAPet() {
        func model(_ pets: [Skill]) -> WorkoutPourModel {
            WorkoutPourModel(outcome: TrainLogBoards.result("Evening row", hasChest: false, [], carried: nil, pets: pets), summary: nil, pours: true)
        }
        #expect(model([]).isOver)
        let won = model([.endurance])
        #expect(!won.isOver && won.plan.frame(at: 1).pet == .endurance)
    }

    @Test("Without the workout's own page only its best is missing")
    func aFailedDetailCostsOnlyItsTile() async {
        let model = WorkoutPourModel(outcome: TrainLogBoards.pushAResult(hasChest: true), summary: summary(), pours: true)
        await model.play { throw Gone() }
        #expect(model.detail == nil && model.startedAt != nil)
        #expect(model.tiles == [.kinetics(3)])
        await model.load { TrainLogBoards.pushA }
        #expect(model.tiles == [.record(name: "Bench Press", kind: .oneRepMax, figure: 104, weightKilograms: 80), .kinetics(3)])
        #expect(model.caption == "XP, 879 more than last time")
        let result = TrainLogBoards.pushAResult(hasChest: true)
        #expect(WorkoutPourModel(outcome: result, summary: summary(lastXP: 13_021), pours: false).caption == "XP, 571 less than last time")
        #expect(WorkoutPourModel(outcome: result, summary: summary(lastXP: 12_450), pours: false).caption == "XP, the same as last time")
    }

    @Test("Eight sets that fell short, of the longest name there is, run down beside the chest and lose nothing")
    func aLongListRunsDown() throws {
        func set(_ kilograms: Double, _ repetitions: Int) -> LoggedSet { LoggedSet(kind: "normal", weightKilograms: kilograms, repetitions: repetitions) }
        func size(_ sets: Int, width: CGFloat) -> CGSize {
            let name = "Single Leg Standing Calf Raise (Dumbbell)"
            let group = FinishRecordGroup(id: 0, name: name, worse: (0..<sets).map {
                .init(exerciseIndex: 0, title: name, number: $0 + 1, kind: .weighted, now: set(102.5, 12), last: set(107.5, 12))
            }, leftOut: .init(templateID: "calf", title: name, done: sets, planned: sets + 2))
            return UIHostingController(rootView: FinishRecordList(groups: [group], sizes: .phone))
                .sizeThatFits(in: CGSize(width: width, height: 10_000))
        }
        // 233 points are left of an iPhone's page beside the chest. In half of that each pair of figures has a line of its own.
        let one = size(1, width: 233), eight = size(8, width: 233), narrow = size(8, width: 150)
        #expect(eight.width <= 233 && narrow.width <= 150)
        #expect(eight.height >= one.height + 7 * 14 && narrow.height > eight.height + 7 * 14)
    }

    @Test("A run inside the workout is read first, and is in the total only at the end")
    func aRunIsPaidByItself() async {
        let model = WorkoutPourModel(outcome: TrainLogBoards.fullBodyResult, summary: summary(hasDistance: true), pours: true)
        await model.play {
            #expect(model.startedAt == nil)
            return TrainLogBoards.fullBody
        }
        #expect(model.startedAt != nil && model.caption == "XP")
        #expect(XPFormat.whole(model.plan.frame(at: 0).total) == "19,064")
        #expect(XPFormat.whole(model.plan.frame(at: 60).total) == "25,135")
    }

    @Test("A result opened later pours only where it was logged here and has not poured yet")
    func theCoverPoursOnlyWhatIsOwed() async throws {
        let forged = try Kinetics.forge(xp: 497.562, bankedUnits: 0), finalized = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 60).rounded())
        for (workoutID, pours) in [("ironroad-11111111-1111-4111-8111-111111111111", true), ("workout-1", false)] {
            let result = try phoneOutcomeFixture(finalizedAt: finalized, kinetics: forged, workoutID: workoutID)
            let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([result], unseenCount: 1), outcomes: [result.id: result])
            let inbox = PhoneOutcomeInbox(clientProvider: { api })
            await inbox.refresh(evaluateLaunchRule: true)
            #expect(inbox.pendingForgeIDs == [result.id])
            #expect((PhoneWorkoutOutcomeScreen.pourOwed(.canonical(result), in: inbox) != nil) == pours)
            inbox.finishForge(result.id, identity: inbox.presentationIdentity)
            #expect(PhoneWorkoutOutcomeScreen.pourOwed(.canonical(result), in: inbox) == nil)
        }
    }
}
