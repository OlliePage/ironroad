import CryptoKit
import Foundation
import Security

/// The key that a player's own iPhone and iPad share, and nobody else has. The
/// iPhone makes it when "Heart rate on your iPad" is turned on, and iCloud
/// Keychain brings it to the player's other devices. Ironroad's server never
/// sees it. Each player has one of their own, so a family's shared iPad reads
/// only the heart of the player signed in on it.
@MainActor
struct NearbyKeys {
    /// Nil where there is none, and before the device is first unlocked. It is
    /// asked each time, because another device may have changed it since.
    var read: (_ player: String) -> SymmetricKey?
    /// The one there is, or a new one. Nil when the Keychain will not keep it.
    var make: (_ player: String) -> SymmetricKey?
    /// Gone from every device.
    var delete: (_ player: String) -> Void

    static let keychain = NearbyKeys(read: Keychain.read, make: Keychain.make, delete: Keychain.delete)

    @MainActor
    private enum Keychain {
        private static func item(_ player: String) -> [CFString: Any] {
            [kSecClass: kSecClassGenericPassword,
             kSecAttrService: "uk.co.ollie.ironroad.nearby-heart",
             kSecAttrAccount: SHA256.hash(data: Data(player.utf8)).map { String(format: "%02x", $0) }.joined(),
             kSecAttrSynchronizable: true]
        }

        static func read(_ player: String) -> SymmetricKey? {
            var query = item(player), found: CFTypeRef?
            query[kSecReturnData] = true
            guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data, data.count == 32 else { return nil }
            return SymmetricKey(data: data)
        }

        static func make(_ player: String) -> SymmetricKey? {
            if let there = read(player) { return there }
            // One that is there and is no key would stand in the new one's way.
            delete(player)
            let key = SymmetricKey(size: .bits256)
            var new = item(player)
            new[kSecValueData] = key.withUnsafeBytes { Data($0) }
            // The iPhone may be locked in a pocket when the iPad calls.
            new[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(new as CFDictionary, nil)
            return read(player)
        }

        static func delete(_ player: String) { SecItemDelete(item(player) as CFDictionary) }
    }
}
