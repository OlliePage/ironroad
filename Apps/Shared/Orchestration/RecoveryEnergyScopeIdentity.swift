import Foundation
import IronroadCore

/// Which player a connection belongs to, for one signed in with Apple.
///
/// Every sign-in makes new keys, so a key cannot name a player's files. The
/// server sends this tag with them, and it never changes. The shared keys have
/// no tag: their own hash is the name, as it always was, and for the owner the
/// server's tag is that same hash.
public enum AccountTag {
    /// How the server begins every key it makes for one player.
    static let personalKeyPrefix = "irk1_"

    public static func isPersonal(_ readKey: String) -> Bool {
        readKey.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix(personalKeyPrefix)
    }

    /// 64 lower-case hex digits, exactly as the server writes it.
    public static func isWellFormed(_ tag: String) -> Bool {
        tag.utf8.count == 64 && tag.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    /// The tag that counts for this key: none for a shared key, so one left
    /// over from an earlier sign-in can never name its files.
    public static func effective(_ tag: String?, for readKey: String) -> String? {
        guard isPersonal(readKey), let tag, isWellFormed(tag) else { return nil }
        return tag
    }

    /// False for a player's own key without its tag, perhaps saved by an older
    /// build. That means "sign in again", never a new player.
    public static func isComplete(readKey: String, tag: String?) -> Bool {
        !isPersonal(readKey) || effective(tag, for: readKey) != nil
    }
}

/// A stable, non-secret identity for Energy's local ledger and outbox.
///
/// The endpoint alone is insufficient: changing the saved read credential is
/// an account-scope transition everywhere else in the app. Including a digest
/// of that credential prevents an old account's pending XP attestations from
/// being submitted after such a transition without putting the secret itself
/// in a filename or UserDefaults.
public enum RecoveryEnergyScopeIdentity {
    /// No server and key to name an account by: nothing is connected yet, or
    /// this launch could not read the saved connection.
    public static let unconfigured = "unconfigured"

    /// The app asks `ConnectionSettings.accountScope`, which has the tag to hand;
    /// `PlayerFileNameScanTests` keeps it that way.
    public static func make(baseURL: URL?, readKey: String, accountTag: String? = nil) -> String {
        let credential = readKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !credential.isEmpty,
              AccountTag.isComplete(readKey: credential, tag: accountTag),
              let baseURL,
              let rawScheme = baseURL.scheme,
              let rawHost = baseURL.host
        else { return unconfigured }

        let scheme = rawScheme.lowercased()
        let host = rawHost.lowercased()
        let port: String
        switch (scheme, baseURL.port) {
        case ("https", 443), ("http", 80), (_, nil):
            port = ""
        case (_, let value?):
            port = ":\(value)"
        }

        var path = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)?
            .percentEncodedPath ?? baseURL.path
        while path.count > 1, path.hasSuffix("/") {
            path.removeLast()
        }
        if path == "/" { path = "" }

        let name = AccountTag.effective(accountTag, for: credential)
            ?? SHA256.hexDigest(Array(credential.utf8))

        return "\(scheme)://\(host)\(port)\(path)#credential-\(name)"
    }

    /// The server's address in an account's name, which its other players share.
    public static func server(of scope: String) -> String {
        String(scope.prefix(while: { $0 != "#" }))
    }
}
