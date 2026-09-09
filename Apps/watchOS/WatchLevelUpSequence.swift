import IronroadCore

struct WatchLevelUpGain: Sendable, Equatable {
    let skill: Skill
    let before: Int
    let after: Int
    let congratulations: String
    let newLevel: String

    static func gains(in item: ProgressionInboxItem) -> [Self] {
        guard case .outcome(let outcome) = item else { return [] }
        guard let notices = try? LevelUpNotificationContent.notices(for: outcome) else { return [] }
        return notices.compactMap { notice in
            let before = outcome.progression?.skills.first { $0.skill == notice.skill }?.levelBefore
                ?? outcome.skillAwards.first { $0.skill == notice.skill }?.levelBefore
            guard let before else { return nil }
            return .init(skill: notice.skill, before: before, after: notice.finalLevel,
                         congratulations: notice.title, newLevel: notice.body)
        }
    }
}
