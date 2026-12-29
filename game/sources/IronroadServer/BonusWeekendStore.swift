import Foundation
import IronroadCore

public protocol BonusWeekendStore: Sendable {
    func live(at date: Date) async throws -> BonusWeekend?
    func recordStart(at date: Date, for user: UserID) async throws
}
