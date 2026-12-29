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

    static let keychain = kept("uk.co.ollie.ironroad.nearby-heart")
    /// The one that an iPad and a Watch share (`NearbyWatchKey`), and word that the Watch has it.
    static let watch = kept("uk.co.ollie.ironroad.nearby-watch"), watchHasIt = kept("uk.co.ollie.ironroad.nearby-watch-has-it")

    private static func kept(_ service: String) -> NearbyKeys {
        NearbyKeys(read: { Keychain.read(service, $0) }, make: { Keychain.make(service, $0) }, delete: { Keychain.delete(service, $0) })
    }

    #if os(watchOS)
        /// The Watch makes none. It keeps the one its iPhone hands it.
        static func keep(_ key: Data, _ player: String) { Keychain.keep("uk.co.ollie.ironroad.nearby-watch", key, player) }
    #endif

    private enum Keychain {
        #if os(watchOS)
            private static let goesToOthers = false
        #else
            private static let goesToOthers = true
        #endif

        private static func item(_ service: String, _ player: String) -> [CFString: Any] {
            [kSecClass: kSecClassGenericPassword,
             kSecAttrService: service,
             kSecAttrAccount: SHA256.hash(data: Data(player.utf8)).map { String(format: "%02x", $0) }.joined(),
             kSecAttrSynchronizable: goesToOthers]
        }

        static func read(_ service: String, _ player: String) -> SymmetricKey? {
            var query = item(service, player), found: CFTypeRef?
            query[kSecReturnData] = true
            guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data, data.count == 32 else { return nil }
            return SymmetricKey(data: data)
        }

        static func make(_ service: String, _ player: String) -> SymmetricKey? {
            if let there = read(service, player) { return there }
            keep(service, SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }, player)
            return read(service, player)
        }

        static func keep(_ service: String, _ key: Data, _ player: String) {
            // One that is there and is no key, or is an old one, would stand in the new one's way.
            delete(service, player)
            var new = item(service, player)
            new[kSecValueData] = key
            // The iPhone may be locked in a pocket when the iPad calls.
            new[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(new as CFDictionary, nil)
        }

        static func delete(_ service: String, _ player: String) { SecItemDelete(item(service, player) as CFDictionary) }
    }
}
