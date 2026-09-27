import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

private let found = Date(timeIntervalSince1970: 1_788_000_000)

private func slot(_ skill: Skill, owned: Bool = false, chance: Double = 0) -> SkillPetPayload {
    .init(skill: skill.rawValue, owned: owned, acquiredAt: owned ? found : nil,
          sourceWorkoutID: owned ? "w-\(skill.rawValue)" : nil, cumulativeProbability: chance)
}

private func payload(owned: Set<Skill> = [], chances: [Skill: Double] = [:]) -> SkillPetsPayload {
    .init(pets: Skill.allCases.map { slot($0, owned: owned.contains($0), chance: chances[$0] ?? 0) },
          owned: owned.count)
}

@Suite("Pet collection")
struct PetCollectionTests {

    @Test("Fifteen cards in grid order, whatever order the server sends")
    func gridOrder() throws {
        let shuffled = SkillPetsPayload(pets: payload(owned: [.back]).pets.reversed(), owned: 1)
        let collection = try PetCollection(payload: shuffled, activeSkill: nil)
        #expect(collection.cards.map(\.skill) == Skill.allCases)
        #expect(collection.cards.first { $0.skill == .back }?.owned == true)
        #expect(collection.cards.first { $0.skill == .back }?.acquiredAt == found)
        #expect(collection.ownedSkills == [.back])
        #expect(collection.collectedText == "1 / 15 COLLECTED")
    }

    @Test("A missing slot is not yet found; a skill this build does not know is ignored")
    func missingAndUnknown() throws {
        var pets = payload(owned: [.chest, .calves]).pets.filter { $0.skill != Skill.calves.rawValue }
        pets.append(.init(skill: "neck", owned: true, acquiredAt: found, sourceWorkoutID: "w", cumulativeProbability: 1))
        let collection = try PetCollection(payload: .init(pets: pets, owned: 3), activeSkill: nil)
        #expect(collection.cards.count == Skill.allCases.count)
        #expect(collection.cards.first { $0.skill == .calves }?.owned == false)
        #expect(collection.ownedSkills == [.chest])
        #expect(collection.collectedText == "1 / 15 COLLECTED")
    }

    @Test("Only an owned pet can be active")
    func activeMustBeOwned() throws {
        let owned = try PetCollection(payload: payload(owned: [.glutes]), activeSkill: .glutes)
        #expect(owned.active == .glutes)
        #expect(owned.cards.filter(\.isActive).map(\.skill) == [.glutes])
        let unowned = try PetCollection(payload: payload(owned: [.glutes]), activeSkill: .chest)
        #expect(unowned.active == nil)
        #expect(unowned.cards.allSatisfy { !$0.isActive })
    }

    @Test("Making a pet active replaces the last; stopping clears it; an unowned pet cannot be chosen")
    func choosing() throws {
        let collection = try PetCollection(payload: payload(owned: [.chest, .back]), activeSkill: .chest)
        #expect(collection.choosing(.back) == .back)
        #expect(collection.choosing(.chest) == .chest)
        #expect(collection.choosing(.prayer) == .chest)
    }

    @Test("The chance is rounded down and never claims certainty early", arguments: [
        (0.0, "0% by now"), (0.004, "Under 1% by now"), (0.01, "1% by now"), (0.159, "15% by now"),
        (0.29, "29% by now"), (0.57, "57% by now"), (0.5, "50% by now"), (0.999, "99% by now"),
        (0.9999999, "99% by now"), (1.0, "100% by now"),
    ])
    func chanceText(_ probability: Double, _ expected: String) {
        #expect(PetCollection.chanceText(probability) == expected)
    }

    @Test("Card copy names the pet and its skill, and says what an empty slot means")
    func cardCopy() throws {
        let collection = try PetCollection(payload: payload(owned: [.chest], chances: [.forearms: 0.23]),
                                           activeSkill: .chest)
        let chest = try #require(collection.cards.first { $0.skill == .chest })
        #expect(chest.name == "Chest pet")
        #expect(chest.status == nil)
        #expect(chest.accessibilityLabel(foundOn: "1 September 2026") == "Chest pet, found 1 September 2026, active")
        let forearms = try #require(collection.cards.first { $0.skill == .forearms })
        #expect(forearms.name == "Forearms pet")
        #expect(forearms.status == "23% by now")
        #expect(forearms.accessibilityLabel(foundOn: nil) == "Forearms pet, not found yet, 23% by now")
    }

    @Test("A payload with an impossible chance or a repeated skill is refused", arguments: [
        [slot(.chest, chance: .nan)], [slot(.chest, chance: 1.01)], [slot(.chest, chance: -0.1)],
        [slot(.chest), slot(.chest, owned: true)],
    ])
    func invalidPayload(_ pets: [SkillPetPayload]) {
        #expect(throws: PetCollection.InvalidPayload.self) {
            try PetCollection.validate(.init(pets: pets, owned: 0))
        }
    }

    @Test("A valid payload, including untrained and certain slots, is accepted")
    func validPayload() throws {
        try PetCollection.validate(payload(owned: [.chest], chances: [.chest: 1, .back: 0]))
        try PetCollection.validate(.init(pets: [], owned: 0))
    }
}
