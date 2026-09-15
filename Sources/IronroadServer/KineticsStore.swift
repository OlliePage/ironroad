import IronroadCore

public protocol KineticsStore: Sendable {
    func wallet(for user: UserID) async throws -> KineticsWallet
}
