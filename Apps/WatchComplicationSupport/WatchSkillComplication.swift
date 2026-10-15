import Foundation
import IronroadCore

/// What one placed Skills complication shows. Each watch face stores its own
/// choice by raw value, so renaming a case would silently reset that slot.
/// Skill cases reuse `Skill`'s raw values and fixed grid order.
enum WatchSkillComplicationChoice: String, CaseIterable, Codable, Sendable {
    case totalLevel, lowestSkill
    case chest, back, shoulders, biceps, triceps, forearms, quads, hamstrings, glutes, calves, core
    case endurance, conditioning, flexibility, prayer
    // Append only: placed faces persist every existing raw value.
    case power, energy, kinetics, hitpoints

    static let kind = "uk.co.ollie.ironroad.complication.skills"
    static let url = URL(string: "ironroad://complication/skills")!
    /// The same `/skills` read as Power, so the same display-freshness clock.
    static let staleInterval = WatchComplicationMetric.fitness.staleInterval
    /// The Watch STATS card's art for total level; the skills use their own tiles.
    static let totalLevelAsset = "NavSkills"

    /// watchOS 26 opts into the native parameter picker with no presets.
    /// Earlier versions still require preconfigured recommendations.
    static func galleryRecommendationChoices(watchOSMajorVersion: Int) -> [Self] {
        watchOSMajorVersion >= 26 ? [] : allCases
    }

    var skill: Skill? { Skill(rawValue: rawValue) }

    var title: String {
        switch self {
        case .totalLevel: "Total level"
        case .lowestSkill: "Lowest skill"
        case .power: HomeHeadline.primaryShortTitle
        case .energy: "Energy"
        case .kinetics: "Kinetics"
        case .hitpoints: "Hitpoints"
        default: skill?.displayName ?? rawValue
        }
    }

    var metric: WatchComplicationMetric? {
        switch self {
        case .power: .fitness
        case .energy: .energy
        case .kinetics: .kinetics
        default: nil
        }
    }

    var freshnessInterval: TimeInterval { metric?.staleInterval ?? Self.staleInterval }
    var resourceAsset: String? { self == .hitpoints ? "WatchHitPoints" : metric?.asset }
    var resourceSymbol: String? { self == .hitpoints ? "heart.fill" : metric?.symbol }

    static func isLink(_ url: URL) -> Bool { url.absoluteString == Self.url.absoluteString }
}

/// Every skill's current (decayed) level and in-level progress from one
/// successful skills read, in the fixed grid order.
struct WatchSkillLevels: Codable, Equatable, Sendable {
    struct Level: Codable, Equatable, Sendable {
        let skill: Skill
        let level: Int
        let progress: Double
    }

    let levels: [Level]
    let updatedAt: Date

    init(levels: [Level], updatedAt: Date) {
        self.levels = levels
        self.updatedAt = updatedAt
    }

    /// The same validation and display mapping as the Skills grid.
    init(payload: SkillsPayload, at date: Date) throws {
        try ReadPayloadValidation.skills(payload)
        levels = HeadlineNumbers.displayStates(from: payload).map {
            .init(skill: $0.skill, level: $0.level, progress: $0.progress)
        }
        updatedAt = date
    }

    var isValid: Bool {
        levels.map(\.skill) == Skill.allCases && updatedAt.timeIntervalSince1970.isFinite
            && levels.allSatisfy {
                (LevelCurve.minimumLevel...LevelCurve.maximumLevel).contains($0.level)
                    && $0.progress.isFinite && (0...1).contains($0.progress)
            }
    }

    func reading(for choice: WatchSkillComplicationChoice) -> WatchSkillComplicationReading? {
        // Resource choices require their own source; never substitute a skill.
        guard choice == .totalLevel || choice == .lowestSkill || choice.skill != nil else { return nil }
        let levelsBySkill = Dictionary(levels.map { ($0.skill, $0.level) }) { first, _ in first }
        if choice == .totalLevel {
            return .init(skill: nil, value: Int64(HeadlineNumbers.totalLevel(levelsBySkill: levelsBySkill)),
                         progress: nil, updatedAt: updatedAt)
        }
        let skill = choice.skill ?? HeadlineNumbers.lowestSkill(levelsBySkill: levelsBySkill)
        let entry = levels.first { $0.skill == skill }
        return .init(skill: skill, value: Int64(entry?.level ?? LevelCurve.minimumLevel),
                     progress: entry?.progress ?? 0, updatedAt: updatedAt)
    }
}

struct WatchSkillComplicationReading: Equatable, Sendable {
    /// The skill whose level is shown: the chosen one, or whichever is lowest.
    /// Absent for total level.
    let skill: Skill?
    let value: Int64
    let progress: Double?
    let updatedAt: Date
    var staleInterval: TimeInterval = WatchSkillComplicationChoice.staleInterval

    func isStale(at date: Date) -> Bool {
        date.timeIntervalSince(updatedAt) >= staleInterval
    }
}
