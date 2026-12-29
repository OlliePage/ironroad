import CryptoExtras
import Foundation
import Logging

/// The public keys Apple signs its notes with
/// (`docs/superpowers/specs/2026-12-22-sign-in-design.md`, section 1).
///
/// They live in memory only, never on disk and never in the source. Nothing
/// runs on a timer: a set more than a day old is replaced when someone next
/// signs in.
///
/// **Transport is injected, not owned**, for the reason `DevServerClient`
/// gives: this target has no HTTP client.
public actor ApplePublicKeys {
    /// The one call this makes. The transport has to keep to these limits. The
    /// time limit is also enforced here, over the whole answer, because an HTTP
    /// client may stop counting once an answer begins. The status and the size
    /// are checked when it arrives. Only the transport can refuse a redirect:
    /// one that was followed cannot be seen from here.
    public struct Request: Sendable, Equatable {
        public let url: URL
        public let followsRedirects: Bool
        public let timeLimit: Duration
        public let maximumBodyBytes: Int

        public init(url: URL, followsRedirects: Bool, timeLimit: Duration, maximumBodyBytes: Int) {
            self.url = url
            self.followsRedirects = followsRedirects
            self.timeLimit = timeLimit
            self.maximumBodyBytes = maximumBodyBytes
        }
    }

    public struct Response: Sendable {
        public let status: Int
        public let body: Data

        public init(status: Int, body: Data) {
            self.status = status
            self.body = body
        }
    }

    /// Performs the request, and gives up when cancelled. Anything that stops an
    /// answer coming back throws.
    public typealias Transport = @Sendable (Request) async throws -> Response

    private static let request = Request(
        url: URL(string: "https://appleid.apple.com/auth/keys")!,
        followsRedirects: false,
        timeLimit: .seconds(5),
        maximumBodyBytes: 64 * 1024
    )

    private static let minimumKeyBits = 2048
    private static let refreshInterval: TimeInterval = 24 * 60 * 60
    private static let longestUse: TimeInterval = 7 * 24 * 60 * 60
    private static let restAfterFailure: TimeInterval = 30
    private static let unknownKeyInterval: TimeInterval = 5 * 60

    private let transport: Transport
    private let realClock: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    private let logger: Logger

    private var keySet: (keys: [String: _RSA.Signing.PublicKey], fetchedAt: Date)?
    private var fetchInFlight: Task<Bool, Never>?
    private var failedAt: Date?
    private var unknownKeyAskedAt: Date?

    /// - Parameters:
    ///   - realClock: The real time, even on the test server, whose own clock is
    ///     moved ahead on purpose.
    ///   - sleep: Counts out the time limit.
    public init(
        transport: @escaping Transport,
        realClock: @escaping @Sendable () -> Date = Date.init,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        logger: Logger = Logger(label: "ironroad.sign-in")
    ) {
        self.transport = transport
        self.realClock = realClock
        self.sleep = sleep
        self.logger = logger
    }

    /// Whether a note could be checked now, fetching the keys first if they are
    /// due. Asked before a ticket is handed out, so that nobody is sent to
    /// Apple's sheet for nothing.
    public func isReady() async -> Bool {
        _ = await refreshIfDue()
        return usableKeys != nil
    }

    /// The key Apple calls `id`.
    ///
    /// - Throws: `.key` when Apple has just said it has no such key, and
    ///   `.appleUnreachable` when that cannot be known yet.
    func key(for id: String) async throws(SignInFailure) -> _RSA.Signing.PublicKey {
        var isCurrent = await refreshIfDue()
        if let keys = usableKeys, keys[id] == nil, !isCurrent {
            // Apple changes its keys without notice, so this may be a new one.
            isCurrent = await fetch(forUnknownKey: true)
        }
        guard let keys = usableKeys else { throw .appleUnreachable }
        if let key = keys[id] { return key }
        throw isCurrent ? .key : .appleUnreachable
    }

    private var usableKeys: [String: _RSA.Signing.PublicKey]? {
        guard let keySet, isWithin(Self.longestUse, of: keySet.fetchedAt) else { return nil }
        return keySet.keys
    }

    /// True when this brought in a new set.
    private func refreshIfDue() async -> Bool {
        if let keySet, isWithin(Self.refreshInterval, of: keySet.fetchedAt) { return false }
        return await fetch()
    }

    /// Every reason not to ask Apple is here. A caller who arrives while a
    /// fetch is under way waits for that one and shares its answer.
    private func fetch(forUnknownKey: Bool = false) async -> Bool {
        if let fetchInFlight { return await fetchInFlight.value }
        if isWithin(Self.restAfterFailure, of: failedAt) { return false }
        if forUnknownKey {
            if isWithin(Self.unknownKeyInterval, of: unknownKeyAskedAt) { return false }
            unknownKeyAskedAt = realClock()
        }
        // Not part of the caller's own task, so one who gives up does not end
        // the fetch for the others.
        let task = Task { await load() }
        fetchInFlight = task
        return await task.value
    }

    private func load() async -> Bool {
        defer { fetchInFlight = nil }
        do {
            guard let response = try await answerInTime() else { return failed("too slow") }
            guard response.status == 200 else { return failed("status \(response.status)") }
            guard response.body.count <= Self.request.maximumBodyBytes else { return failed("too large") }
            let keys = Self.usableKeys(in: response.body)
            guard !keys.isEmpty else { return failed("no usable key") }
            keySet = (keys, realClock())
            return true
        } catch {
            return failed(String(describing: error))
        }
    }

    /// Apple's answer, or nil if the whole of it is not here by the time limit.
    ///
    /// The call races the limit, and the loser is cancelled. It is not waited
    /// for, which is why this is no task group: a call that took no notice would
    /// hold up every sign-in for as long as it lasted.
    private func answerInTime() async throws -> Response? {
        let (answers, race) = AsyncThrowingStream.makeStream(of: Response.self)
        let call = Task { [transport] in
            do { race.yield(try await transport(Self.request)) } catch { race.finish(throwing: error) }
        }
        let limit = Task { [sleep] in
            try? await sleep(Self.request.timeLimit)
            race.finish()
        }
        defer {
            call.cancel()
            limit.cancel()
        }
        for try await answer in answers { return answer }
        return nil
    }

    /// The set already held, if any, is left as it is.
    private func failed(_ detail: String) -> Bool {
        failedAt = realClock()
        logger.warning("Could not fetch Apple's public keys", metadata: ["detail": .string(detail)])
        return false
    }

    /// Whether `date` was less than `interval` ago. A time still to come does
    /// not count, so a clock that is put back holds nothing in place.
    private func isWithin(_ interval: TimeInterval, of date: Date?) -> Bool {
        guard let date else { return false }
        return (0..<interval).contains(realClock().timeIntervalSince(date))
    }

    // MARK: - Reading Apple's list

    private struct List: Decodable {
        let keys: [Entry]

        /// An entry that does not have all of these as text is no use here. It
        /// is left out by itself, so an odd one never costs the others.
        struct Entry: Decodable {
            struct Fields: Decodable { let kty, use, kid, n, e: String }
            let fields: Fields?

            init(from decoder: any Decoder) { fields = try? Fields(from: decoder) }
        }
    }

    /// The RSA signing keys that are long enough, by the name Apple gives them.
    private static func usableKeys(in body: Data) -> [String: _RSA.Signing.PublicKey] {
        guard let list = try? JSONDecoder().decode(List.self, from: body) else { return [:] }
        var keys: [String: _RSA.Signing.PublicKey] = [:]
        for entry in list.keys.compactMap(\.fields) where entry.kty == "RSA" && entry.use == "sig" {
            guard keys[entry.kid] == nil,
                  let modulus = Base64URL.decode(entry.n), let exponent = Base64URL.decode(entry.e),
                  let key = try? _RSA.Signing.PublicKey(n: modulus, e: exponent),
                  key.keySizeInBits >= minimumKeyBits
            else { continue }
            keys[entry.kid] = key
        }
        return keys
    }
}
