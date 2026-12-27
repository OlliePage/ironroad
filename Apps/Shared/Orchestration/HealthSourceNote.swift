import Foundation

/// What an iPad says about where its Apple Health data comes from. The Watch
/// and the iPhone write to Health; an iPad reads what iCloud has brought it.
/// An iPhone says nothing, because its own Health is where the data starts.
public enum HealthSourceNote {
    /// Beside a Health switch that is still off.
    public static func beforeTurningOn(device: String) -> String? {
        device == "iPad" ? "This iPad reads the Health data of the Apple Account signed in to it." : nil
    }

    /// When a Health switch is on and the newest thing it has read is more
    /// than a day old, or there is none.
    public static func nothingRecent(device: String, newest: Date?, now: Date) -> String? {
        guard device == "iPad", newest.map({ now.timeIntervalSince($0) > 86_400 }) ?? true else { return nil }
        return "Workouts and sleep from your Watch or iPhone come through iCloud and can take a while. If nothing arrives, check Settings → your name → iCloud → Health on both devices."
    }
}
