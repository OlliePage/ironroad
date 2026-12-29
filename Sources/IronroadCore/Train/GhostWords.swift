import Foundation

/// What is said at the end of a race, the same on every screen. It is the truth
/// and nothing else: who won, by how much, and the score. No comfort and no lecture.
public enum GhostWords {
    public static let raceAgain = "RACE IT AGAIN", goOn = "Continue"
    /// It goes at your own pace, so nobody has ever beaten it.
    public static let stayedAhead = "Just ahead stayed just ahead."
    static let doesNotCount = "It does not count."

    /// "Ghost 3, you 1".
    public static func score(_ score: GhostScore) -> String { "Ghost \(DiaryFormat.count(Double(score.ghost))), you \(DiaryFormat.count(Double(score.you)))" }

    /// Two lines at most.
    static func title(_ end: RaceEnd) -> String {
        let result = end.result, medal = result.ghost.medal.map { MedalWords.name($0).uppercased() }
        switch end.moment {
        case .ghostWins: return (medal ?? "YOUR GHOST") + (result.isThrashing ? " THRASHED YOU" : " WINS")
        case .youWin, nil: return (result.isThrashing ? "YOU THRASHED " : "YOU BEAT ") + (medal ?? "IT")
        case .noWin: return "NO WIN"
        }
    }

    /// "by 0:41".
    static func by(_ seconds: Double) -> String { abs(seconds) < 1 ? "by less than a second" : "by \(RaceWords.time(abs(seconds)))" }

    /// "180 m".
    static func metres(_ metres: Double) -> String {
        let whole = abs(metres).rounded()
        return whole < 1 ? "less than a metre" : DiaryFormat.count(whole) + " m"
    }

    /// "Ghost slowed by 15 s /km", in the units that this kind of outing is paced by.
    static func change(_ change: RaceResult.Change, _ activity: ActivityType) -> String {
        guard case .pace(let from, let to) = change, from > 0, to > 0 else { return "You changed your ghost" }
        let unit = JourneyKit.kit(for: activity).pace, by: String
        switch unit {
        case .kilometresPerHour:
            let tenths = abs((36_000 / to).rounded() - (36_000 / from).rounded())
            by = tenths == 0 ? "" : DiaryFormat.trimmed(tenths / 10, maximumDecimals: 1) + " km/h"
        case .perKilometre, .per500Metres, .per100Metres:
            let part = unit == .perKilometre ? 1.0 : unit == .per500Metres ? 2 : 10
            let seconds = abs((to / part).rounded() - (from / part).rounded())
            by = seconds == 0 ? "" : "\(Int(seconds)) s \(unit.unit)"
        }
        return by.isEmpty ? "You changed your ghost" : "Ghost \(to > from ? "slowed" : "quickened") by \(by)"
    }

    /// "3.2 km", or "12:00" of a time that was set.
    private static func place(_ stop: RaceResult.Stop, _ activity: ActivityType) -> String {
        if case .seconds = stop.target { return RaceWords.time(stop.activeSeconds) }
        // To the ten metres: "You stopped at 5 km. It ran on to 5 km." would be nonsense.
        return JourneyKit.kit(for: activity).pace == .per500Metres ? RaceWords.distance(stop.metres, activity)
            : DiaryFormat.trimmed((stop.metres / 10).rounded(.down) / 100, maximumDecimals: 2) + " km"
    }

    /// "5 km", or "15:00".
    private static func end(_ stop: RaceResult.Stop, _ activity: ActivityType) -> String {
        switch stop.target {
        case .metres(let metres): RaceWords.distance(metres, activity)
        case .seconds(let seconds): RaceWords.time(seconds)
        case .none: place(stop, activity)
        }
    }

    static func stopped(_ stop: RaceResult.Stop, _ activity: ActivityType) -> String { "You stopped at \(place(stop, activity))" }

    /// "You stopped at 3.2 of 5 km", where nothing says how it went on.
    static func stoppedShort(_ stop: RaceResult.Stop, _ activity: ActivityType) -> String {
        "You stopped at \(place(stop, activity).prefix { $0 != " " }) of \(end(stop, activity))"
    }

    /// How it went on without you.
    static func ranOn(_ stop: RaceResult.Stop, _ activity: ActivityType) -> String {
        let went = switch activity {
        case .walking: "walked"
        case .rowing: "rowed"
        case .cycling: "rode"
        default: "ran"
        }
        return "It \(went) on to \(end(stop, activity))"
    }

    /// Whose run it was: "Last time, 12 December". `ran` is its day, where it has one.
    static func whose(_ ghost: Ghost, _ activity: ActivityType, ran: Date?, now: Date, calendar: Calendar) -> String {
        let day = ran.map { RaceWords.day($0, now: now, calendar: calendar) }
        func dated(_ name: String) -> String { day.map { "\(name), \($0)" } ?? name }
        let pace = JourneyKit.kit(for: activity).pace.words(ghost.secondsPerKilometre)
        switch ghost.kind {
        case .lastTime: return dated(RaceWords.lastTime)
        case .best: return dated(ghost.name)
        case .usual: return "\(RaceWords.usual), \(pace)"
        case .setPace: return "The pace you set, \(pace)"
        case .justAhead: return RaceWords.justAhead
        case .past:
            if let medal = ghost.medal { return dated(MedalWords.name(medal)) }
            return day.map { "Your \(RaceWords.outing(activity)) of \($0)" } ?? ghost.name
        }
    }

    /// "Gold and silver beat you too. You beat bronze."
    static func also(_ end: RaceEnd) -> String? {
        let words = others(end)
        return words.isEmpty ? nil : words.joined(separator: " ")
    }

    /// Those that beat you before those you beat.
    static func others(_ end: RaceEnd) -> [String] {
        func names(_ results: [RaceResult]) -> String {
            let names = results.map { $0.ghost.medal?.rawValue ?? "your ghost" }
            return names.count < 3 ? names.joined(separator: " and ") : names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
        }
        // One that was changed on the way is neither.
        let won = end.others.filter(\.ghostWon), lost = end.others.filter { !$0.ghostWon && $0.counts }
        var words: [String] = []
        if !won.isEmpty {
            let who = names(won), first = who.prefix(1).uppercased()
            words.append("\(first)\(who.dropFirst()) beat you\(end.result.ghostWon ? " too" : "").")
        }
        if !lost.isEmpty { words.append("You beat \(names(lost)).") }
        return words
    }

    /// For the finish itself: "Your ghost won by 0:41.", or "Your ghost won. You stopped at 3.2 of 5 km.", and "Ghost 3, you 1."
    public static func lines(_ end: RaceEnd, _ activity: ActivityType) -> [String] {
        func told(_ result: RaceResult) -> String {
            let who = result.ghost.medal.map(MedalWords.name)
            if let stop = result.stop { return "\(who ?? "Your ghost") won. \(stoppedShort(stop, activity))." }
            if result.ghostWon { return "\(who ?? "Your ghost") won \(by(result.gapSeconds))." }
            if let change = result.change { return "\(self.change(change, activity)). No win." }
            return "You beat \(result.ghost.medal?.rawValue ?? "your ghost") \(by(result.gapSeconds))."
        }
        return [told(end.result), end.isMain ? nil : also(end), score(end.score) + "."].compactMap { $0 }
    }

    /// Every kind of sentence there is, for the check on what the app says.
    public static let all: [String] = {
        let rows = JourneyKit.kit(for: .rowing), pace = Ghost.pace(330, kit: .running)
        let stop = RaceResult.Stop(metres: 3_200, activeSeconds: 1_000, target: .metres(5_000), share: 0.64)
        let lost = RaceResult(ghost: pace, gapSeconds: -41, gapMetres: -180, raceSeconds: 1_600)
        let short = RaceResult(ghost: .pace(300, kit: rows), gapSeconds: -90, gapMetres: -180, raceSeconds: 1_600, stop: stop)
        let slowed = RaceResult(ghost: pace, gapSeconds: 12, gapMetres: 40, raceSeconds: 1_600, change: .pace(from: 330, to: 345))
        let ends = [lost, short, slowed].compactMap { RaceEnd([$0], before: GhostScore(ghost: 2, you: 1)) }
        let pages = ends.map { GhostPage($0, activity: .running, ran: nil, now: Date(timeIntervalSince1970: 0), calendar: .current) }
        return [raceAgain, goOn, stayedAhead] + ends.flatMap { lines($0, .running) } + pages.flatMap { $0.words + $0.brief }
    }()
}

/// The words of the page that a race ends on, from the largest to the smallest.
public struct GhostPage: Sendable, Equatable {
    /// "YOUR GHOST WINS".
    public let title: String
    /// "by 0:41", or where you stopped.
    public let by: String
    /// "180 m in front of you".
    public let gap: String
    /// "Last time, 12 December".
    public let whose: String
    /// The others on the road, and a ghost that was changed and won all the same.
    public let also: String?
    /// "Ghost 3, you 1".
    public let score: String
    /// `gap` and `also` in fewer words, to be as large on the Watch as everything else there.
    public let briefGap: String
    public let briefAlso: String?

    public init(_ end: RaceEnd, activity: ActivityType, ran: Date?, now: Date, calendar: Calendar) {
        let result = end.result, apart = GhostWords.metres(result.gapMetres), change = result.change.map { GhostWords.change($0, activity) }
        title = GhostWords.title(end)
        whose = GhostWords.whose(result.ghost, activity, ran: ran, now: now, calendar: calendar)
        score = GhostWords.score(end.score)
        var also = GhostWords.also(end), briefAlso = GhostWords.others(end).first, briefGap: String?
        if let stop = result.stop {
            by = GhostWords.stopped(stop, activity)
            let ranOn = GhostWords.ranOn(stop, activity) + "."
            gap = (result.gapMetres < 0 ? "\(apart) behind it. " : "\(apart) in front of it. ") + ranOn
            briefGap = (result.gapMetres < 0 ? "\(apart) behind. " : "\(apart) in front. ") + ranOn
        } else if result.ghostWon {
            by = abs(result.gapSeconds) < 0.05 ? "a tie" : GhostWords.by(result.gapSeconds)
            gap = abs(result.gapSeconds) < 0.05 ? "and a tie is the ghost's" : "\(apart) in front of you"
        } else if end.moment == .noWin {
            by = change ?? ""
            gap = "You were \(apart) in front. " + GhostWords.doesNotCount
            // "NO WIN" has said that already.
            briefGap = "You were \(apart) in front."
        } else {
            by = GhostWords.by(result.gapSeconds)
            gap = "\(apart) in front of it"
        }
        if let change, result.ghostWon {
            also = [change + ", and it still won.", also].compactMap { $0 }.joined(separator: " ")
            briefAlso = change + ". It won."
        }
        self.also = also
        self.briefAlso = briefAlso
        self.briefGap = briefGap ?? gap
    }

    public var words: [String] { [title, by, gap, whose, also, score].compactMap { $0 } }
    public var brief: [String] { [title, by, briefGap, briefAlso ?? whose, score] }
}
