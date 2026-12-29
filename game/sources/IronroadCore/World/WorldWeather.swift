extension WorldRegion {
    /// §4.6: the region's weather on one civil day, counted from 1970-01-01 in
    /// the player's own calendar. Drawn, so it is the same for the whole day
    /// and in every replay of it.
    public func weather(onDay day: Int) -> String {
        func u(_ skill: String) -> Int { WorldGenerator.u(levels[WorldRegistry.skillIndex(skill)]) }
        let wet = WorldMath.floorDiv(u("endurance") + u("conditioning"), 2)
        let weights = WorldRegistry.weatherStates.map { state in
            switch state {
            case "drizzle", "rain": 1000 + wet
            case "mist": 1000 + wet + WorldMath.floorDiv(u("prayer"), 2)
            case "wind": 1000 + WorldMath.floorDiv(u("endurance"), 2)
            default: 1000
            }
        }
        // Every weight is at least 1000, so the draw cannot throw.
        return WorldRegistry.weatherStates[try! WorldStreams(region: self).drawWeighted("weather", weights, day)]
    }
}

public enum WorldLight {
    /// §2.5: the light by the player's local hour (0–23). Rain makes a storm
    /// of any light but night.
    public static func rig(atHour hour: Int, weather: String) -> String {
        let rig = switch hour {
        case 5..<8: "dawn"
        case 8..<17: "day"
        case 17..<20: "dusk"
        default: "night"
        }
        return weather == "rain" && rig != "night" ? "storm" : rig
    }
}
