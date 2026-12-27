/// What the phone says about connecting: the one-paste setup code in
/// Settings › Connection, the prompt every unconnected screen shows, and the
/// one sentence for every action a read-only setup code cannot take (in
/// place of a dozen variations naming the "app write key"). Kept in one
/// place so the vocabulary test can hold all of it to the rule that no
/// screen names a training action.
public enum ConnectionCopy {
    public static let setupCodeHeader = "Setup code"
    public static let setupCodeHint = "Paste the setup code you were given. It starts with IRONROAD1."
    public static let setupCodeField = "Paste a setup code"
    public static let setupCodeConnect = "Connect"
    public static let connectedProduction = "Connected to Ironroad."
    public static let connectedTest = "Connected to the test world."
    public static let connectedOther = "Connected to your server."
    public static let notConnectedYet = "Not connected yet."
    public static let connectProduction = "Connect to Ironroad"
    public static let connectTest = "Connect to the test world"
    public static let bundledConnectionUnreadable = "This build's connection could not be read."
    public static let replaceTitle = "Replace your current connection?"
    public static let replaceAction = "Replace connection"
    public static let replaceHint = "Your current connection stays in place until you confirm."
    public static let readOnlyCode = "This code can show your progress but cannot change anything, so lamps, drops and Health XP stay locked. Ask for a full setup code to unlock them."

    public static let promptTitle = "NOT CONNECTED"
    public static let promptAction = "CONNECT"

    public static let staticCopy = [setupCodeHeader, setupCodeHint, setupCodeField, setupCodeConnect,
                                    connectedProduction, connectedTest, connectedOther, notConnectedYet,
                                    connectProduction, connectTest, bundledConnectionUnreadable,
                                    replaceTitle, replaceAction, replaceHint, readOnlyCode,
                                    promptTitle, promptAction]

    /// What a page says before there is a connection. An iPad has its own
    /// Settings, so it does not send the player to the iPhone's.
    public static func notConnected(on device: String) -> String {
        "Ironroad isn't connected yet. Add your setup code in Settings → Connection\(device == "iPad" ? "" : " on iPhone")."
    }

    public static func needsFullAccess(to action: String) -> String {
        "To \(action), reconnect with a full setup code in Settings → Connection."
    }
}
