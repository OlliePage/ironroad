/// What the app says about connecting: signing in with Apple in
/// Settings › Connection, the setup code under Developer settings, the prompt every unconnected screen shows, and the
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
    /// A link leads to Ironroad or its test world, and to nobody else's server.
    public static let linkElsewhere = "That link is for another server, so nothing has changed. To use it, paste its setup code here."
    public static let replaceTitle = "Replace your current connection?"
    public static let replaceAction = "Replace connection"
    public static let replaceHint = "Your current connection stays in place until you confirm."
    public static let readOnlyCode = "This code can show your progress but cannot change anything, so lamps, drops and Health XP stay locked. Sign in with Apple to unlock them."

    public static let signInWaiting = "You are on the list. Tell Ollie these words, then tap the button again once you are let in."
    public static let signedIn = "Signed in with Apple."
    public static let signOut = "Sign out"
    public static let signOutHint = "Your progress stays safe. Sign in again to carry on."
    public static let joinAsNew = "Play as a new player"
    public static let signInEndedOnWatch = "Sign in again, here or on your iPhone."
    public static let signInHintOnWatch = "Sign in here to play without your iPhone. It stays signed in as well."
    public static let signOutHintOnWatch = "Only this Watch signs out. It still follows your iPhone while that is connected."
    public static let signInTestWorld = "This signs in to the test world."

    public static let promptTitle = "NOT CONNECTED"
    public static let promptAction = "CONNECT"

    public static let staticCopy = [setupCodeHeader, setupCodeHint, setupCodeField, setupCodeConnect,
                                    connectedProduction, connectedTest, connectedOther, notConnectedYet, notConnected,
                                    connectProduction, connectTest, bundledConnectionUnreadable, linkElsewhere,
                                    replaceTitle, replaceAction, replaceHint, readOnlyCode,
                                    signInWaiting, signedIn,
                                    signOut, signOutHint, joinAsNew, signInEndedOnWatch,
                                    signInHintOnWatch, signOutHintOnWatch, signInTestWorld,
                                    promptTitle, promptAction]

    public static func signInReplaceHint(on device: String) -> String {
        "Someone else plays on this \(device) now. Their progress stays safe on the server."
    }

    public static func joinAsNewHint(on device: String) -> String {
        "See what a new player sees, from the welcome to level 1. Once you are let in, this \(device) plays in the test world. To go back, choose your own server here and tap \(SettingsCopy.saveConnection)."
    }

    /// Only an iPhone passes its connection to a Watch.
    public static func signOutTitle(on device: String) -> String {
        "Sign out of this \(device)\(device == "iPad" ? "" : " and its Watch")?"
    }

    /// The server ended this sign-in, or knows nothing of it.
    public static func signInEnded(on device: String) -> String {
        "This \(device) was signed out. Sign in again to carry on."
    }

    /// What a page says before there is a connection, on any device.
    public static let notConnected = "Ironroad isn't connected yet. Sign in with Apple in Settings → Connection."

    public static func needsFullAccess(to action: String) -> String {
        "To \(action), sign in with Apple in Settings → Connection."
    }
}
