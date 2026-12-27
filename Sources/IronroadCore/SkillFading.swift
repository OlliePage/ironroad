import Foundation

/// How a fading skill stands, for every screen that shows one. Nil from
/// `init?` means the skill is not fading: its wait is still running, or it was
/// never trained.
public struct SkillFading: Codable, Equatable, Sendable {
    /// How worn its stone is drawn.
    public enum Wear: Int, Codable, Sendable {
        case plain, cracked, broken

        public init(levelsLost: Int) {
            self = levelsLost <= 0 ? .plain : levelsLost < 4 ? .cracked : .broken
        }
    }

    public let levelsLost: Int
    /// When it next loses a level. Nil at its floor, and while fading is paused.
    public let dropsAt: Date?

    public var wear: Wear { Wear(levelsLost: levelsLost) }

    /// A skill fades once its wait is over, as long as it can still fall or has
    /// fallen already. One that has reached its floor stays rusty, because
    /// training is still what brings it back.
    public init?(level: Int, peakLevel: Int?, decayStartsAt: Date?, dropsAt: Date?, now: Date) {
        guard let decayStartsAt, decayStartsAt <= now else { return nil }
        levelsLost = max(0, (peakLevel ?? level) - level)
        self.dropsAt = dropsAt
        guard levelsLost > 0 || dropsAt != nil else { return nil }
    }

    /// The day to name while a drop is two days away or less. It is a day and
    /// not an hour, because the drop itself is worked out once a night.
    public func dropDay(at now: Date, calendar: Calendar = .current) -> Date? {
        guard let dropsAt, dropsAt.timeIntervalSince(now) <= 2 * 86_400 else { return nil }
        return calendar.startOfDay(for: max(dropsAt, now))
    }
}

extension SkillPayload {
    public func fading(at now: Date) -> SkillFading? {
        SkillFading(level: level, peakLevel: peakLevelIsKnown ? peakLevel : nil, decayStartsAt: decayStartsAt,
                    dropsAt: dropsAt, now: now)
    }
}
