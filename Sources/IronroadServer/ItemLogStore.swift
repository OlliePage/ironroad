import Foundation
import IronroadCore

/// `GET /item-log`: the OSRS-style "what have I obtained?" log
/// (`it-collection-log`, re-briefed 2026-09-22). Read-only, like
/// `SkillPetStore` and the old `CollectionLogStore` — an item, once found, is
/// never un-found, so there is no "mark complete" affordance and no write
/// side.
public protocol ItemLogStore: Sendable {
    func itemLog(for user: UserID) async throws -> ItemLogPayload
}
