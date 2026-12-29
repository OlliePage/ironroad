import Crypto
import Foundation
import Logging

/// Has Apple forget that somebody ever signed in to Ironroad, when they delete
/// their account (`docs/superpowers/specs/2026-12-22-sign-in-design.md`, section 8).
///
/// Apple wants a token for that, and gives one for the code that came with the
/// player's last note. The token is used at once and kept nowhere. Whatever goes
/// wrong here is only answered: the deletion has begun by then and carries on.
public struct AppleRemoval: Sendable {
    /// What the server signs its two requests with. It is made at Apple and used
    /// for nothing else.
    public struct Key: Sendable, Equatable, CustomStringConvertible, CustomReflectable {
        public let teamID: String
        public let keyID: String
        public let privateKeyPEM: String

        /// - Throws: If the private key cannot be read.
        public init(teamID: String, keyID: String, privateKeyPEM: String) throws {
            _ = try P256.Signing.PrivateKey(pemRepresentation: privateKeyPEM)
            (self.teamID, self.keyID, self.privateKeyPEM) = (teamID, keyID, privateKeyPEM)
        }

        public var description: String { "<redacted key for Apple>" }
        public var customMirror: Mirror { Mirror(self, children: [:]) }
    }

    /// One form sent to Apple. It holds secrets, so it does not print itself.
    public struct Form: Sendable, CustomStringConvertible, CustomReflectable {
        public let url: URL
        /// `application/x-www-form-urlencoded`.
        public let body: Data
        public let timeLimit: Duration
        public let maximumAnswerBytes: Int

        public init(url: URL, body: Data, timeLimit: Duration, maximumAnswerBytes: Int) {
            (self.url, self.body, self.timeLimit, self.maximumAnswerBytes) = (url, body, timeLimit, maximumAnswerBytes)
        }

        public var description: String { "<redacted form for \(url.path)>" }
        public var customMirror: Mirror { Mirror(self, children: [:]) }
    }

    /// Sends a form, follows no redirect and gives up when cancelled.
    public typealias Transport = @Sendable (Form) async throws -> ApplePublicKeys.Response

    private static let issuer = "https://appleid.apple.com"
    /// The iPhone's and iPad's bundle id. Only they delete an account.
    private static let client = AppleNoteCheck.audience(of: .iPhone)
    /// For each of the two. The player is waiting for the answer.
    private static let timeLimit: Duration = .seconds(5)

    private let key: Key
    private let transport: Transport
    private let realClock: @Sendable () -> Date
    private let logger: Logger

    /// - Parameter realClock: Apple refuses a signature from the wrong time, and
    ///   the test server's clock is moved ahead on purpose.
    public init(key: Key, transport: @escaping Transport, realClock: @escaping @Sendable () -> Date = { Date() }, logger: Logger) {
        (self.key, self.transport, self.realClock, self.logger) = (key, transport, realClock, logger)
    }

    /// What Apple's codes are made of. Anything else is not sent on.
    static func isCode(_ text: String) -> Bool {
        (1...1024).contains(text.utf8.count) && text.utf8.allSatisfy { (0x21...0x7E).contains($0) }
    }

    /// True once Apple has said yes.
    func remove(code: String) async -> Bool {
        do {
            let secret = try clientSecret()
            let shared = [("client_id", Self.client), ("client_secret", secret)]
            let answer = try await send("/auth/token", shared + [("code", code), ("grant_type", "authorization_code")])
            guard answer.status == 200 else { return failed("no token: status \(answer.status)") }
            struct Tokens: Decodable {
                let refresh_token: String?
                let access_token: String?
            }
            let tokens = try JSONDecoder().decode(Tokens.self, from: answer.body)
            // Either one ends the whole connection. The first lasts, so it is Apple's own suggestion.
            guard let (token, kind) = tokens.refresh_token.map({ ($0, "refresh_token") })
                ?? tokens.access_token.map({ ($0, "access_token") }) else { return failed("no token in the answer") }
            let end = try await send("/auth/revoke", shared + [("token", token), ("token_type_hint", kind)])
            guard end.status == 200 else { return failed("not revoked: status \(end.status)") }
            return true
        } catch {
            // Its type alone: an HTTP client's own words can quote what was sent.
            return failed("\(type(of: error))")
        }
    }

    private func failed(_ detail: String) -> Bool {
        logger.warning("Apple was not told that an account is deleted", metadata: ["detail": .string(detail)])
        return false
    }

    private func send(_ path: String, _ fields: [(String, String)]) async throws -> ApplePublicKeys.Response {
        let body = fields.map { "\($0)=\(Self.escaped($1))" }.joined(separator: "&")
        let form = Form(url: URL(string: Self.issuer + path)!, body: Data(body.utf8), timeLimit: Self.timeLimit,
                        maximumAnswerBytes: 64 * 1024)
        return try await withThrowingTaskGroup(of: ApplePublicKeys.Response.self) { group in
            group.addTask { try await transport(form) }
            group.addTask {
                try await Task.sleep(for: Self.timeLimit)
                throw TooSlow()
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }

    private struct TooSlow: Error {}

    private static func escaped(_ text: String) -> String {
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return text.addingPercentEncoding(withAllowedCharacters: plain) ?? ""
    }

    /// Apple's "client secret": who is asking, signed with our key and good for
    /// five minutes.
    private func clientSecret() throws -> String {
        struct Header: Encodable {
            let alg = "ES256"
            let kid: String
        }
        struct Claims: Encodable {
            let iss: String
            let iat, exp: Int
            let aud: String
            let sub: String
        }
        let now = Int(realClock().timeIntervalSince1970)
        let signed = try [
            JSONEncoder().encode(Header(kid: key.keyID)),
            JSONEncoder().encode(Claims(iss: key.teamID, iat: now, exp: now + 5 * 60, aud: Self.issuer, sub: Self.client))
        ].map { Base64URL.encode($0) }.joined(separator: ".")
        let signature = try P256.Signing.PrivateKey(pemRepresentation: key.privateKeyPEM).signature(for: Data(signed.utf8))
        return "\(signed).\(Base64URL.encode(signature.rawRepresentation))"
    }
}
