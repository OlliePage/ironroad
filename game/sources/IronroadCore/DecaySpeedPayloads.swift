import Foundation

/// `GET /decay/speed`, and the answer to `PUT /decay/speed`.
public struct DecaySpeedPayload: Codable, Equatable, Sendable {
    public let speed: SkillDecay.Speed
    /// When this speed started. Fading before it keeps the rules it had.
    public let startsAt: Date

    public init(speed: SkillDecay.Speed, startsAt: Date) {
        self.speed = speed
        self.startsAt = startsAt
    }
}

/// The body of `PUT /decay/speed`.
public struct DecaySpeedRequest: Codable, Equatable, Sendable {
    public let speed: SkillDecay.Speed

    public init(speed: SkillDecay.Speed) { self.speed = speed }
}
