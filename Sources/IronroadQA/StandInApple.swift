import CryptoExtras
import Foundation
import IronroadServer
import Logging

/// Signs notes as Apple does, for made-up people, so that signing in can be
/// tried on the test server without an iPhone or an Apple Account.
///
/// Its key is made when the server starts, is never saved, and never leaves
/// this type, and it signs only for a person whose identifier begins `test.`.
/// No real one does, so it cannot sign as anybody real. The live server's
/// program holds none of this: `StandInAppleStaysHereTests` checks.
public struct StandInApple: Sendable {
    public enum Refusal: Error, Sendable, Equatable {
        case notMadeUp
        case badNonce
    }

    private static let minutesANoteLasts = 10
    /// Less than `ApplePublicKeys` allows for the whole answer, so that when
    /// Apple does not answer there is still time to give the stand-in's own key.
    private static let applesTimeLimit: Duration = .seconds(3)

    private let keyID = "test-\(UUID().uuidString.lowercased())"
    private let privateKey: _RSA.Signing.PrivateKey

    public init() throws { privateKey = try _RSA.Signing.PrivateKey(keySize: .bits2048) }

    // MARK: A note

    private struct Header: Encodable {
        let kid: String
        let alg = "RS256"
    }

    private struct Claims: Encodable {
        let iss = "https://appleid.apple.com"
        let aud = "uk.co.ollie.ironroad"
        let exp: Int
        let iat: Int
        let sub: String
        let nonce: String
        let nonceSupported = true

        enum CodingKeys: String, CodingKey {
            case iss, aud, exp, iat, sub, nonce
            case nonceSupported = "nonce_supported"
        }
    }

    /// - Parameters:
    ///   - nonce: Signed exactly as given, as Apple does. The phone works it out
    ///     from the server's address and the nonce that came with its ticket.
    ///   - realNow: The real time and not the test server's own, because that is
    ///     what a note's expiry is held against.
    public func note(for subject: String, nonce: String, at realNow: Date = Date()) throws -> String {
        guard subject.wholeMatch(of: #/test\.[A-Za-z0-9._-]{1,64}/#) != nil else { throw Refusal.notMadeUp }
        guard nonce.wholeMatch(of: #/[A-Za-z0-9._-]{1,128}/#) != nil else { throw Refusal.badNonce }
        let now = Int(realNow.timeIntervalSince1970)
        let claims = Claims(exp: now + Self.minutesANoteLasts * 60, iat: now, sub: subject, nonce: nonce)
        let signed = try [JSONEncoder().encode(Header(kid: keyID)), JSONEncoder().encode(claims)]
            .map { Base64URL.encode($0) }.joined(separator: ".")
        // RS256, which is what Apple uses. See `AppleNoteCheck`.
        let signature = try privateKey.signature(for: Data(signed.utf8), padding: .insecurePKCS1v1_5)
        return "\(signed).\(Base64URL.encode(signature.rawRepresentation))"
    }

    // MARK: Its public key

    /// Apple's own keys with the stand-in's added, so that a real iPhone can sign
    /// in on the test server too.
    ///
    /// When Apple does not answer, the stand-in's key is given alone, because the
    /// made-up people should not need Apple. A real note is refused until the
    /// next time the server asks, which is when one next arrives.
    public func transport(
        beside apple: @escaping ApplePublicKeys.Transport, logger: Logger
    ) -> ApplePublicKeys.Transport {
        { request in
            var keys: [[String: Any]] = []
            do {
                let answer = try await apple(ApplePublicKeys.Request(
                    url: request.url, followsRedirects: request.followsRedirects, timeLimit: Self.applesTimeLimit,
                    maximumBodyBytes: request.maximumBodyBytes))
                let list = try JSONSerialization.jsonObject(with: answer.body) as? [String: Any]
                if answer.status == 200, let apples = list?["keys"] as? [[String: Any]] { keys = apples }
            } catch {
                try Task.checkCancellation()
            }
            if keys.isEmpty { logger.warning("Apple gave no keys, so only made-up people can sign in") }
            let numbers = try privateKey.publicKey.getKeyPrimitives()
            // Last, because the first key of a name is the one that is kept.
            keys.append(["kty": "RSA", "use": "sig", "alg": "RS256", "kid": keyID,
                         "n": Base64URL.encode(numbers.modulus), "e": Base64URL.encode(numbers.publicExponent)])
            return ApplePublicKeys.Response(status: 200, body: try JSONSerialization.data(withJSONObject: ["keys": keys]))
        }
    }
}
