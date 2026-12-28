/// The words of a run's panel on the Lock Screen that are not figures. They are
/// a table of their own because the panel's extension has this file and not
/// `RunCopy`, which registers them.
public enum RunPanelCopy {
    public static let kilometres = "km", heart = "Heart", pace = "Pace", speed = "km/h", time = "Time", paused = "Paused"
    /// Nobody has written to the panel for some minutes.
    public static let openToCarryOn = "Open Ironroad to carry on"

    static let all = [kilometres, heart, pace, speed, time, paused, openToCarryOn]
}
