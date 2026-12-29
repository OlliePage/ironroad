import Foundation

public struct CalibrationSkillPoint: Codable, Sendable {
    public let skill: String
    public let xp: Double
    public let level: Int
    public let peakLevel: Int
    public let earned: Double
    public let muscleMemory: Double
    public let decayed: Double
}

public struct CalibrationCheckpoint: Codable, Sendable {
    public let name: String
    public let day: Double
    public let workouts: Int
    public let skills: [CalibrationSkillPoint]
    public let gearFactor: Double
    public let ownedItems: Int
    public let equippedItems: Int
    public let duplicateWins: Int
    public let earnedXP: Double
    public let intensityBaseXP: Double
    public let unmodifiedBaseXP: Double
    public let adjustedBaseXP: Double
    public let movePoints: Int
    public let kinetics: Int
    public let kineticsRemainderXP: Double
}

public struct CalibrationMilestone: Codable, Sendable {
    public let skill: String
    public let level: Int
    public let day: Double?
    public let workouts: Int?

    private enum CodingKeys: String, CodingKey { case skill, level, day, workouts }
    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(skill, forKey: .skill)
        try values.encode(level, forKey: .level)
        try values.encode(day, forKey: .day)
        try values.encode(workouts, forKey: .workouts)
    }
}

public struct CalibrationCareer: Codable, Sendable {
    public let candidateID: String
    public let scheduleID: String
    public let variant: String
    public let seed: Int
    public let horizonDays: Double
    public let checkpoints: [CalibrationCheckpoint]
    public let milestones: [CalibrationMilestone]
    public let firstItemDay: Double?
    public let firstUsableUpgradeDay: Double?
    public let tierEligibilityDays: [String: Double]
    public let longestDryWorkouts: Int
    public let longestDryDays: Double
    public let ownedItemIDs: [String]
    public let equippedItemIDs: [String]
    public let duplicateWins: Int
    public let expectedEntryWins: Double
    public let finalGearFactor: Double
    public let failure: String?
    public var curvePoints: [CalibrationCurvePoint] = []

    // Preserve the original raw career schema, including when decoding old CSV
    // records. Curves are aggregated separately before these bytes are written.
    private enum CodingKeys: String, CodingKey {
        case candidateID, scheduleID, variant, seed, horizonDays, checkpoints, milestones
        case firstItemDay, firstUsableUpgradeDay, tierEligibilityDays, longestDryWorkouts
        case longestDryDays, ownedItemIDs, equippedItemIDs, duplicateWins, expectedEntryWins
        case finalGearFactor, failure
    }
}

/// Individual fixed-input experiments; exact values feed JSON and Markdown.
public struct CalibrationSensitivity: Codable, Sendable {
    public let candidateID: String
    public let panel: String
    public let scenario: String
    public let values: [String: Double]
    public let note: String
}
