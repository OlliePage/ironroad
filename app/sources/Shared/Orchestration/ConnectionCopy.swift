/// What the app says about connecting: signing in with Apple in
/// Settings › Connectors › Apple account, the setup code under Developer settings, the prompt every unconnected screen shows, and the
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
    public static let startCleanTitle = "Sign in as somebody new?"
    public static let startCleanAction = "Sign in"
    public static let replaceHint = "Your current connection stays in place until you confirm."
    public static let readOnlyCode = "This code can show your progress but cannot change anything, so lamps, drops and Health XP stay locked. Sign in with Apple to unlock them."

    public static let signInWaiting = "You are on the list. Tell Ollie these words, then tap the button again once you are let in."
    public static let signedIn = "Signed in with Apple."
    public static let signOut = "Sign out"
    public static let signOutHint = "Your progress stays safe. Sign in again to carry on."
    public static let deleteAccount = "Delete my account"
    public static let deleteTitle = "Delete your Ironroad account?"
    public static let deleteHint = "Everything Ironroad keeps about you is deleted for good: your levels and items, all you have lifted and run, and your weight. It can't be brought back. What is in Apple Health or Hevy stays there. Apple will ask you to sign in once more."
    public static let deleteAction = "Delete for good"
    public static let deleted = "Your account is deleted, and nothing of it is left here. The server clears the rest within a day, and its safety copies within 30 days. If you also played on another iPhone or iPad, delete Ironroad there too."
    /// Apple's own list, for when the server could not take Ironroad off it.
    public static let deletedAtApple = "If your Apple Account still lists Ironroad, you can take it off: open the Settings app, tap your name, then Sign in with Apple, then Ironroad."
    public static let joinAsNew = "Play as a new player"
    public static let signInEndedOnWatch = "Sign in again, here or on your iPhone."
    public static let signInHintOnWatch = "Sign in here to play without your iPhone. It stays signed in as well."
    public static let signOutHintOnWatch = "Only this Watch signs out. It still follows your iPhone while that is connected."
    /// Beside an iPhone that is connected as somebody else, or to the other world.
    public static let keepsToItsOwnSignIn = "Your iPhone plays as somebody else, so this Watch takes nothing from it. Sign out here to follow your iPhone."
    public static let signInTestWorld = "This signs in to the test world."

    public static let promptTitle = "NOT CONNECTED"
    public static let promptAction = "CONNECT"

    public static let staticCopy = [setupCodeHeader, setupCodeHint, setupCodeField, setupCodeConnect,
                                    connectedProduction, connectedTest, connectedOther, notConnectedYet, notConnected,
                                    connectProduction, connectTest, bundledConnectionUnreadable,
                                    replaceTitle, replaceAction, replaceHint, startCleanTitle, startCleanAction, readOnlyCode,
                                    signInWaiting, signedIn,
                                    signOut, signOutHint, joinAsNew, signInEndedOnWatch,
                                    deleteAccount, deleteTitle, deleteHint, deleteAction, deleted, deletedAtApple,
                                    signInHintOnWatch, signOutHintOnWatch, keepsToItsOwnSignIn, signInTestWorld,
                                    promptTitle, promptAction, notSignedIn, notSignedInOnWatch]

    public static func signInReplaceHint(on device: String) -> String {
        "Someone else plays on this \(device) now. Their progress stays safe on the server."
    }

    public static func signInUnsentHint(on device: String) -> String {
        "Something the last player did on this \(device) was never sent to the server. If you go on, it is lost."
    }

    /// The welcome has nowhere to ask, so it sends the player to Settings.
    public static func signInUnsentElsewhere(on device: String) -> String {
        "Something the last player did on this \(device) was never sent. To go on, sign in from \(signInPath)."
    }

    /// Asked before a sign-in takes somebody else's place on a device.
    public struct Question: Sendable, Equatable {
        public let title: String
        public let lines: [String]
        public let action: String

        public init(on device: String, isConnected: Bool, losesUnsent: Bool) {
            title = isConnected ? replaceTitle : startCleanTitle
            lines = (isConnected ? [signInReplaceHint(on: device)] : []) + (losesUnsent ? [signInUnsentHint(on: device)] : [])
            action = isConnected ? replaceAction : startCleanAction
        }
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

    /// The Watch has its own Settings list. On iPhone and iPad the same
    /// account page can move with its parent in Settings.
    public static let watchConnectionTitle = "Connection details"
    static let watchSignInPath = "Settings → \(watchConnectionTitle)"
    #if os(watchOS)
    static let signInPath = watchSignInPath
    #else
    static let signInPath = (["Settings"] + SettingsPage.connection.path.map(\.title)).joined(separator: " → ")
    #endif
    static let signInDirections = "Sign in with Apple in \(signInPath)."

    /// What a page says before there is a connection, on any device.
    public static let notConnected = "Ironroad isn't connected yet. \(signInDirections)"

    /// The server knows nobody by what this device sent: it never signed in, or
    /// it is still on the shared keys, which have gone.
    public static let notSignedIn = "You're not signed in. \(signInDirections)"
    public static let notSignedInOnWatch = "You're not signed in. Sign in with Apple in \(watchSignInPath) or on your iPhone."

    public static func needsFullAccess(to action: String) -> String {
        "To \(action), sign in with Apple in \(signInPath)."
    }
}
