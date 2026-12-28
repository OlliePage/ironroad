import Foundation

/// One thing to paste.
///
/// Connecting a phone used to mean typing a server address and then pasting
/// three separate keys, one field at a time, each long and each
/// indistinguishable from the others. No app anyone actually uses asks that
/// (Ollie, 2026-09-07). A setup code carries all four in a single string, so
/// the owner pastes once and the fields fill themselves in.
///
/// **The three keys stay three keys.** They are separate on the wire because
/// least privilege is a real decision: the watch gets the read and
/// notification keys and never the app-write one. This only changes how they
/// travel to the phone, never what they are or what they can do.
///
/// **A setup code is a credential.** It carries every key for one server in
/// plain, recoverable form. Treat it exactly like the keys it contains: it
/// belongs on a clipboard for a few seconds, never in a message, a commit or
/// a screenshot. A `SetupLink`, and the picture of one that a camera reads, hold
/// the same keys: show the picture to the phone in front of you, then delete it.
public enum SetupCode {

    /// The prefix a code carries so it is recognisable on sight and so a
    /// future format can be told apart from this one. Version 1 is
    /// `IRONROAD1.<payload>`, where the payload is base64url without
    /// padding, of a small JSON object.
    public static let prefix = "IRONROAD1."

    /// Why a pasted string is not a usable setup code.
    ///
    /// Each case says what to do about it, because "invalid code" tells the
    /// person holding a phone nothing at all.
    public enum DecodingError: Error, Equatable, CustomStringConvertible {
        case empty
        case wrongFormat
        case truncated
        case unsupportedVersion(Int)
        case missingServerAddress
        case serverAddressNotHTTPS
        case missingAccessKey

        public var description: String {
            switch self {
            case .empty:
                return "Paste a setup code first."
            case .wrongFormat:
                return "That does not look like a setup code. One starts with IRONROAD1."
            case .truncated:
                return "That setup code is incomplete. Copy the whole thing and paste it again."
            case .unsupportedVersion(let version):
                return "That setup code is version \(version); this version of Ironroad "
                    + "reads version 1. Update the app, or make a new code."
            case .missingServerAddress:
                return "That setup code carries no server address."
            case .serverAddressNotHTTPS:
                return "That setup code's server address is not https, so the keys in it "
                    + "would travel in clear text."
            case .missingAccessKey:
                return "That setup code carries no access key, so nothing could be read."
            }
        }
    }

    /// The wire shape. Short names because the code is pasted by a human and
    /// every character is one more chance to truncate it.
    private struct Payload: Codable {
        let v: Int
        let u: String
        let r: String
        let a: String?
        let n: String?
        /// Only beside one player's own key, for a made-up player on the test
        /// server. The script makes codes from the shared keys, which have none.
        let t: String?
    }

    /// Builds the code for one server's credentials.
    public static func encode(_ credentials: ServerWorldCredentials) throws -> String {
        let payload = Payload(
            v: 1,
            u: credentials.urlString.trimmingCharacters(in: .whitespacesAndNewlines),
            r: credentials.readKey.trimmingCharacters(in: .whitespacesAndNewlines),
            a: emptyToNil(credentials.appWriteKey),
            n: emptyToNil(credentials.notificationWriteKey),
            t: AccountTag.effective(credentials.accountTag, for: credentials.readKey)
        )
        let encoder = JSONEncoder()
        // `.withoutEscapingSlashes` is load-bearing, not cosmetic: without
        // it Swift writes the address as `https:\/\/...` while every other
        // JSON writer does not, so a code built on the Mac would differ byte
        // for byte from one built in the app. `.sortedKeys` fixes the key
        // order for the same reason. `SetupCodeTests` pins both against a
        // vector from tools/connection/setup_code.py.
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return prefix + base64URL(try encoder.encode(payload))
    }

    /// Reads a pasted code.
    ///
    /// Deliberately forgiving about how it arrives and strict about what it
    /// contains. A paste picks up spaces, newlines and sometimes a line break
    /// in the middle, and none of that changes what the code says; a code
    /// without an access key, or one pointing at plain HTTP, is refused with
    /// a reason rather than half-applied.
    public static func decode(_ pasted: String) throws -> ServerWorldCredentials {
        // Every kind of whitespace, not just the ends: a code that wrapped
        // in a message arrives with a newline through the middle of it.
        let cleaned = pasted.filter { !$0.isWhitespace }
        guard !cleaned.isEmpty else { throw DecodingError.empty }

        // The prefix is matched case-insensitively because iOS capitalises
        // what it thinks is the start of a sentence.
        guard cleaned.count > prefix.count,
              cleaned.prefix(prefix.count).lowercased() == prefix.lowercased()
        else { throw DecodingError.wrongFormat }

        let body = String(cleaned.dropFirst(prefix.count))
        guard let data = data(fromBase64URL: body) else {
            throw DecodingError.truncated
        }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data) else {
            // Valid base64 that is not this object is nearly always a code
            // that lost its tail in the copy.
            throw DecodingError.truncated
        }
        guard payload.v == 1 else {
            throw DecodingError.unsupportedVersion(payload.v)
        }

        let url = payload.u.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else { throw DecodingError.missingServerAddress }
        guard url.lowercased().hasPrefix("https://") else {
            throw DecodingError.serverAddressNotHTTPS
        }
        let readKey = payload.r.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !readKey.isEmpty else { throw DecodingError.missingAccessKey }

        return ServerWorldCredentials(
            urlString: url,
            readKey: readKey,
            appWriteKey: payload.a ?? "",
            notificationWriteKey: payload.n ?? "",
            accountTag: AccountTag.effective(payload.t, for: readKey)
        )
    }

    /// Whether a string is worth trying to decode, so the paste field can
    /// offer itself without judging what is in the pasteboard.
    public static func looksLikeACode(_ candidate: String) -> Bool {
        let cleaned = candidate.filter { !$0.isWhitespace }
        return cleaned.count > prefix.count
            && cleaned.prefix(prefix.count).lowercased() == prefix.lowercased()
    }

    private static func emptyToNil(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// base64url without padding: `+/` become `-_`, and `=` is dropped. Plain
    /// base64 would be mangled by anything that treats the code as part of a
    /// URL, and the padding is the character most often lost to a
    /// double-click selection.
    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func data(fromBase64URL string: String) -> Data? {
        var base64 = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        // Restore the padding base64URL drops.
        let remainder = base64.count % 4
        if remainder == 1 { return nil }  // no valid base64 has this length
        if remainder > 0 {
            base64.append(String(repeating: "=", count: 4 - remainder))
        }
        return Data(base64Encoded: base64)
    }
}
