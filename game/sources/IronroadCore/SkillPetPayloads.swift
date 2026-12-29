import Foundation

/// One skill's pet slot, owned or not. Reported for every skill regardless of
/// ownership, so the phone can render all fifteen slots and, for an unowned
/// one, say how likely it is to already be owned ("15 % by now").
public struct SkillPetPayload: Codable, Sendable, Equatable, Identifiable {
    public var id: String { skill }
    /// `Skill` raw value.
    public let skill: String
    public let owned: Bool
    /// Nil unless `owned`.
    public let acquiredAt: Date?
    /// Nil unless `owned`.
    public let sourceWorkoutID: String?
    /// `F(peak earned XP now)`: how likely it is the pet would already be
    /// owned, at the skill's current peak earned XP.
    public let cumulativeProbability: Double

    public init(
        skill: String,
        owned: Bool,
        acquiredAt: Date?,
        sourceWorkoutID: String?,
        cumulativeProbability: Double
    ) {
        self.skill = skill
        self.owned = owned
        self.acquiredAt = acquiredAt
        self.sourceWorkoutID = sourceWorkoutID
        self.cumulativeProbability = cumulativeProbability
    }
}

/// `GET /pets`: every skill's pet slot, `Skill.allCases` order.
public struct SkillPetsPayload: Codable, Sendable, Equatable {
    public let pets: [SkillPetPayload]
    public let owned: Int

    public init(pets: [SkillPetPayload], owned: Int) {
        self.pets = pets
        self.owned = owned
    }
}
