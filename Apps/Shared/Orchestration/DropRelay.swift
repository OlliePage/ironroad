import Foundation
import IronroadCore

/// A Watch's request that the iPhone open one loot box or clue casket. Unlike
/// a lamp's it needs no operation ID: a box is opened once whoever asks, and the
/// server answers a repeat with the same items, so asking again after a lost
/// reply is safe.
public struct DropRelayRequest: Codable, Sendable, Equatable {
    public static let messageKey = "dropOpenAction"
    public let dropID: String
    public let readScope: String

    public init(dropID: String, readScope: String) {
        self.dropID = dropID
        self.readScope = readScope
    }

    public func isValid(expectedScope: String) -> Bool {
        readScope == expectedScope && !dropID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var message: [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return [Self.messageKey: data]
    }

    public static func decode(message: [String: Any]) -> DropRelayRequest? {
        guard message.count == 1, let data = message[messageKey] as? Data else { return nil }
        return try? JSONDecoder().decode(DropRelayRequest.self, from: data)
    }
}

/// Why a box did not open from the Watch. The box is shut as far as either
/// device knows, except after `unconfirmed`, when it may have opened.
public enum DropRelayFailure: String, Error, Sendable, Equatable, CaseIterable {
    /// Found out on the Watch, before anything was sent.
    case phoneAway
    case phoneNotReady, connectionChanged, writeNotConfigured
    case notFinal, missing, unauthorised
    case unconfirmed
}

/// What came of a request. A failure travels as a plain string, so one from a
/// newer iPhone still decodes, and then counts as unconfirmed.
public enum DropRelayReply: Codable, Sendable, Equatable {
    public static let replyKey = "dropOpenReply"
    case opened(OpenDropsResponse)
    case failed(String)

    public static func failed(_ failure: DropRelayFailure) -> DropRelayReply { .failed(failure.rawValue) }

    public var message: [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return [Self.replyKey: data]
    }

    /// An iPhone too old to know the request answers with nothing at all.
    public static func decode(reply: [String: Any]) -> DropRelayReply {
        guard let data = reply[replyKey] as? Data, let decoded = try? JSONDecoder().decode(DropRelayReply.self, from: data) else {
            return .failed(.unconfirmed)
        }
        return decoded
    }

    /// The server's own answer, or the failure to put on the page.
    public func response() throws -> OpenDropsResponse {
        switch self {
        case .opened(let response): return response
        case .failed(let reason): throw DropRelayFailure(rawValue: reason) ?? .unconfirmed
        }
    }
}
