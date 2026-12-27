import Foundation

/// base64url without padding: how a signed note, a published key and a sign-in
/// ticket spell their bytes (RFC 4648, section 5).
public enum Base64URL {
    public static func encode(_ bytes: some Sequence<UInt8>) -> String {
        Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Reads what `encode` writes and nothing else. Foundation also takes
    /// padding and ignores spare bits at the end, which would let one value be
    /// written many ways.
    static func decode(_ text: some StringProtocol) -> Data? {
        let base64 = text
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let padding = String(repeating: "=", count: (4 - base64.utf8.count % 4) % 4)
        guard let data = Data(base64Encoded: base64 + padding), encode(data) == text else { return nil }
        return data
    }
}
