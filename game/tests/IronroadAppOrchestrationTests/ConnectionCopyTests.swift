import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("Connection copy")
struct ConnectionCopyTests {
    @Test("Every fixed line passes the display copy policy")
    func policy() {
        for text in ConnectionCopy.staticCopy {
            #expect(DisplayCopyPolicy.violations(in: text).isEmpty, "\(text)")
        }
    }

    @Test("What is said of signing in and out names the device, and passes the policy", arguments: ["iPhone", "iPad"])
    func signInOnEachDevice(device: String) {
        for text in [ConnectionCopy.signInReplaceHint(on: device), ConnectionCopy.signOutTitle(on: device), ConnectionCopy.joinAsNewHint(on: device),
                     ConnectionCopy.signInEnded(on: device), ConnectionCopy.signInUnsentHint(on: device),
                     ConnectionCopy.signInUnsentElsewhere(on: device)] {
            #expect(text.contains("this \(device)") || text.contains("This \(device)"))
            #expect(DisplayCopyPolicy.violations(in: text).isEmpty, "\(text)")
        }
        #expect(ConnectionCopy.signOutTitle(on: device).contains("Watch") == (device == "iPhone"))
    }

    @Test("Before somebody else's place is taken, the question says who plays here and what would be lost")
    func question() {
        let both = ConnectionCopy.Question(on: "iPhone", isConnected: true, losesUnsent: true)
        #expect(both.title == ConnectionCopy.replaceTitle && both.action == ConnectionCopy.replaceAction)
        #expect(both.lines == [ConnectionCopy.signInReplaceHint(on: "iPhone"), ConnectionCopy.signInUnsentHint(on: "iPhone")])
        #expect(ConnectionCopy.Question(on: "iPhone", isConnected: true, losesUnsent: false).lines == [both.lines[0]])
        let signedOut = ConnectionCopy.Question(on: "iPhone", isConnected: false, losesUnsent: true)
        #expect(signedOut.title == ConnectionCopy.startCleanTitle && signedOut.lines == [both.lines[1]])
    }

    @Test("The hint names what a setup code looks like")
    func hint() {
        #expect(ConnectionCopy.setupCodeHint.contains("IRONROAD1"))
    }

    @Test("Sign-in prompts follow the account page through the visible Settings rows")
    func signInDirections() throws {
        let path = SettingsList.phonePath(to: .connection)
        let first = try #require(path.first)
        #expect(SettingsList().pages.contains(first))
        let route = (["Settings"] + path.map(\.rowTitle)).joined(separator: " → ")
        for text in [ConnectionCopy.notConnected, ConnectionCopy.notSignedIn,
                     ConnectionCopy.needsFullAccess(to: "rub lamps"),
                     ConnectionCopy.signInUnsentElsewhere(on: "iPad"),
                     ServerReadFailure.unauthorised.trainingHistoryMessage] {
            #expect(text.contains(route), "\(text)")
            #expect(!text.lowercased().contains("key"))
        }
        #expect(ConnectionCopy.notSignedInOnWatch.contains("Settings → \(ConnectionCopy.watchConnectionTitle)"))
        #expect(!ConnectionCopy.notSignedInOnWatch.contains(route))
    }
}
