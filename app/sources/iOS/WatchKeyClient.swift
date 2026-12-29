import CryptoKit
import Foundation

/// The server and the iPhone's full key: what a Watch key is made with, and
/// ended with.
struct WatchKeyConnection: Codable, Sendable, Equatable {
    let url: URL
    let appWriteKey: String
    /// Whose keys these are: the name this iPhone keeps that player's files under.
    let player: String

    static func == (one: Self, other: Self) -> Bool { one.url == other.url && one.appWriteKey == other.appWriteKey }

    /// The server keeps one Watch key for each player, so making one with
    /// either of these ends the other's. The player's name holds the address,
    /// however it was typed: `https://host/` is the server `https://host` is.
    func isSamePlayer(as other: Self) -> Bool {
        self == other || (player == other.player && (url == other.url || player != RecoveryEnergyScopeIdentity.unconfigured))
    }

    /// Says whether it is the same connection without holding the key again.
    var fingerprint: String {
        SHA256.hash(data: Data("\(url.absoluteString)\n\(appWriteKey)".utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

extension WatchKeyConnection: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    var description: String { "<redacted connection>" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [:]) }
}

/// Asks the server to make the Watch's key, or to end it. Only the iPhone's
/// full key may, so this is not in `app/sources/Shared`.
struct WatchKeyClient: Sendable {
    enum Made: Sendable {
        case key(String)
        /// 404: a server without Watch keys, or with them switched off.
        case notOffered
        /// The full key itself is not known. Nothing was made.
        case refused
        /// Busy, unreadable or no signal: one may have been made. Ask again later.
        case noKey
    }

    enum Ended: Sendable {
        case ended, notOffered
        /// The full key itself is no longer known.
        case refused
        /// Answered, but not ended: busy, or not taking this full key while
        /// signing in is switched off, which may be for good.
        case putOff
        case noAnswer
    }

    private struct Reply: Decodable {
        let schemaVersion: Int
        let watchKey: String
    }

    let connection: WatchKeyConnection
    let transport: SkillsAPIClient.Transport

    func make() async -> Made {
        guard let (data, status) = await send("POST") else { return .noKey }
        switch status {
        case 200:
            guard let reply = try? JSONDecoder().decode(Reply.self, from: data), reply.schemaVersion == 1,
                  WatchGrant.isWatchKey(reply.watchKey) else { return .noKey }
            return .key(reply.watchKey)
        case 404: return .notOffered
        case 401: return .refused
        default: return .noKey
        }
    }

    func end() async -> Ended {
        switch await send("DELETE")?.status {
        case 204: .ended
        case 404: .notOffered
        case 401: .refused
        case nil: .noAnswer
        default: .putOff
        }
    }

    private func send(_ method: String) async -> (data: Data, status: Int)? {
        var request = URLRequest(url: connection.url.appendingPathComponent("watch").appendingPathComponent("key"))
        request.httpMethod = method
        request.setValue(connection.appWriteKey, forHTTPHeaderField: "Authorization")
        // The Watch may be waiting for this answer, and gives up on a slow iPhone.
        request.timeoutInterval = 15
        guard let (data, response) = try? await transport(request),
              let status = (response as? HTTPURLResponse)?.statusCode else { return nil }
        return (data, status)
    }
}
