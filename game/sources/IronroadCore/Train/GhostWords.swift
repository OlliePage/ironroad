import Foundation

/// What is said at the end of a race, the same on every screen. It is the truth
/// and nothing else: who won, by how much, and the score. No comfort and no lecture.
public enum GhostWords {
    public static let raceAgain = "RACE IT AGAIN", raceItAgain = "Race it again", goOn = "Continue"
    /// It goes at your own pace, so nobody has ever beaten it.
    public static let stayedAhead = "Just ahead stayed just ahead."
    static let doesNotCount = "It does not count."

    /// "Ghost 3, you 1".
    public static func score(_ score: GhostScore) -> String { "Ghost \(DiaryFormat.count(Double(score.ghost))), you \(DiaryFormat.count(Double(score.you)))" }

    /// Louder the more of the race's time it was won by (Ollie, 29 December 2026: some zing, and nothing so harsh as "thrashed").
    /// It fits one line, whoever it is about.
    static func title(_ end: RaceEnd, _ activity: ActivityType) -> String {
        let result = end.result, medal = result.ghost.medal.map(MedalWords.name), share = result.share
        let trail = [.rowing, .swimming].contains(activity) ? "wake" : "dust"
        if let stop = result.stop { return stopped(stop, activity) }
        if end.moment == .noWin { return "No win" }
        // By heart a tie can be a minute wide, and nobody has anybody's number.
        if result.heart != nil, result.isTie { return "Your ghost pipped you" }
        if result.ghostWon {
            let who = medal ?? "Your ghost"
            return switch share {
            case ..<0.01: "\(who) pipped you"
            case ..<0.05: "\(who) had your number"
            case ..<0.1: "\(who) made it look easy"
            case ..<0.2: "\(who) was long gone"
            default: "\(medal ?? "It") left you in \(medal == nil && trail == "wake" ? "its" : "the") \(trail)"
            }
        }
        let whom = medal?.lowercased()
        return switch share {
        case ..<0.01: whom.map { "You just pipped \($0)" } ?? "You pipped it at the post"
        case ..<0.05: "You had \(whom.map { $0 + "'s" } ?? "its") number"
        case ..<0.1: "You made it look easy"
        case ..<0.2: "You ghosted \(whom ?? "your ghost")"
        default: "You left \(whom ?? "it") in \(trail == "wake" ? "your" : "the") \(trail)"
        }
    }

    /// Whose run it was, after "in front of".
    private static func behind(_ ghost: Ghost) -> String {
        if let medal = ghost.medal { return MedalWords.name(medal).lowercased() }
        return switch ghost.kind {
        case .lastTime: "last time"
        case .best: "your best"
        case .usual: "your usual"
        default: "your ghost"
        }
    }

    /// Under it, in one line: "By 0:12, 44 m in front of last time", or "Your ghost rowed on, 322 m ahead".
    static func line(_ end: RaceEnd, _ activity: ActivityType) -> String {
        let result = end.result, apart = metres(result.gapMetres)
        if let heart = result.heart { return line(result, heart, activity) }
        if let stop = result.stop {
            let on = wentOn(result, activity)
            guard abs(result.gapMetres) >= 0.5 else { return "\(on), level with you" }
            return stop.share > 0 && result.gapMetres > 0 ? "\(on), \(apart) behind you" : "\(on), \(apart) ahead"
        }
        if result.ghostWon, abs(result.gapSeconds) < 0.05 { return "A tie, and a tie is the ghost's" }
        if end.moment == .noWin { return (result.change.map { change($0, activity) } ?? "You changed your ghost") + ". " + doesNotCount }
        let by = by(result.gapSeconds)
        return "\(by.prefix(1).uppercased())\(by.dropFirst()), \(apart) in front of \(result.ghostWon ? "you" : behind(result.ghost))"
    }

    // MARK: - By heart rate, which has seconds and no metres

    /// "You worked harder, by 1:35".
    private static func line(_ result: RaceResult, _ heart: RaceResult.Heart, _ activity: ActivityType) -> String {
        if result.stop != nil { return "\(wentOn(result, activity)), \(apart(result))" }
        if result.isTie { return "\(short(result)) in it. Under \(tie(heart)) is a tie" }
        return "\(result.ghostWon ? "It" : "You") worked harder, \(by(result.gapSeconds))"
    }

    private static func told(_ result: RaceResult, _ heart: RaceResult.Heart, _ activity: ActivityType) -> String {
        if let stop = result.stop { return "Your ghost won. \(stoppedShort(stop, activity))." }
        if result.isTie {
            return "\(result.gapSeconds < 0 ? "Your ghost was" : "You were") \(short(result)) in front. Under \(tie(heart)) is a tie, and a tie is the ghost's."
        }
        return result.ghostWon ? "Your ghost worked harder. It won \(by(result.gapSeconds))." : "You worked harder. You won \(by(result.gapSeconds))."
    }

    /// "0:20 ahead", "1:05 behind you" or "level with you", of a ghost.
    fileprivate static func apart(_ result: RaceResult) -> String {
        abs(result.gapSeconds) < 1 ? "level with you" : RaceWords.time(abs(result.gapSeconds)) + (result.gapSeconds > 0 ? " behind you" : " ahead")
    }

    /// Cut, so that a tie never reads as long as a win.
    private static func short(_ result: RaceResult) -> String { RaceWords.time(abs(result.gapSeconds).rounded(.down)) }

    /// How far in front is a win, rounded up so that it is always enough.
    public static func tie(_ heart: RaceResult.Heart) -> String { RaceWords.time((heart.needsSeconds - 0.001).rounded(.up)) }

    /// "Your heart 153, its heart 150".
    fileprivate static func beats(_ heart: RaceResult.Heart) -> String { "Your heart \(Int(heart.yourBeats.rounded())), its heart \(Int(heart.itsBeats.rounded()))" }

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
        // Cut, as the clock on the same page is.
        if case .seconds = stop.target { return RaceWords.time(stop.activeSeconds.rounded(.down)) }
        // To the ten metres: "You stopped at 5 of 5 km." would be nonsense.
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
    public static func stoppedShort(_ stop: RaceResult.Stop, _ activity: ActivityType) -> String {
        "You stopped at \(place(stop, activity).prefix { $0 != " " }) of \(end(stop, activity))"
    }

    /// How it went on without you: "Your ghost rowed on".
    static func wentOn(_ result: RaceResult, _ activity: ActivityType) -> String {
        let went = switch activity {
        case .walking: "walked"
        case .rowing: "rowed"
        case .cycling: "rode"
        case .swimming: "swam"
        default: "ran"
        }
        return "\(result.ghost.medal.map(MedalWords.name) ?? "Your ghost") \(went) on"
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
            if let heart = result.heart { return self.told(result, heart, activity) }
            let who = result.ghost.medal.map(MedalWords.name)
            if let stop = result.stop { return "\(who ?? "Your ghost") won. \(stoppedShort(stop, activity))." }
            if result.ghostWon { return "\(who ?? "Your ghost") won \(by(result.gapSeconds))." }
            if let change = result.change { return "\(self.change(change, activity)). No win." }
            return "You beat \(result.ghost.medal?.rawValue ?? "your ghost") \(by(result.gapSeconds))."
        }
        return [told(end.result), end.isMain ? nil : also(end), score(end.score) + "."].compactMap { $0 }
    }

    /// Won, lost, tied and stopped, by heart rate.
    private static let byHeart: [String] = {
        let ghost = Ghost.pace(330, kit: .cycling)
        let stop = RaceResult.Stop(metres: 0, activeSeconds: 1_500, target: .seconds(1_800), share: 0.83)
        var words: [String] = []
        for gap in [95.0, -95, 38, -38, 0] {
            for stop in [nil, stop] {
                let result = RaceResult(ghost: ghost, gapSeconds: gap, gapMetres: gap, raceSeconds: 1_800, stop: stop,
                                        heart: .init(needsSeconds: 54, yourBeats: 153, itsBeats: 150))
                guard let end = RaceEnd([result], before: GhostScore(ghost: 1)) else { continue }
                let page = GhostPage(end, activity: .cycling, ran: nil, now: Date(timeIntervalSince1970: 0), calendar: .current)
                words += lines(end, .cycling) + page.words + page.brief
            }
        }
        return words
    }()

    /// Every kind of sentence there is, for the check on what the app says.
    public static let all: [String] = byHeart + byDistance

    private static let byDistance: [String] = {
        let rows = JourneyKit.kit(for: .rowing), pace = Ghost.pace(330, kit: .running)
        let stop = RaceResult.Stop(metres: 3_200, activeSeconds: 1_000, target: .metres(5_000), share: 0.64)
        let lost = RaceResult(ghost: pace, gapSeconds: -41, gapMetres: -180, raceSeconds: 1_600)
        let short = RaceResult(ghost: .pace(300, kit: rows), gapSeconds: -90, gapMetres: -180, raceSeconds: 1_600, stop: stop)
        let slowed = RaceResult(ghost: pace, gapSeconds: 12, gapMetres: 40, raceSeconds: 1_600, change: .pace(from: 330, to: 345))
        let ends = [lost, short, slowed].compactMap { RaceEnd([$0], before: GhostScore(ghost: 2, you: 1)) }
        let pages = ends.map { GhostPage($0, activity: .running, ran: nil, now: Date(timeIntervalSince1970: 0), calendar: .current) }
        // Every title there is: a hair, and then each step up to more than a fifth of the time.
        let titles = [Ghost.pace(300, kit: rows), { var gold = pace; gold.medal = .gold; return gold }()].flatMap { ghost in
            [0.005, 0.03, 0.07, 0.15, 0.3].flatMap { share in
                [-1.0, 1].compactMap { side in
                    RaceEnd([RaceResult(ghost: ghost, gapSeconds: side * share * 1_000, gapMetres: side * 40, raceSeconds: 1_000)], before: GhostScore(ghost: 1))
                }
            }
        }
        return [raceAgain, raceItAgain, goOn, stayedAhead] + ends.flatMap { lines($0, .running) } + pages.flatMap { $0.words + $0.brief }
            + titles.flatMap { [title($0, .running), title($0, .rowing), line($0, .rowing)] }
    }()
}

/// The words of the page that a race ends on, from the largest to the smallest.
public struct GhostPage: Sendable, Equatable {
    /// "Your ghost had your number", or "You stopped at 5:44".
    public let title: String
    /// Under it on a page with room for one line more: "By 0:41, 180 m in front of you".
    public let line: String
    /// "by 0:41", or that it went on.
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
        title = GhostWords.title(end, activity)
        line = GhostWords.line(end, activity)
        whose = GhostWords.whose(result.ghost, activity, ran: ran, now: now, calendar: calendar)
        score = GhostWords.score(end.score)
        var also = GhostWords.also(end), briefAlso = GhostWords.others(end).first, briefGap: String?
        if let heart = result.heart {
            also = GhostWords.beats(heart)
            by = result.stop != nil ? GhostWords.wentOn(result, activity) : result.isTie ? "a tie" : GhostWords.by(result.gapSeconds)
            gap = result.stop != nil ? GhostWords.apart(result) : GhostWords.beats(heart)
        } else if result.stop != nil {
            by = GhostWords.wentOn(result, activity)
            gap = "You were \(apart) \(result.gapMetres < 0 ? "behind" : "in front")"
        } else if result.ghostWon {
            by = abs(result.gapSeconds) < 0.05 ? "a tie" : GhostWords.by(result.gapSeconds)
            gap = abs(result.gapSeconds) < 0.05 ? "and a tie is the ghost's" : "\(apart) in front of you"
        } else if end.moment == .noWin {
            by = change ?? ""
            gap = "You were \(apart) in front. " + GhostWords.doesNotCount
            // "No win" has said that already.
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

    public var words: [String] { [title, line, by, gap, whose, also, score].compactMap { $0 } }
    public var brief: [String] { [title, by, briefGap, briefAlso ?? whose, score] }
}
