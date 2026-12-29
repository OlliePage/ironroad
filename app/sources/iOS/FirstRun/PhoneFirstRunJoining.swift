import Foundation

/// What asking Apple came to.
enum FirstRunSignInResult: Equatable {
    case letIn
    case waiting([String])
    /// The player closed Apple's sheet; nothing is said.
    case cancelled
    /// The server is letting nobody new in.
    case turnedAway(String)
    case failed(String)
}

/// Signing in to one server as the first run does it.
@MainActor
struct FirstRunJoining {
    let world: ServerWorld
    let settings: ConnectionSettings
    let signIn: PhoneSignIn

    /// Signed in there, rather than connected to anything at all.
    var isIn: Bool {
        settings.isSignedIn && settings.configuration != nil
            && ServerWorld.world(matching: settings.serverURLString) == world
    }

    var waitingWords: [String]? { signIn.waitingWords(for: world) }

    func ask() async -> FirstRunSignInResult {
        var outcome = await signIn.signIn(to: world)
        if signIn.losesUnsent {
            await signIn.keepCurrentConnection()
            return .failed(ConnectionCopy.signInUnsentElsewhere(on: DeviceWords.kind))
        }
        // Only Settings starts this over a connection, and says there that the
        // phone changes server.
        if outcome == .replacesSomebody { outcome = signIn.replace() }
        switch outcome {
        case .signedIn: return .letIn
        case .waiting(let words): return .waiting(words)
        case .cancelled, .replacesSomebody: return .cancelled
        case .shut(let message): return .turnedAway(message)
        case .failed(let message): return .failed(message)
        }
    }
}
