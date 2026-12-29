import CryptoKit
import Foundation
import IronroadCore

/// How a player's iPad and Watch come to hold one key, so that no iPhone is needed in the gym. The iPad makes it, iCloud
/// Keychain takes it to the iPhone, and the iPhone hands it to the Watch once, at home. Until then nobody is asked for Bluetooth.
@MainActor
struct NearbyWatchKey {
    var keys = NearbyKeys.watch
    /// There when the iPhone has handed the key to a Watch. It opens nothing.
    var handed = NearbyKeys.watchHasIt

    /// What travels beside the Watch's connection.
    nonisolated static let contextKey = "nearbyWatchKey", contextPlayer = "nearbyWatchPlayer"

    /// The iPad's: the key, once a Watch has it too. It makes one the first time, and iCloud needs a while.
    func onPad(_ player: String) -> SymmetricKey? {
        guard player != RecoveryEnergyScopeIdentity.unconfigured, let key = keys.make(player), handed.read(player) != nil else { return nil }
        return key
    }

    /// The iPhone's: what to hand on. Nothing for a player who has no iPad.
    func toHand(_ player: String) -> [String: Any] {
        guard let key = keys.read(player) else { return [:] }
        return [Self.contextKey: key.withUnsafeBytes { Data($0) }, Self.contextPlayer: BesideState.mark(of: player)]
    }

    func wasHanded(_ player: String) { if handed.read(player) == nil { _ = handed.make(player) } }

    func delete(_ player: String) {
        keys.delete(player)
        handed.delete(player)
    }

    /// What came to the Watch, and whose it is.
    struct Handed: Sendable {
        let key: Data
        let player: String

        init?(_ context: [String: Any]) {
            guard let key = context[NearbyWatchKey.contextKey] as? Data, key.count == 32,
                  let player = context[NearbyWatchKey.contextPlayer] as? String else { return nil }
            (self.key, self.player) = (key, player)
        }
    }
}
