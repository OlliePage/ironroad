import Foundation
import IronroadCore

/// What the app says of a player's own Hevy: Settings › Connectors, and the
/// welcome where it needs more than a yes.
public enum HevyConnectionCopy {
    public static let intro = "Give Ironroad a key and all you do in Hevy counts."
    public static let stepCopy = "Copy your key from Hevy", stepPaste = "Paste it here"
    public static let onlyPro = "Hevy only gives keys to Pro members."
    /// Its row in Connectors: on, not connected yet, and refused.
    public static let counts = "All you do in Hevy counts", everyLift = "Every lift you log there", wantsNewKey = "It wants a new key"
    public static let bringIn = "Bring in from Hevy", offKeeps = "Off keeps everything you have earned"
    public static let refused = "Hevy no longer takes your key. Paste a new one to carry on. Nothing you have earned is lost."
    public static let openPage = "Open your key page in Hevy"
    public static let field = "Paste your Hevy key"
    public static let connect = "Connect Hevy"
    public static let connecting = "Asking Hevy…"
    public static let replace = "Use another key"
    public static let remove = "Remove my key"
    public static let removeTitle = "Stop reading your Hevy?"
    public static let removeHint = "Your key is deleted now. All you have earned stays."

    /// Stands in for the newest workout of a Hevy account with none in it.
    public static let nothingYet = "Nothing in it yet"
    public static let nextCounts = "What you do next counts"

    /// On Home, in the latest workout's place, for a player who has none yet.
    public static let reading = "READING YOUR HEVY"
    public static let readingWhy = "What you did last counts if it is under two weeks old."
    public static let silent = "HEVY ISN'T ANSWERING"

    public static let keyRefused = "Hevy did not take that key. Copy the whole key and paste it again."
    public static let notAnswering = "Hevy did not answer, so your key was not saved. Try again in a minute."
    public static let inUse = "That Hevy account already belongs to another player."
    public static let tooMany = "That was a lot of tries. Try again in ten minutes."
    public static let notTaken = "Hevy cannot be connected here yet."
    public static let noSignal = "Ironroad did not answer. Check your signal and try again."
    public static let signInFirst = ConnectionCopy.needsFullAccess(to: "connect Hevy")

    public static let staticCopy = [intro, stepCopy, stepPaste, onlyPro, counts, everyLift, wantsNewKey, bringIn, offKeeps, refused, openPage, field, connect, connecting, replace, remove, removeTitle,
                                    removeHint, nothingYet, nextCounts, reading, readingWhy, silent, keyRefused, notAnswering, inUse, tooMany, notTaken,
                                    noSignal, signInFirst]

    public static func connected(since date: Date?) -> String {
        guard let date else { return "Connected. All you do in Hevy counts." }
        return "Connected since \(date.formatted(.dateTime.day().month(.wide))). All you do in Hevy counts."
    }

    public static func words(for refusal: HevyConnectionRefusal) -> String {
        switch refusal {
        case .notAKey, .refusedByHevy: keyRefused
        case .hevyNotAnswering: notAnswering
        case .inUse: inUse
        case .tooMany: tooMany
        case .notTaken, .ownersIsASetting: notTaken
        }
    }
}

extension WorkoutSyncPayload {
    /// The player's Hevy is being read for the one session from before Ironroad
    /// that counts, or that session is being scored.
    public var isBringingFirstSession: Bool {
        configured && failureCode == nil && (bootstrapCompletedAt == nil || queuedCount + processingCount > 0)
    }
}
