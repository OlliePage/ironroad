import IronroadCore

/// The Watch's words for putting gear on, taking it off, drinking and looking
/// at finds. What the server says about any of them is shown in its own words,
/// and what stops them on the way is in `WatchActionCopy`.
public enum WatchGearCopy {
    public static let wear = "Wear"
    public static let takeOff = "Take off"
    /// On the button, from the tap until what is worn has been read again.
    public static let sending = "Sending…"
    public static let whatCounts = OutfitCopy.whatCounts
    public static let noFinds = "No saved finds here yet."
    /// In its place when the list could not be read: there may be some.
    public static let findsNotRead = "Your finds couldn't be read. Refresh to try again."

    static let all = [wear, takeOff, sending, whatCounts, noFinds, findsNotRead]

    /// Registers this table under `watchGear`, the same way
    /// `FightCopy.registerDisplayStrings()` registers the fight's lines.
    public static func registerDisplayStrings() {
        DisplayCopyRegistry.register(context: "watchGear") { all }
    }
}
