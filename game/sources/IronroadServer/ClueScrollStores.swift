import Foundation
import IronroadCore

/// Read side of clue scrolls (`GET /quests`, `it-quests`). Issuing a scroll
/// from a winning session roll, and judging every active scroll against a
/// new workout, both happen inside `WorkoutScoreStore`'s score commit — the
/// same transaction the trace and every other drop write into. Nothing
/// behind this protocol issues, judges or credits a reward; it only reads
/// what the commit already wrote, the same split `SessionDropStore` uses.
public protocol ClueScrollStore: Sendable {
    func quests(at date: Date, for user: UserID) async throws -> QuestsPayload
}
