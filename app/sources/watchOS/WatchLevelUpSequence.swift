import IronroadCore

struct WatchLevelUpGain: Sendable, Equatable {
    let subject: LevelUpSubject
    let before: Int
    let after: Int
    let congratulations: String
    let newLevel: String
    var isRegained = false

    /// One card per raised skill in Stats order, then Fitness when the recorded
    /// current Stats raised it; the same notices the server delivers.
    static func gains(in item: ProgressionInboxItem) -> [Self] {
        guard case .outcome(let outcome) = item else { return [] }
        guard let notices = try? LevelUpNotificationContent.notices(for: outcome) else { return [] }
        return notices.compactMap { notice in
            let before: Int?
            switch notice.subject {
            case .skill(let skill):
                before = outcome.progression?.skills.first { $0.skill == skill }?.levelBefore
                    ?? outcome.skillAwards.first { $0.skill == skill }?.levelBefore
            case .fitness:
                before = outcome.progression?.fitnessLevelChange.before
            }
            guard let before else { return nil }
            return .init(subject: notice.subject, before: before, after: notice.finalLevel,
                         congratulations: notice.title, newLevel: notice.body, isRegained: notice.isRegained)
        }
    }
}
