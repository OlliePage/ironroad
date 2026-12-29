import Foundation
import IronroadServer

/// Generates the five credentials `ironroad-qa reset` writes to a fresh
/// `qa.env` — the webhook secret, the read key, the app write key, the
/// notification write key and the content-publish key — so a freshly
/// installed rig never asks the
/// operator to invent a "long random value" by hand.
///
/// `NOTIFICATION_WRITE_API_KEY` is generated here, but it is never *rotated*,
/// and the difference is the whole point. Two mechanisms guarantee it, and
/// neither is this type's own doing:
/// - `reset` writes `qa.env` only when no `qa.env` exists at all (see
///   `ResetCommand`'s Step 3, which prints "already exists; left untouched."
///   otherwise), so generating a value here can only ever fill an absence,
///   never overwrite a credential the app or Watch already holds.
/// - `QAEnvironmentFile.merge` copies file values in only `where merged[key]
///   == nil`, so an operator who provisions this key as a real environment
///   variable still wins over whatever sits in `qa.env`.
///
/// It was previously left ungenerated on the reasoning that regenerating it
/// would rotate a held credential. That rationale is sound for rotation, but
/// it was implemented as "never generate", which is a different claim: after
/// production made this key an unconditional requirement, a genuinely fresh
/// `reset` wrote a `qa.env` whose server could not boot at all until the
/// operator hand-provisioned a credential the rig had not told them about.
/// Absence of a key is not the same fact as presence of a key worth
/// protecting. `BODY_MASS_KG`
/// is not a credential at all — it comes from the caller, since a guessed
/// mass would mis-score every bodyweight fixture while looking successful
/// (see `ResetCommand`'s own documentation for that rule enforced live).
public struct QACredentials: Sendable, Equatable {

    /// Every constant `QACredentials` uses, so a caller can retune token
    /// length or the webhook secret's prefix without editing this type.
    public struct Constants: Sendable, Equatable {
        /// Bytes of entropy per generated token, before hex encoding — 24
        /// bytes become 48 hex characters, comfortably clearing
        /// `ServerConfiguration.fromEnvironment`'s 32-character floor with
        /// margin to spare should that floor ever rise.
        public var tokenBytes: Int
        /// Prepended to the webhook secret's token —
        /// `WebhookAuthenticator.validateSecretStrength` strips exactly this
        /// prefix before checking the token underneath it, and
        /// `ServerConfiguration.fromEnvironment` sends the whole string,
        /// prefix included, as the literal `Authorization` header value Hevy
        /// must echo back.
        public var webhookSecretPrefix: String

        public init(
            tokenBytes: Int = 24,
            webhookSecretPrefix: String = "Bearer "
        ) {
            self.tokenBytes = tokenBytes
            self.webhookSecretPrefix = webhookSecretPrefix
        }

        public static let `default` = Constants()
    }

    /// The hex digits `randomHexToken` renders each byte into — always
    /// lower-case, matching this type's own documented contract and the form
    /// every other identifier in this rig uses (`FixtureReplay.mintID()`'s
    /// lower-cased UUIDs, `QAEnvironmentFile`'s `SCREAMING_SNAKE_CASE` keys
    /// aside).
    private static let hexDigits = Array("0123456789abcdef")

    public let webhookSecret: String
    public let readAPIKey: String
    public let appWriteAPIKey: String
    public let notificationWriteAPIKey: String
    /// `CONTENT_PUBLISH_API_KEY` (Task 7): generated here for the same
    /// reason `notificationWriteAPIKey` is — production makes it optional,
    /// but a fresh QA rig should be able to exercise `content.py publish`
    /// against it without an operator hand-provisioning a key first.
    public let contentPublishAPIKey: String

    private init(
        webhookSecret: String,
        readAPIKey: String,
        appWriteAPIKey: String,
        notificationWriteAPIKey: String,
        contentPublishAPIKey: String
    ) {
        self.webhookSecret = webhookSecret
        self.readAPIKey = readAPIKey
        self.appWriteAPIKey = appWriteAPIKey
        self.notificationWriteAPIKey = notificationWriteAPIKey
        self.contentPublishAPIKey = contentPublishAPIKey
    }

    /// Generates four independent random tokens from `SystemRandomNumberGenerator`
    /// — Swift's own CSPRNG, the same source `UUID()` itself draws from — and
    /// checks the result against the exact rules `ServerConfiguration.fromEnvironment`
    /// will apply to it before ever returning it, rather than letting a
    /// misconfigured `constants.tokenBytes` (this type's one exposed knob)
    /// produce a `qa.env` that looks written successfully and only fails,
    /// confusingly, the next time the QA server tries to boot from it.
    ///
    /// `precondition` rather than `throws`: an insufficient `tokenBytes` is a
    /// caller-supplied configuration mistake, not a runtime condition `reset`
    /// could sensibly recover from or a state a correctly configured caller
    /// can ever reach — the default (24 bytes, 48 hex characters) clears
    /// every check here with a wide margin, so this can only fire if
    /// `Constants` was deliberately weakened.
    public static func generate(constants: Constants = .default) -> QACredentials {
        var generator = SystemRandomNumberGenerator()
        let webhookSecret = constants.webhookSecretPrefix
            + randomHexToken(bytes: constants.tokenBytes, using: &generator)
        let readAPIKey = randomHexToken(bytes: constants.tokenBytes, using: &generator)
        let appWriteAPIKey = randomHexToken(bytes: constants.tokenBytes, using: &generator)
        let notificationWriteAPIKey = randomHexToken(bytes: constants.tokenBytes, using: &generator)
        let contentPublishAPIKey = randomHexToken(bytes: constants.tokenBytes, using: &generator)

        let strengthProblems = WebhookAuthenticator.validateSecretStrength(webhookSecret)
        precondition(
            strengthProblems.isEmpty,
            "QACredentials.generate produced a webhook secret production's own strength check "
                + "rejects (\(strengthProblems.joined(separator: " "))) — increase Constants.tokenBytes."
        )
        for (name, key) in [
            ("readAPIKey", readAPIKey),
            ("appWriteAPIKey", appWriteAPIKey),
            ("notificationWriteAPIKey", notificationWriteAPIKey),
            ("contentPublishAPIKey", contentPublishAPIKey)
        ] {
            precondition(
                meetsCredentialFloor(key),
                "QACredentials.generate produced a \(name) too weak for "
                    + "ServerConfiguration.fromEnvironment's own floor (32 characters, 8 distinct) "
                    + "— increase Constants.tokenBytes."
            )
        }

        return QACredentials(
            webhookSecret: webhookSecret,
            readAPIKey: readAPIKey,
            appWriteAPIKey: appWriteAPIKey,
            notificationWriteAPIKey: notificationWriteAPIKey,
            contentPublishAPIKey: contentPublishAPIKey
        )
    }

    /// Whether `value` meets `ServerConfiguration.fromEnvironment`'s own
    /// floor for `READ_API_KEY`/`APP_WRITE_API_KEY` (32 characters, 8
    /// distinct) — extracted out of `generate()`'s own body so this one
    /// rule has a single definition, directly callable with a failing
    /// input, rather than reachable only by crashing the process through
    /// `generate()`'s `precondition` above.
    ///
    /// This exists because of a real test-quality defect (Task 24 review):
    /// two tests once asserted this same rule by calling it through
    /// `generate()`'s *output* — but a default `Constants` can never trip
    /// the precondition above, so those two tests could only ever crash the
    /// process, never observe a `false` and fail cleanly. `QACredentialsTests`
    /// now calls this function directly, with both a value that satisfies it
    /// and one that does not, so the rule itself is provably capable of
    /// failing.
    static func meetsCredentialFloor(_ value: String) -> Bool {
        value.count >= 32 && Set(value).count >= 8
    }

    /// The five lines `ironroad-qa reset` writes to a fresh `qa.env`.
    /// `bodyMassKilograms` is taken verbatim from the caller — see the
    /// type's own documentation for why this type never invents one.
    public func environmentValues(bodyMassKilograms: String) -> [String: String] {
        [
            "HEVY_WEBHOOK_SECRET": webhookSecret,
            "READ_API_KEY": readAPIKey,
            "APP_WRITE_API_KEY": appWriteAPIKey,
            "NOTIFICATION_WRITE_API_KEY": notificationWriteAPIKey,
            "CONTENT_PUBLISH_API_KEY": contentPublishAPIKey,
            "BODY_MASS_KG": bodyMassKilograms
        ]
    }

    /// `bytes` random bytes from `generator`, rendered as lower-case hex —
    /// `bytes * 2` characters, never using `String(format:)` (unreliable
    /// formatting behaviour on Linux for some `Foundation` builds) so this
    /// runs identically on Darwin and Linux.
    private static func randomHexToken<G: RandomNumberGenerator>(bytes: Int, using generator: inout G) -> String {
        var token = String()
        token.reserveCapacity(bytes * 2)
        for _ in 0..<bytes {
            let byte = UInt8.random(in: .min ... .max, using: &generator)
            token.append(hexDigits[Int(byte >> 4)])
            token.append(hexDigits[Int(byte & 0x0F)])
        }
        return token
    }
}
