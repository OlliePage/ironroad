import Foundation

/// What is said about a medal, the same on every screen.
public enum MedalWords {
    public static func name(_ medal: Medal) -> String {
        switch medal {
        case .gold: "Gold"
        case .silver: "Silver"
        case .bronze: "Bronze"
        }
    }

    /// "6 km", "Half marathon", "2,000 m". Rowing and swimming are named in metres, as their races are.
    public static func distance(_ metres: Double, kind: MedalKind) -> String {
        switch metres {
        case 21_097.5: "Half marathon"
        case 42_195: "Marathon"
        default:
            switch kind {
            case .rowing, .swimming: DiaryFormat.count(metres) + " m"
            default: DiaryFormat.trimmed(metres / 1_000, maximumDecimals: 1) + " km"
            }
        }
    }

    /// "Silver, 6 km".
    public static func title(_ win: MedalWin, kind: MedalKind) -> String { "\(name(win.medal)), \(distance(win.distance, kind: kind))" }
    public static func title(_ holder: MedalHolder) -> String { "\(name(holder.medal)), \(distance(holder.distance, kind: holder.kind))" }

    /// How far the player has come: "Up from bronze last time".
    public static func story(_ win: MedalWin, kind: MedalKind) -> String {
        switch win.story {
        case .first: "Your first medal at \(inSentence(win.distance, kind: kind))"
        case .upFrom(let place, let medal): "Up from \(medal?.rawValue ?? ordinal(place)) last time"
        case .downFrom(let medal): down(from: medal.rawValue)
        case .fastest: rank(win)
        }
    }

    /// The story in one line with the distance, for a wrist: "6 km, up from bronze".
    public static func short(_ win: MedalWin, kind: MedalKind) -> String {
        let story = switch win.story {
        case .first: "your first medal"
        case .upFrom(let place, let medal): "up from \(medal?.rawValue ?? ordinal(place))"
        case .downFrom(let medal): "down from \(medal.rawValue)"
        // "Second of 10", for "fastest" would not fit.
        case .fastest: (win.medal == .gold ? "fastest" : ordinal(win.medal.place)) + " of \(win.workouts)"
        }
        return "\(distance(win.distance, kind: kind)), \(story)"
    }

    /// "Second fastest of 10".
    public static func rank(_ win: MedalWin) -> String {
        let place = win.medal == .gold ? "Fastest" : ordinal(win.medal.place).capitalized + " fastest"
        return "\(place) of \(win.workouts)"
    }

    /// Of a run with no medal: "5th of 10 at 6 km", "Slowest of 10 at 6 km", or "Your first at 6 km".
    public static func place(_ standing: MedalStanding, kind: MedalKind) -> String {
        let distance = distance(standing.distance, kind: kind)
        let at = distance.first?.isNumber == true ? distance : distance.lowercased()
        if standing.workouts == 1 { return "Your first at \(at)" }
        return (standing.place == standing.workouts ? "Slowest" : figure(standing.place)) + " of \(standing.workouts) at \(at)"
    }

    /// "Down from gold last time", or "Down from 4th last time". Nil where last time was no better.
    public static func down(_ standing: MedalStanding) -> String? {
        standing.lastPlace.map { down(from: standing.lastMedal?.rawValue ?? figure($0)) }
    }

    /// "Your gold of 12 December" and "is silver now, by 0:09": two lines of the Watch.
    public static func pushed(_ lost: MedalLost, now: Date, calendar: Calendar) -> (whose: String, became: String) {
        let became = lost.now.map { "\($0.rawValue) now" } ?? "gone"
        return ("Your \(lost.was.rawValue) of \(RaceWords.day(lost.effort.startedAt, now: now, calendar: calendar))", "is \(became), \(GhostWords.by(lost.seconds))")
    }

    /// The same as sentences, for the finish of the run that did it. Whoever's place it took comes first.
    public static func pushed(by win: MedalWin, now: Date, calendar: Calendar) -> [String] {
        win.pushed.map { lost in
            let words = pushed(lost, now: now, calendar: calendar)
            return "\(words.whose) \(words.became)."
        }
    }

    /// "Gold until 28 December, by 0:09", beside the run that had it.
    public static func until(_ lost: MedalLost, now: Date, calendar: Calendar) -> String {
        "\(name(lost.was)) until \(RaceWords.day(lost.taker.startedAt, now: now, calendar: calendar)), \(GhostWords.by(lost.seconds))"
    }

    /// The sentences about a medal that was taken, for the check on what the app says.
    public static let all: [String] = {
        let now = Date(timeIntervalSince1970: 0)
        let runs: [MedalEffort] = [2_030.0, 2_010, 2_020, 2_040, 2_000].enumerated().map { day, seconds in
            MedalEffort(id: "\(day)", workoutID: "\(day)", startedAt: now + Double(day) * 86_400, raceSeconds: seconds, metres: 6_000)
        }
        let medals = Medals(runs, kind: .running)
        let taken = medals.win(ofWorkout: "4").map { Self.pushed(by: $0, now: now, calendar: .current) } ?? []
        return taken + medals.lost.values.map { Self.until($0, now: now, calendar: .current) }
    }()

    private static func down(from was: String) -> String { "Down from \(was) last time" }

    /// "1st", "22nd", "113th".
    static func figure(_ place: Int) -> String {
        let ending = switch (place % 100, place % 10) {
        case (11...13, _): "th"
        case (_, 1): "st"
        case (_, 2): "nd"
        case (_, 3): "rd"
        default: "th"
        }
        return "\(place)\(ending)"
    }

    /// "5:35", for the distance that kind of workout is paced by. A ride is told by its speed, "28.4".
    public static func pace(_ effort: MedalEffort, kind: MedalKind) -> String {
        unit(kind).figure(effort.raceSeconds / effort.metres * 1_000)
    }

    private static func unit(_ kind: MedalKind) -> PaceUnit {
        switch kind {
        case .running, .walking: .perKilometre
        case .rowing: .per500Metres
        case .swimming: .per100Metres
        case .outdoorCycling, .indoorCycling: .kilometresPerHour
        }
    }

    /// "5:35 /km", "1:52 /500 m", "28.4 km/h".
    public static func paceWithUnit(_ effort: MedalEffort, kind: MedalKind) -> String {
        pace(effort, kind: kind) + " " + unit(kind).unit
    }

    static func inSentence(_ metres: Double, kind: MedalKind) -> String {
        switch metres {
        case 21_097.5: "a half marathon"
        case 42_195: "a marathon"
        default: distance(metres, kind: kind)
        }
    }

    private static func ordinal(_ place: Int) -> String {
        ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth"][min(max(place, 1), 10) - 1]
    }
}
