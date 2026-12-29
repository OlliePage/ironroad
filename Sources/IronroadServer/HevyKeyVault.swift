import Crypto
import Foundation
import IronroadCore

/// The key to a player's whole Hevy account, for the moments the server has it
/// open. It does not print itself, and `HevyKeyVault` is the only place one is
/// kept. The empty mirror is for `dump`, which looks inside a value.
public struct HevyKey: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// Only for the header of a call to Hevy, and for sealing.
    public let text: String

    /// Nil for what cannot be a key. It becomes a header, so nothing outside
    /// plain letters, digits and marks may be in it.
    public init?(_ pasted: String) {
        let text = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (8...256).contains(text.utf8.count), text.utf8.allSatisfy({ (0x21...0x7e).contains($0) }) else { return nil }
        self.text = text
    }

    public var description: String { "<redacted Hevy key>" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}

/// Seals players' Hevy keys for the database, and opens them again. The secret
/// is a setting of the server's (`HEVY_KEY_ENCRYPTION_KEY_BASE64`), so a copy of
/// the database by itself opens nobody's Hevy.
public struct HevyKeyVault: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public static let secretBytes = 32
    /// How a key is sealed. A later way takes another number.
    private static let format = 1

    private let sealing: SymmetricKey
    private let marking: SymmetricKey

    /// Nil unless the secret is exactly as long as it must be.
    public init?(secret: Data) {
        guard secret.count == Self.secretBytes else { return nil }
        // One secret, and a key of its own for each use.
        func key(_ use: String) -> SymmetricKey {
            HKDF<Crypto.SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: secret), info: Data("ironroad hevy key \(use)".utf8),
                                   outputByteCount: 32)
        }
        sealing = key("sealing")
        marking = key("fingerprint")
    }

    /// Sealed for one player: the same bytes in another player's row do not open.
    func seal(_ key: HevyKey, for user: UserID) throws -> Data {
        let box = try AES.GCM.seal(Data(key.text.utf8), using: sealing, authenticating: Self.label(user))
        guard let sealed = box.combined else { throw CryptoKitError.incorrectParameterSize }
        return sealed
    }

    /// Nil for anything that does not open: another player's row, a changed
    /// secret or a damaged one. The player is asked for the key again.
    func open(_ sealed: Data, for user: UserID) -> HevyKey? {
        guard let box = try? AES.GCM.SealedBox(combined: sealed),
              let opened = try? AES.GCM.open(box, using: sealing, authenticating: Self.label(user)) else { return nil }
        return HevyKey(String(decoding: opened, as: UTF8.self))
    }

    /// The same for the same key, whoever gives it, so that two players cannot
    /// share one. Nobody can work back from it, or make it without the secret.
    func fingerprint(of key: HevyKey) -> String {
        HMAC<Crypto.SHA256>.authenticationCode(for: Data(key.text.utf8), using: marking).map { String(format: "%02x", $0) }.joined()
    }

    private static func label(_ user: UserID) -> Data { Data("ironroad hevy key|\(format)|\(user.rawValue)".utf8) }

    public var description: String { "<redacted secret for Hevy keys>" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}
