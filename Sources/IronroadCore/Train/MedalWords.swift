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

    /// "Second fastest of 10".
    public static func rank(_ win: MedalWin) -> String {
        let place = win.medal == .gold ? "Fastest" : ordinal(win.medal.place).capitalized + " fastest"
        return "\(place) of \(win.workouts)"
    }

    /// "5:35", for the distance that kind of workout is paced by. A ride is told by its speed, "28.4".
    public static func pace(_ effort: MedalEffort, kind: MedalKind) -> String {
        let speed = effort.metres / effort.raceSeconds
        return switch kind {
        case .running, .walking: DiaryFormat.clock(seconds: 1_000 / speed)
        case .rowing: DiaryFormat.clock(seconds: 500 / speed)
        case .swimming: DiaryFormat.clock(seconds: 100 / speed)
        case .outdoorCycling, .indoorCycling: DiaryFormat.trimmed(speed * 3.6, maximumDecimals: 1)
        }
    }

    /// "5:35 /km", "1:52 /500 m", "28.4 km/h".
    public static func paceWithUnit(_ effort: MedalEffort, kind: MedalKind) -> String {
        let unit = switch kind {
        case .running, .walking: "/km"
        case .rowing: "/500 m"
        case .swimming: "/100 m"
        case .outdoorCycling, .indoorCycling: "km/h"
        }
        return pace(effort, kind: kind) + " " + unit
    }

    private static func inSentence(_ metres: Double, kind: MedalKind) -> String {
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
