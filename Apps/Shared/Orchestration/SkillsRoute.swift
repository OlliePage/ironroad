import Foundation
import IronroadCore

/// A page of the Skills tab. The iPhone lays them over one another; an iPad
/// stands them side by side. Both read the same list, so a window that changes
/// between the two layouts shows the same skill, lift and sets.
///
/// Two routes are the same page when they name the same row, even if the row's
/// figures have been read again since.
enum SkillsRoute: Hashable, Sendable {
    case skill(Skill)
    case xpHistory(Skill)
    case lift(Skill, LiftRecordPayload)
    /// `version` is the connection the row was read under. Its page never looks
    /// the workout up on another.
    case sets(Skill, SkillLedgerEntryPayload, version: Int)
    case workout(Skill, SkillLedgerEntryPayload)
    /// A page inside that workout, such as one of its exercises.
    case inWorkout(Skill, SkillLedgerEntryPayload, LogRoute)
    case mindful(Skill, SkillLedgerEntryPayload, version: Int)

    var skill: Skill {
        switch self {
        case .skill(let skill), .xpHistory(let skill), .lift(let skill, _), .sets(let skill, _, _),
             .workout(let skill, _), .inWorkout(let skill, _, _), .mindful(let skill, _, _): skill
        }
    }

    /// What a row of the XP history opens, or nil when it leads nowhere.
    /// `version` is nil while the rows' own connection is not known.
    static func opened(by entry: SkillLedgerEntryPayload, of skill: Skill, version: Int?) -> SkillsRoute? {
        if SkillSetLedgerResolver.isEligible(entry), let version { return .sets(skill, entry, version: version) }
        if SkillLedgerWorkoutDestination(entry: entry) != nil { return .workout(skill, entry) }
        if entry.kind.lowercased() == "earned", entry.exerciseIndex == nil,
           DerivedAwards.healthAwardKind(awardID: entry.workoutID, skills: [skill]) == .mindfulSession, let version {
            return .mindful(skill, entry, version: version)
        }
        return nil
    }

    var isAward: Bool {
        if case .mindful = self { true } else { false }
    }

    var isWorkout: Bool {
        if case .workout = self { true } else { false }
    }

    private var name: [String] {
        switch self {
        case .skill: ["skill", skill.rawValue]
        case .xpHistory: ["history", skill.rawValue]
        case .lift(_, let lift): ["lift", skill.rawValue, lift.key]
        case .sets(_, let entry, let version): ["sets", skill.rawValue, entry.id, "\(version)"]
        case .workout(_, let entry): ["workout", skill.rawValue, entry.id]
        case .inWorkout(_, let entry, let page): ["workout", skill.rawValue, entry.id, "\(page)"]
        case .mindful(_, let entry, let version): ["mindful", skill.rawValue, entry.id, "\(version)"]
        }
    }

    static func == (one: SkillsRoute, other: SkillsRoute) -> Bool { one.name == other.name }
    func hash(into hasher: inout Hasher) { hasher.combine(name) }
}

/// The same list read as an iPad's columns: a skill, what stands beside it, and
/// what has been opened from there.
struct SkillsOpen: Equatable, Sendable {
    enum Record: Equatable, Sendable {
        case xpHistory
        case lift(LiftRecordPayload)

        /// Its name, which stays the same when its figures are read again.
        var key: String {
            switch self {
            case .xpHistory: "history"
            case .lift(let lift): "lift:" + lift.key
            }
        }
    }

    let skill: Skill
    let record: Record
    let pushed: [SkillsRoute]
    /// The mindful award that is open. The iPhone gives it a page; an iPad
    /// unfolds it under its own row, so it is never one of `pushed`.
    let award: SkillsRoute?

    /// An empty list is the iPhone's grid with nothing opened. An iPad is never
    /// half empty, so there it shows the last skill looked at, else the first.
    init(path: [SkillsRoute], lastViewed: Skill?) {
        skill = path.first?.skill ?? lastViewed ?? .chest
        let rest = path.dropFirst().filter { !$0.isAward }
        award = path.last { $0.isAward }
        switch rest.first {
        case .lift(_, let lift):
            record = .lift(lift)
            pushed = Array(rest.dropFirst())
        case .xpHistory:
            record = .xpHistory
            pushed = Array(rest.dropFirst())
        default:
            record = .xpHistory
            pushed = rest
        }
    }

    /// The iPhone's list for the same place. Only a lifting skill has its XP
    /// history on a page of its own there; the others show it on the skill's.
    static func path(_ skill: Skill, _ record: Record, pushed: [SkillsRoute] = []) -> [SkillsRoute] {
        switch record {
        case .lift(let lift): [.skill(skill), .lift(skill, lift)] + pushed
        case .xpHistory: (skill.isLifting ? [.skill(skill), .xpHistory(skill)] : [.skill(skill)]) + pushed
        }
    }

    /// Whether the rows of the XP history are on the page or under it.
    static func holdsHistory(_ path: [SkillsRoute]) -> Bool {
        guard let first = path.first else { return false }
        return !first.skill.isLifting || path.contains(.xpHistory(first.skill))
    }
}
