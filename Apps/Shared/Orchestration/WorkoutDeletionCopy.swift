import Foundation
import IronroadCore

/// What a player is told before one workout is deleted: every loss with its
/// figure, and nothing else. The server found them by deleting it and undoing that.
/// Workouts that the Log only hid, before it deleted, have words of their own.
public enum WorkoutDeletionCopy {
    public struct Question: Sendable, Equatable {
        public let title: String
        /// "−36,600 XP", which stands above the rest.
        public let xp: String
        public let lines: [String]
    }

    public static let deleteIt = "Delete it", keepIt = "Keep it"
    public static let askAgain = "Ask again", close = "Close"
    public static let workingItOut = "Working out what you lose…"
    public static let forGood = "It can't be undone."

    /// Only the lines that apply, the largest loss first.
    public static func question(_ answer: WorkoutDeletionPayload, now: Date = .now, timeZone: TimeZone = .current) -> Question {
        let xp = XPFormat.signed(answer.xpAfter - answer.xpBefore)
        // Apart, for one long sum of lists is more than the compiler gets through.
        let lost: [[String]] = [
            levels(answer), purse(answer), loot(answer), answer.pets.map { pet($0) }, answer.medals.map { medal($0, now, timeZone) },
            answer.records.map { record($0) }, achievements(answer), scrolls(answer), energy(answer), answer.copies.map { copy($0) }, [forGood],
        ]
        return Question(title: "Delete \(answer.title), \(day(answer.endedAt, now, timeZone))?",
                        xp: xp == "0" ? "No XP goes with it." : "\(xp) XP", lines: lost.flatMap { $0 })
    }

    // MARK: Line by line

    private static func levels(_ answer: WorkoutDeletionPayload) -> [String] {
        answer.levels.isEmpty ? [] : [answer.levels.map {
            "\(Skill(rawValue: $0.skill)?.displayName ?? $0.skill) \($0.after < $0.before ? "falls" : "rises") from \($0.before) to \($0.after)."
        }.joined(separator: " ")]
    }

    private static func purse(_ answer: WorkoutDeletionPayload) -> [String] {
        let forged = answer.forgedThousandths > 0 ? ["\u{2212}\(KineticsFormat.named(answer.forgedThousandths))."] : []
        let charged = answer.charges.map { item in
            let one = item.quantity == 1, what = stack(item)
            return "\(what) \(one ? "is" : "are") no longer in your bag. \(one ? "Its" : "Their") price goes instead: \(KineticsFormat.named(item.thousandths ?? 0))."
        }
        guard !forged.isEmpty || !charged.isEmpty, answer.balanceThousandths < 0 else { return forged + charged }
        return forged + charged + ["You will be \(KineticsFormat.named(answer.balanceThousandths)) short."]
    }

    private static func loot(_ answer: WorkoutDeletionPayload) -> [String] {
        answer.items.isEmpty ? [] : ["Out of your bag: \(answer.items.map(stack).joined(separator: ", "))."]
    }

    private static func stack(_ item: WorkoutDeletionPayload.Item) -> String {
        ItemCatalog.names(of: [ItemStack(itemID: ItemID(rawValue: item.itemID), quantity: item.quantity)])
    }

    private static func pet(_ skill: String) -> String {
        "Your \(Skill(rawValue: skill).map { PetCollection.name(of: $0) } ?? "\(skill) pet") leaves."
    }

    private static func medal(_ lost: WorkoutDeletionPayload.LostMedal, _ now: Date, _ timeZone: TimeZone) -> String {
        let what = "\(lost.medal.rawValue.capitalized) over \(distance(lost.metres, lost.kind))"
        return lost.nextAt.map { "\(what) goes to your \(outing(lost.kind)) of \(day($0, now, timeZone))." } ?? "\(what) goes, and nobody holds it."
    }

    private static func record(_ lost: WorkoutDeletionPayload.LostRecord) -> String {
        let what = switch lost.kind {
        case .heaviest: "Your heaviest \(lost.title)"
        case .oneRepMax: "Your one-rep max for \(lost.title)"
        }
        let before = KilogramCopy.liftedKilograms(lost.kilogramsBefore)
        return lost.kilogramsAfter.map { "\(what) falls from \(before) to \(KilogramCopy.liftedKilograms($0))." } ?? "\(what), \(before), goes."
    }

    private static func achievements(_ answer: WorkoutDeletionPayload) -> [String] {
        let fall = answer.rank.map { "fall back to \($0.after ?? "no rank")" }
        guard answer.achievements > 0 else { return fall.map { ["You \($0)."] } ?? [] }
        let lost = "You lose \(number(answer.achievements, "achievement"))"
        return [fall.map { "\(lost), and \($0)." } ?? "\(lost)."]
    }

    private static func scrolls(_ answer: WorkoutDeletionPayload) -> [String] {
        var lines: [String] = []
        if answer.scrollsLost > 0 { lines.append("You lose \(number(answer.scrollsLost, "clue scroll")).") }
        if answer.scrollsReopened > 0 {
            lines.append("\(number(answer.scrollsReopened, "clue scroll")) it solved \(answer.scrollsReopened == 1 ? "is" : "are") open again.")
        }
        return lines
    }

    private static func energy(_ answer: WorkoutDeletionPayload) -> [String] {
        answer.energySpent > 0 ? ["The \(CountFormat.whole(answer.energySpent)) Energy it cost stays spent."] : []
    }

    private static func copy(_ copy: WorkoutDeletionPayload.Copy) -> String {
        switch copy {
        case .hevy: "Hevy keeps its own copy. Delete it there too."
        case .health: "Apple Health keeps its own copy. Delete it there too."
        }
    }

    // MARK: Those the Log only hid

    public static let hiddenBefore = "Deleting a workout in the Log used to hide it and keep it."

    /// "3 workouts you deleted are still kept, from 1 March 2026 to 4 October 2026."
    public static func hidden(_ answer: HiddenWorkoutsPayload, timeZone: TimeZone = .current) -> String {
        let first = date(answer.firstAt, withYear: true, timeZone), last = date(answer.lastAt, withYear: true, timeZone)
        return "\(number(answer.count, "workout")) you deleted \(answer.count == 1 ? "is" : "are") still kept, "
            + (first == last ? "of \(first)." : "from \(first) to \(last).")
    }

    public static func openHidden(_ answer: HiddenWorkoutsPayload) -> String { "\(confirmHidden(answer)) for good" }

    public static func questionHidden(_ answer: HiddenWorkoutsPayload, timeZone: TimeZone = .current) -> [String] {
        let one = answer.count == 1
        return [hidden(answer, timeZone: timeZone),
                "\(one ? "Its" : "Their") name, times, sets and route are deleted for good. \(one ? "Its" : "Their") XP went when you deleted \(one ? "it" : "them"), so nothing else changes.",
                forGood]
    }

    public static func confirmHidden(_ answer: HiddenWorkoutsPayload) -> String { "Delete \(number(answer.count, "workout"))" }
    public static func keepHidden(_ answer: HiddenWorkoutsPayload) -> String { answer.count == 1 ? keepIt : "Keep them" }
    public static func doneHidden(_ answer: HiddenWorkoutsPayload) -> String { "Deleted \(number(answer.count, "workout"))." }

    // MARK: Figures

    private static func number(_ count: Int, _ one: String) -> String { "\(CountFormat.whole(count)) \(one)\(count == 1 ? "" : "s")" }

    /// "28 December", with the year when it is another.
    private static func day(_ then: Date, _ now: Date, _ timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return date(then, withYear: calendar.component(.year, from: then) != calendar.component(.year, from: now), timeZone)
    }

    private static func date(_ date: Date, withYear: Bool, _ timeZone: TimeZone) -> String {
        var style = Date.FormatStyle(locale: Locale(identifier: "en_GB")).day().month(.wide)
        if withYear { style = style.year() }
        style.timeZone = timeZone
        return style.format(date)
    }

    private static func distance(_ metres: Double, _ kind: MedalKind) -> String {
        [.rowing, .swimming].contains(kind) ? RunCopy.metres(metres) : RunCopy.kilometres(metres / 1_000)
    }

    private static func outing(_ kind: MedalKind) -> String {
        switch kind {
        case .running: "run"
        case .walking: "walk"
        case .rowing: "row"
        case .swimming: "swim"
        case .outdoorCycling, .indoorCycling: "ride"
        }
    }
}
