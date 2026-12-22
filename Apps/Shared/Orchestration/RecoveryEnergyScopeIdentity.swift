import Foundation
#if canImport(CryptoKit)
    import CryptoKit
#endif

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

    public static func make(baseURL: URL?, readKey: String) -> String {
        let credential = readKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !credential.isEmpty,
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

        return "\(scheme)://\(host)\(port)\(path)#credential-\(digest(credential))"
    }

    private static func digest(_ value: String) -> String {
        #if canImport(CryptoKit)
            return SHA256.hash(data: Data(value.utf8))
                .map { String(format: "%02x", $0) }
                .joined()
        #else
            // Linux builds use this target only for pure policy tests. Apple
            // app builds always take the SHA-256 path above.
            var hash: UInt64 = 14_695_981_039_346_656_037
            for byte in value.utf8 {
                hash ^= UInt64(byte)
                hash &*= 1_099_511_628_211
            }
            return String(hash, radix: 16)
        #endif
    }
}
