import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("Confirmed common workout loot")
struct OpenedDropCelebrationTests {
    private let common = ["fragment_iron_frame", "fragment_ash_icons", "fragment_moor_palette",
                          "lamp_lesser", "stack_pin_dirk", "whey_shake", "whey_lump"]
    private let noncommon = ["preservation_potion", "bonus_xp_potion", "lamp_standard", "lamp_greater",
                             "lamp_radiant", "plate_flail", "braemar_hammer", "fellrunners_spear", "creatine_salts"]

    private func drop(_ ids: [String], duplicate: Bool = false, quantity: Int = 1,
                      workoutID: String = "workout-1") -> OpenedWorkoutDrop {
        .init(workoutID: workoutID, items: ids.map { .init(itemID: ItemID(rawValue: $0), quantity: quantity) },
              alreadyOpened: duplicate)
    }

    private func reveal(_ ids: [String], duplicate: Bool = false, clue: Bool = false,
                        quantity: Int = 1) throws -> SealedRewardReveal {
        var result = try #require(SealedRewardReveal(reward: .sealed(dropID: "workout-1", clueCasket: clue)))
        let began = result.beginOpening()
        #expect(began)
        result.finish(.init(workoutID: "workout-1",
                            items: ids.map { .init(itemID: $0, quantity: quantity) },
                            opened: true, duplicate: duplicate))
        return result
    }

    @Test func everyExplicitCommonItemAndCommonOnlyBundleUsesSmall() {
        for id in common {
            #expect(ItemCatalog.item(ItemID(rawValue: id)) != nil)
            #expect(OpenedDropCelebration.size(for: drop([id]), casket: .loot) == .small)
        }
        #expect(OpenedDropCelebration.size(for: drop(common, quantity: 7), casket: .loot) == .small)
    }

    @Test func noncommonAndEveryMixedPairUseCasketRegardlessOfOrder() {
        for other in noncommon {
            #expect(OpenedDropCelebration.size(for: drop([other]), casket: .loot) == .medium)
            for id in common {
                #expect(OpenedDropCelebration.size(for: drop([id, other]), casket: .loot) == .medium)
                #expect(OpenedDropCelebration.size(for: drop([other, id]), casket: .loot) == .medium)
            }
        }
    }

    @Test func unknownAndHistoricalIDsRetainCasketWithoutGuessingFromTheirNames() {
        for id in ["unknown", "fragment_new_unclassified", "lamp_future", "wood_axe", "ironbound_barbell"] {
            #expect(OpenedDropCelebration.size(for: drop([id]), casket: .loot) == .medium)
            #expect(OpenedDropCelebration.size(for: drop(["lamp_lesser", id]), casket: .loot) == .medium)
        }
    }

    @Test func clueOverrideAndInvalidEvidenceNeverQualifyAsCommon() {
        #expect(OpenedDropCelebration.size(for: drop(common), casket: .clue) == .medium)
        #expect(OpenedDropCelebration.size(for: drop([]), casket: .loot) == .medium)
        for quantity in [0, -1] {
            #expect(OpenedDropCelebration.size(for: drop(common, quantity: quantity), casket: .loot) == .medium)
        }
        #expect(OpenedDropCelebration.size(for: drop(common, workoutID: ""), casket: .loot) == .medium)
    }

    @Test func onlyFreshValidatedOpenCanCreateAStableNoticeAndSizedFeedback() throws {
        let opened = try reveal(["lamp_lesser"])
        let notice = try #require(SmallCelebrationNotice.commonDrop(reveal: opened, configurationVersion: 4))
        #expect(notice.id == "common-drop:workout-1")
        #expect(notice.configurationVersion == 4)
        #expect(notice.text == "Found: Lesser Lamp")
        #expect(notice.icon == .asset(try #require(ItemCatalog.item("lamp_lesser")).assetName))
        #expect(OpenedDropCelebration.event(for: opened)?.kind == .commonDrop)
        #expect(OpenedDropCelebration.event(for: opened)?.size == .small)
        let multiple = try reveal(common)
        #expect(SmallCelebrationNotice.commonDrop(reveal: multiple, configurationVersion: 4)?.text
                == "Loot added to your inventory.")
        let quantity = try reveal(["lamp_lesser"], quantity: 3)
        #expect(SmallCelebrationNotice.commonDrop(reveal: quantity, configurationVersion: 4)?.text
                == "Loot added to your inventory.")
    }

    @Test func duplicateEmptyFailedSealedAndOpeningNeverCelebrate() throws {
        var sealed = try #require(SealedRewardReveal(reward: .sealed(dropID: "workout-1")))
        var states = [sealed, try reveal(common, duplicate: true), try reveal([])]
        let began = sealed.beginOpening()
        #expect(began); states.append(sealed)
        sealed.fail(message: "Try again"); states.append(sealed)
        for state in states {
            #expect(SmallCelebrationNotice.commonDrop(reveal: state, configurationVersion: 4) == nil)
            #expect(OpenedDropCelebration.event(for: state) == nil)
        }
        let clue = try reveal(common, clue: true)
        #expect(SmallCelebrationNotice.commonDrop(reveal: clue, configurationVersion: 4) == nil)
        #expect(OpenedDropCelebration.event(for: clue)?.size == .medium)
        #expect(OpenedDropCelebration.event(for: try reveal(["unknown"]))?.size == .medium)
    }

    @Test func malformedWrongWorkoutAndUnsolicitedResponsesDoNotQualify() throws {
        var wrong = try #require(SealedRewardReveal(reward: .sealed(dropID: "workout-1")))
        let began = wrong.beginOpening()
        #expect(began)
        wrong.finish(.init(workoutID: "another", items: [.init(itemID: "lamp_lesser", quantity: 1)],
                           opened: true, duplicate: false))
        let invalid = try reveal(common, quantity: 0)
        var unsolicited = try #require(SealedRewardReveal(reward: .sealed(dropID: "workout-1")))
        unsolicited.finish(.init(workoutID: "workout-1", items: [.init(itemID: "lamp_lesser", quantity: 1)],
                                 opened: true, duplicate: false))
        for state in [wrong, invalid, unsolicited] {
            #expect(SmallCelebrationNotice.commonDrop(reveal: state, configurationVersion: 4) == nil)
            #expect(OpenedDropCelebration.event(for: state) == nil)
        }
    }

    @Test func noticeLifetimeDeduplicatesAndDoesNotConsumeAnotherAccountsEvent() throws {
        let fresh = try reveal(common)
        let notice = try #require(SmallCelebrationNotice.commonDrop(reveal: fresh, configurationVersion: 4))
        var presentation = SmallCelebrationPresentation()
        let wrongAccount = presentation.present(notice, configurationVersion: 5, isActive: true)
        let inactive = presentation.present(notice, configurationVersion: 4, isActive: false)
        let first = presentation.present(notice, configurationVersion: 4, isActive: true)
        #expect(!wrongAccount)
        #expect(!inactive)
        #expect(first)
        presentation.suspend()
        #expect(presentation.current == nil)
        let replay = presentation.present(notice, configurationVersion: 4, isActive: true)
        #expect(!replay)
        presentation.reset()
        let otherAccount = try #require(SmallCelebrationNotice.commonDrop(reveal: fresh, configurationVersion: 5))
        let second = presentation.present(otherAccount, configurationVersion: 5, isActive: true)
        #expect(second)
        presentation.dismiss(id: "unrelated")
        #expect(presentation.current == otherAccount)
        presentation.dismiss(id: otherAccount.id)
        #expect(presentation.current == nil)
    }
}
