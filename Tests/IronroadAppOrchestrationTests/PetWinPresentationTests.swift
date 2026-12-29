import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("The words for a won pet")
struct PetWinPresentationTests {
    @Test("A pet is named as the Pets page names it")
    func namedAsOnItsCard() throws {
        let collection = try PetCollection(payload: SkillPetsPayload(pets: [], owned: 0), activeSkill: nil)
        for card in collection.cards {
            #expect(PetWinPresentation.title(card.skill) == "\(card.name) found")
        }
        #expect(PetWinPresentation.title(.chest) == "Chest pet found")
        #expect(PetWinPresentation.note(pets: 1) == "It's in your Log, under Collections.")
        #expect(PetWinPresentation.note(pets: 2) == "They're in your Log, under Collections.")
    }

    @Test("Every word is registered and passes the speech rule")
    func wordsAreRegistered() {
        PetWinPresentation.registerDisplayStrings()
        let entries = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "petWin" }.map(\.text)
        #expect(entries.count == Skill.allCases.count + 2)
        for text in entries { #expect(DisplayCopyPolicy.violations(in: text).isEmpty, "\(text)") }
    }
}
