import Foundation
import IronroadCore

/// A Watch's request that the iPhone rub one lamp. The operation ID is made
/// once on the Watch and reused for every retry, and the server request ID
/// is derived from it, so a lost reply or a duplicate delivery resolves to
/// the same server request (which the server replays) instead of a new spend.
public struct LampRelayRequest: Codable, Sendable, Equatable {
    public static let messageKey = "lampSpendAction"
    public let operationID: String
    public let readScope: String
    public let itemID: String
    public let skill: Skill
    public let quantity: Int

    public init(operationID: String, readScope: String, itemID: String, skill: Skill, quantity: Int) {
        self.operationID = operationID
        self.readScope = readScope
        self.itemID = itemID
        self.skill = skill
        self.quantity = quantity
    }

    public var serverRequestID: String { LampSpendConstants.requestIDPrefix + operationID }

    public func isValid(expectedScope: String) -> Bool {
        readScope == expectedScope
            && quantity == 1
            && UUID(uuidString: operationID) != nil
            && operationID == operationID.lowercased()
            && LampGrade(itemID: ItemID(rawValue: itemID)) != nil
            && LampSpendConstants.isValidRequestID(serverRequestID)
    }

    public var message: [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return [Self.messageKey: data]
    }

    public static func decode(message: [String: Any]) -> LampRelayRequest? {
        guard message.count == 1, let data = message[messageKey] as? Data else { return nil }
        return try? JSONDecoder().decode(LampRelayRequest.self, from: data)
    }
}

/// Why the iPhone sent nothing. The reply keeps the reason as a plain string,
/// so an iPhone with a reason this Watch does not know still decodes; any
/// unknown reason is treated as the account having changed.
public enum LampRelayNotAccepted: String, Sendable, Equatable, CaseIterable {
    case busy, recoveryBlocked, writeNotConfigured, phoneNotReady, connectionChanged

    public init(reason: String) { self = Self(rawValue: reason) ?? .connectionChanged }
}

/// What the iPhone knows after handling a relay request. `notAccepted` is
/// sent only when nothing reached the server; anything uncertain is
/// `pending`, including a reply the Watch cannot read.
public enum LampRelayReply: Codable, Sendable, Equatable {
    public static let replyKey = "lampSpendReply"
    case notAccepted(String)
    case pending
    case refused
    case confirmed(LampSpendResponse)

    public static func notAccepted(_ reason: LampRelayNotAccepted) -> LampRelayReply { .notAccepted(reason.rawValue) }

    public var message: [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return [Self.replyKey: data]
    }

    public static func decode(reply: [String: Any]) -> LampRelayReply {
        guard let data = reply[replyKey] as? Data, let decoded = try? JSONDecoder().decode(LampRelayReply.self, from: data) else {
            return .pending
        }
        return decoded
    }
}
