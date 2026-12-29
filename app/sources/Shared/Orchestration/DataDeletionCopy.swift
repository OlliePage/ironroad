import Foundation
import IronroadCore

/// What a player is told before one kind of their information is deleted, and
/// after. The figures come from the server, which worked them out by deleting it
/// and undoing that.
public enum DataDeletionCopy {
    public static let weighIns = "Your weigh-ins"
    public static let wrongWeighIn = "Got one wrong? Delete it, then record it again."
    public static let deleteOne = "Delete"
    public static let showMore = "Show more"
    public static let workingItOut = "Working out what would go…"
    public static let deleting = "Deleting…"
    public static let forGood = "It cannot be undone."
    public static let toDelete = "delete your data"
    /// The server may have done it before the answer was lost.
    public static let noAnswer = "There was no answer, so it may already have gone. Ask again to see."
    public static let noSignal = "Couldn't reach the server. Nothing was deleted."
    public static let failed = "That didn't work. Nothing was deleted."

    /// What opens the question.
    public static func open(_ kind: PlayerDataKind) -> String {
        switch kind {
        case .weight: "Delete every weigh-in"
        case .healthWorkouts: "Delete workouts from Apple Health"
        case .mindfulness: "Delete mindful minutes"
        case .energy: "Delete Energy readings"
        case .hevy: "Delete what came from Hevy"
        }
    }

    public static func refused(_ refusal: PlayerDataRefusal) -> String {
        switch refusal {
        case .nothingThere: "There is nothing here to delete."
        case .notSureYet: "What is here came in the last 30 days, and Ironroad may have recorded it itself. Ask again in a month."
        case .hevyIsOn: "Switch Hevy off first. While it is on, your routines come straight back."
        case .changedSinceAsked: "Something has changed since you were asked, so nothing was deleted. This is how it stands now."
        case .fightIsOpen: "Finish your fight first. It counts on what is in your bag."
        }
    }

    /// The question, one line each: what goes, what that changes, what stays, and
    /// that it is for good.
    public static func question(_ target: PlayerDataTarget, _ answer: PlayerDataDeletionPayload,
                                timeZone: TimeZone = .current) -> [String] {
        ["This deletes \(what(answer))\(when(answer, timeZone))."] + change(answer) + [stays(target)] + unsure(answer) + [forGood]
    }

    public static func confirm(_ answer: PlayerDataDeletionPayload) -> String { "Delete \(things(answer))" }

    public static func keep(_ answer: PlayerDataDeletionPayload) -> String {
        answer.count + (answer.routines ?? 0) == 1 ? "Keep it" : "Keep them"
    }

    public static func done(_ answer: PlayerDataDeletionPayload) -> String { "Deleted \(things(answer))." }

    /// "124 workouts", with Hevy's routines after them.
    private static func things(_ answer: PlayerDataDeletionPayload) -> String {
        func number(_ count: Int, _ one: String, _ many: String) -> String { "\(XPFormat.whole(count)) \(count == 1 ? one : many)" }
        let main = switch answer.kind {
        case .weight: number(answer.count, "weigh-in", "weigh-ins")
        case .healthWorkouts, .hevy: number(answer.count, "workout", "workouts")
        case .mindfulness: number(answer.count, "mindful session", "mindful sessions")
        case .energy: number(answer.count, "Energy reading", "Energy readings")
        }
        guard let routines = answer.routines, routines > 0 else { return main }
        let others = number(routines, "routine", "routines")
        return answer.count == 0 ? others : "\(main) and \(others)"
    }

    private static func what(_ answer: PlayerDataDeletionPayload) -> String {
        switch answer.kind {
        case .healthWorkouts: "\(things(answer)) from Apple Health"
        case .hevy: "\(things(answer)) from Hevy"
        case .weight, .mindfulness, .energy: things(answer)
        }
    }

    private static func when(_ answer: PlayerDataDeletionPayload, _ timeZone: TimeZone) -> String {
        guard let first = answer.firstAt, let last = answer.lastAt else { return "" }
        var style = Date.FormatStyle(date: .long, time: .omitted, locale: Locale(identifier: "en_GB"))
        style.timeZone = timeZone
        let (from, to) = (style.format(first), style.format(last))
        return from == to ? ", of \(from)" : ", from \(from) to \(to)"
    }

    private static func change(_ answer: PlayerDataDeletionPayload) -> [String] {
        let xp = answer.xpBefore == answer.xpAfter ? "Your XP stays the same."
            : "Your XP goes from \(XPFormat.whole(answer.xpBefore)) to \(XPFormat.whole(answer.xpAfter))."
        guard !answer.levels.isEmpty else { return [xp] }
        let levels = answer.levels.map { "\(Skill(rawValue: $0.skill)?.displayName ?? $0.skill) \($0.before) to \($0.after)" }
        return [xp, "Levels that change: \(levels.joined(separator: ", "))."]
    }

    /// An app from before this one did not say which workouts were its own.
    private static func unsure(_ answer: PlayerDataDeletionPayload) -> [String] {
        switch answer.unsure {
        case 0: []
        case 1: ["1 more came in the last 30 days and stays for now, because Ironroad may have recorded it itself. Ask again in a month."]
        default: ["\(XPFormat.whole(answer.unsure)) more came in the last 30 days and stay for now, because Ironroad may have recorded them itself. Ask again in a month."]
        }
    }

    private static func stays(_ target: PlayerDataTarget) -> String {
        switch target {
        case .weighIn: "Your workouts are counted again without it."
        case .all(.weight):
            "Exercises that lift your own body are then counted at a standard weight. Apple Health keeps its own copy."
        case .all(.healthWorkouts):
            "Workouts recorded in Ironroad stay, and so does loot you have opened. Apple Health keeps its own copy, and these are not counted again."
        case .all(.mindfulness): "Apple Health keeps its own copy, and these are not counted again."
        case .all(.energy): "New readings are still sent, because each workout's XP depends on one."
        case .all(.hevy):
            "Workouts and routines made in Ironroad stay, and so does loot you have opened. Hevy keeps its own copy, and these workouts are not counted again."
        }
    }
}
