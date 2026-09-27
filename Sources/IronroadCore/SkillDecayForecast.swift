import Foundation

/// A short-lived warning snapshot for the live skill grid, separate from an
/// immutable weekly inbox receipt. An empty list means no level is at risk;
/// a missing snapshot on SkillsPayload means this server supplied no forecast.
public struct SkillDecayForecastPayload: Codable, Equatable, Sendable {
    public static let freshnessSeconds: TimeInterval = 300

    public let schemaVersion: Int
    public let generatedAt: Date
    public let forecastAt: Date
    public let validUntil: Date
    public let skills: [WorkoutOutcomeSkillProgression]

    public init(schemaVersion: Int = 1, generatedAt: Date, forecastAt: Date? = nil,
                validUntil: Date? = nil, skills: [WorkoutOutcomeSkillProgression]) {
        self.schemaVersion = schemaVersion
        self.generatedAt = generatedAt
        self.forecastAt = forecastAt ?? generatedAt.addingTimeInterval(DecayDigestConstants.warningSeconds)
        self.validUntil = validUntil ?? generatedAt.addingTimeInterval(Self.freshnessSeconds)
        self.skills = skills
    }

    @discardableResult
    public func validated() throws -> Self {
        guard schemaVersion == 1 else {
            throw WorkoutOutcomeValidationError.unsupportedSchemaVersion(schemaVersion)
        }
        guard DecayDigest.validTimestamp(generatedAt), DecayDigest.validTimestamp(forecastAt),
              DecayDigest.validTimestamp(validUntil),
              forecastAt.timeIntervalSince(generatedAt) == DecayDigestConstants.warningSeconds,
              validUntil.timeIntervalSince(generatedAt) == Self.freshnessSeconds else {
            throw WorkoutOutcomeValidationError.invalidTimestamp
        }
        try DecayDigest.validate(skills: skills, allowsEmpty: true)
        return self
    }

    public func isFresh(at now: Date) -> Bool {
        guard DecayDigest.validTimestamp(now), (try? validated()) != nil else { return false }
        return generatedAt <= now && now < validUntil
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, generatedAt, forecastAt, validUntil, skills
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        generatedAt = try container.decode(Date.self, forKey: .generatedAt)
        forecastAt = try container.decode(Date.self, forKey: .forecastAt)
        validUntil = try container.decode(Date.self, forKey: .validUntil)
        skills = try container.decode([WorkoutOutcomeSkillProgression].self, forKey: .skills)
        try validated()
    }

    public func encode(to encoder: Encoder) throws {
        try validated()
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(generatedAt, forKey: .generatedAt)
        try container.encode(forecastAt, forKey: .forecastAt)
        try container.encode(validUntil, forKey: .validUntil)
        try container.encode(skills, forKey: .skills)
    }
}

/// `nt-decay-warning-ux` decision D1: no user-facing decay string may hedge
/// with "may", "might" or "could" — the forecast holds new XP at zero, so
/// the drop is a fact, not a possibility.
public enum SkillDecayForecastContent {
    public static let warning = "Drops a level within 48 hours unless you practise"
}
