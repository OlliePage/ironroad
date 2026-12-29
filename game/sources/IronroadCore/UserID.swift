import Foundation

/// Who a row, request or calculation belongs to.
///
/// Ironroad serves exactly one person today and `UserID.owner` is the only
/// value in existence. This type exists so that fact lives in one constant
/// rather than being assumed by every query, table and route in the system.
/// Adding real accounts later becomes a change to who supplies the value,
/// not a change to what reads it.
///
/// The raw value reaches SQL predicates, so it is constrained to a safe
/// alphabet at construction and never validated again downstream.
public struct UserID: Sendable, Hashable, Codable, CustomStringConvertible {
    public enum ValidationError: Error, Equatable {
        case empty
        case tooLong
        case unsupportedCharacters
    }

    public static let maximumLength = 64

    private static let allowed = Set(
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_"
    )

    public let rawValue: String

    public init(_ rawValue: String) throws {
        guard !rawValue.isEmpty else { throw ValidationError.empty }
        guard rawValue.count <= Self.maximumLength else { throw ValidationError.tooLong }
        guard rawValue.allSatisfy(Self.allowed.contains) else {
            throw ValidationError.unsupportedCharacters
        }
        self.rawValue = rawValue
    }

    /// The single account this deployment serves.
    ///
    /// This value is persisted in every user-scoped row. It must never change:
    /// altering it orphans every award, workout and item the owner has earned.
    public static let owner = UserID(unchecked: "owner")

    /// Bypasses validation for compile-time constants known to be safe.
    private init(unchecked rawValue: String) {
        self.rawValue = rawValue
    }

    public var description: String { rawValue }

    /// Decoding runs the same validation as `init`. A wire value is not a
    /// trusted source, and an unvalidated one would reach a SQL predicate.
    public init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        try self.init(raw)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
