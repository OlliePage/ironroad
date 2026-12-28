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
        case .fastest: rank(win)
        }
    }

    /// The story in one line with the distance, for a wrist: "6 km, up from bronze".
    public static func short(_ win: MedalWin, kind: MedalKind) -> String {
        let story = switch win.story {
        case .first: "your first medal"
        case .upFrom(let place, let medal): "up from \(medal?.rawValue ?? ordinal(place))"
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
