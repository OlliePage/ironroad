import Foundation
import IronroadCore

/// What the Pets tab shows: fifteen card slots in the fixed grid order, which
/// pets are owned, which one the player has made active, and the copy for
/// each card. Pure, so the rules the phone applies to a `GET /pets` read are
/// tested without SwiftUI.
public struct PetCollection: Sendable, Equatable {
    public struct InvalidPayload: Error, Equatable {}

    public struct Card: Sendable, Equatable, Identifiable {
        public let skill: Skill
        public let owned: Bool
        public let acquiredAt: Date?
        public let cumulativeProbability: Double
        public let isActive: Bool

        public var id: Skill { skill }
        /// No pet has a name of its own yet; see the it-pets plan.
        public var name: String { "\(skill.displayName) pet" }
        /// The line under a slot not yet found. An owned pet needs none.
        public var status: String? { owned ? nil : PetCollection.chanceText(cumulativeProbability) }

        public func accessibilityLabel(foundOn date: String?) -> String {
            guard owned else { return "\(name), not found yet, \(PetCollection.chanceText(cumulativeProbability))" }
            var parts = [name]
            if let date { parts.append("found \(date)") }
            if isActive { parts.append("active") }
            return parts.joined(separator: ", ")
        }
    }

    public let cards: [Card]
    /// The active pet, only while it is owned in this read.
    public let active: Skill?

    public var ownedSkills: Set<Skill> { Set(cards.filter(\.owned).map(\.skill)) }
    public var collectedText: String { "\(ownedSkills.count) / \(cards.count) COLLECTED" }

    /// Rejects what the server never sends and the screen could not draw
    /// honestly: a chance outside 0...1 or one skill listed twice.
    public static func validate(_ payload: SkillPetsPayload) throws {
        guard Set(payload.pets.map(\.skill)).count == payload.pets.count,
              payload.pets.allSatisfy({ $0.cumulativeProbability.isFinite && (0...1).contains($0.cumulativeProbability) })
        else { throw InvalidPayload() }
    }

    /// A skill this build does not know is ignored, and a skill missing from
    /// the read is an empty slot, so an older app still draws all fifteen.
    public init(payload: SkillPetsPayload, activeSkill: Skill?) throws {
        try Self.validate(payload)
        let slots = Dictionary(payload.pets.compactMap { pet in Skill(rawValue: pet.skill).map { ($0, pet) } }) { first, _ in first }
        let owned = Set(slots.filter { $0.value.owned }.keys)
        let active = activeSkill.flatMap { owned.contains($0) ? $0 : nil }
        self.active = active
        cards = Skill.allCases.map { skill in
            let slot = slots[skill]
            let isOwned = slot?.owned ?? false
            return Card(skill: skill, owned: isOwned, acquiredAt: isOwned ? slot?.acquiredAt : nil,
                        cumulativeProbability: slot?.cumulativeProbability ?? 0, isActive: skill == active)
        }
    }

    /// The active pet after "Make active" on a card. Only an owned pet can be
    /// shown off; choosing another leaves the current choice alone.
    public func choosing(_ skill: Skill) -> Skill? {
        ownedSkills.contains(skill) ? skill : active
    }

    /// Rounded down, so a slot never claims a chance the player has not
    /// reached; a small positive chance is not shown as nothing. The nudge
    /// stops binary fractions such as 0.29 × 100 = 28.999… losing a point.
    public static func chanceText(_ probability: Double) -> String {
        guard probability.isFinite, probability > 0 else { return "0% by now" }
        let percent = Int((min(1, probability) * 100 + 1e-9).rounded(.down))
        return percent == 0 ? "Under 1% by now" : "\(percent)% by now"
    }
}
