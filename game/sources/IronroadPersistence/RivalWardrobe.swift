import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// One private collection per rival. Hidden copies stay in the collection if
/// a later win replaces them in the same slot. No copy is minted on a retry.
struct RivalWardrobe: Codable {
    private struct Piece: Codable, Equatable {
        let id: String
        // Barbells use equipment_drop. Preserve the exact source copy on return.
        let source: String?
        // Only a settled loss creates this identity. Earlier unmarked copies
        // and the starting outfit can never be claimed on the river.
        var lossID: UUID?
    }

    private struct Hold: Codable {
        let season: Int
        let player, rival: Piece
        let acceptedAt: Date
        let workoutID: UUID?

        func stake(_ status: String, playerXP: Int? = nil, rivalXP: Int? = nil) -> RivalStake {
            RivalStake(season: season, yourItem: player.id, rivalItem: rival.id, status: status,
                       workoutID: workoutID, playerXP: playerXP, rivalXP: rivalXP)
        }
    }

    private var kit = RivalSeason.initialGear.map { Piece(id: $0, source: nil) }
    private var hold: Hold?
    private var last: RivalStake?
    var isLocked: Bool { hold != nil }

    var equipped: [String] {
        var occupied = Set<WornSlot>()
        var worn = [String]()
        for piece in kit.reversed() {
            guard let item = ItemCatalog.item(ItemID(rawValue: piece.id)), let slot = item.slot,
                  !occupied.contains(slot), !(item.twoHanded && occupied.contains(.shield)) else { continue }
            occupied.insert(slot)
            if item.twoHanded { occupied.insert(.shield) }
            worn.append(piece.id)
        }
        return worn.reversed()
    }

    private func available(in db: Database, for user: UserID) throws -> [Piece] {
        let stacks = try bagReadStacks(db, for: user)
        var pieces = stacks.compactMap { stack -> Piece? in
            guard let item = ItemCatalog.item(stack.itemID), item.slot != nil,
                  item.kind == .armour || item.kind == .weapon || item.kind == .cosmetic else { return nil }
            return Piece(id: item.id.rawValue, source: nil)
        }
        // Prefer an unworn spare over the copy in the player's hands.
        let drops = try Row.fetchAll(db, sql: """
            SELECT d.item_id, d.source_workout_id FROM equipment_drop d
            LEFT JOIN recovery_energy_xp_outcome o ON o.user_id = d.user_id AND o.workout_id = d.source_workout_id
            WHERE d.user_id = ? AND d.discarded_at IS NULL AND COALESCE(o.status, 'terminal') <> 'pending'
            ORDER BY d.equipped_at IS NOT NULL, d.acquired_at, d.source_workout_id
            """, arguments: [user.rawValue])
        for copy in drops {
            let id: String = copy["item_id"]
            if EquipmentItemID(rawValue: id) != nil && !pieces.contains(where: { $0.id == id }) {
                pieces.append(Piece(id: id, source: copy["source_workout_id"]))
            }
        }
        return pieces
    }

    /// Deleting the workout that supplied a barbell revokes that exact copy,
    /// even while held. Neither side can win an item that no longer exists.
    mutating func reconcileDrops(in db: Database, at now: Date, for user: UserID) throws -> Bool {
        guard kit.contains(where: { $0.source != nil }) || hold?.player.source != nil || hold?.rival.source != nil else {
            return false
        }
        let sources = try Set(String.fetchAll(db, sql: """
            SELECT source_workout_id FROM equipment_drop WHERE user_id = ? AND discarded_at IS NOT NULL
            """, arguments: [user.rawValue]))
        func revoked(_ piece: Piece) -> Bool {
            if let source = piece.source { return !sources.contains(source) }
            return false
        }
        let count = kit.count
        kit.removeAll(where: revoked)
        guard let held = hold, revoked(held.player) || revoked(held.rival) else { return kit.count != count }
        if !revoked(held.player) { try restore(held.player, in: db, at: now, for: user) }
        if !revoked(held.rival) { kit.append(held.rival) }
        last = held.stake("draw")
        hold = nil
        return true
    }

    func payload(in db: Database, for user: UserID) throws -> RivalWager {
        try RivalWager(available: available(in: db, for: user).map(\.id).sorted(), locked: hold?.stake("locked"), last: last)
    }

    mutating func accept(_ terms: RivalWagerRequest, settings: RivalSettings, season: RivalSeason,
                         in db: Database, at now: Date, for user: UserID) throws {
        // The season and both pieces identify a retry even if a device lost
        // the reply or a rename has advanced the settings revision.
        for existing in [hold?.stake("locked"), last].compactMap({ $0 }) where existing.season == terms.season && existing.workoutID == terms.workoutID {
            guard existing.yourItem == terms.yourItem, existing.rivalItem == terms.rivalItem else { throw RivalError.stale }
            return
        }
        guard settings.revision == terms.revision, season.number == terms.season else { throw RivalError.stale }
        guard settings.state == .active, (terms.workoutID != nil || season.week == 1), hold == nil,
              terms.yourItem != terms.rivalItem, equipped.contains(terms.rivalItem),
              let index = kit.lastIndex(where: { $0.id == terms.rivalItem }),
              let player = try available(in: db, for: user).first(where: { $0.id == terms.yourItem }),
              try fightOpenEncounter(db, for: user) == nil else { throw RivalError.unavailable }

        if let workoutID = terms.workoutID {
            try validateRivalWorkout(workoutID: workoutID, difficulty: settings.difficulty, in: db, at: now, for: user)
        }
        if let source = player.source {
            let worn = try equipmentStateJSON(in: db, for: user)
            try db.execute(sql: """
                UPDATE equipment_drop SET equipped_at = NULL, discarded_at = ?
                WHERE user_id = ? AND item_id = ? AND source_workout_id = ? AND discarded_at IS NULL
                """, arguments: [now.timeIntervalSince1970, user.rawValue, player.id, source])
            guard db.changesCount == 1 else { throw RivalError.stale }
            try recordWornGear(changedFrom: worn, at: now, in: db, for: user)
        } else {
            try bagAdjust(db, item: ItemID(rawValue: player.id), by: -1, at: now, for: user)
        }
        hold = Hold(season: terms.season, player: player, rival: kit.remove(at: index),
                    acceptedAt: now, workoutID: terms.workoutID)
    }

    /// The simulator supplies both totals. The caller persists the new checkpoint
    /// in this very same transaction, so a failed transfer rolls everything back.
    mutating func settle(_ result: RivalResult, unresolved: Bool, in db: Database, at now: Date, for user: UserID) throws {
        guard let held = hold, held.workoutID == nil else { return }
        guard result.number == held.season else { throw RivalError.stale }
        // An undecided Energy award could still change the score. Treat
        // the wager as a draw rather than taking either player's gear.
        try settle(held, player: unresolved ? 0 : result.playerXP, rival: unresolved ? 0 : result.rivalXP,
                   in: db, at: now, for: user)
    }

    mutating func finishWorkout(in db: Database, at now: Date, for user: UserID) throws {
        guard let held = hold, let id = held.workoutID,
              let score = try rivalWorkoutResult(workoutID: id,
                                                 acceptedAt: held.acceptedAt, in: db, at: now, for: user) else { return }
        try settle(held, player: score.player, rival: score.rival, in: db, at: now, for: user)
    }

    private mutating func settle(_ held: Hold, player: Int, rival: Int, in db: Database, at now: Date, for user: UserID) throws {
        if player > rival {
            try restore(held.rival, in: db, at: now, for: user)
        } else {
            kit.append(held.rival)
        }
        if player >= rival {
            try restore(held.player, in: db, at: now, for: user)
        } else {
            var lost = held.player
            if lost.id == Self.riverItem, lost.source == nil { lost.lossID = UUID() }
            kit.append(lost)
        }
        last = held.stake(player == rival ? "draw" : player > rival ? "won" : "lost", playerXP: player, rivalXP: rival)
        hold = nil
    }

    static let riverItem = "stoker_gauntlets"

    private var riverPiece: (index: Int, token: String)? {
        let id = Self.riverItem
        guard !isLocked, let item = ItemCatalog.item(ItemID(rawValue: id)),
              item.kind == .cosmetic, item.slot == .hands, item.defence == 0,
              equipped.contains(id), let index = kit.firstIndex(where: { $0.id == id }),
              index == kit.lastIndex(where: { $0.id == id }), kit[index].source == nil,
              let loss = kit[index].lossID else { return nil }
        return (index, loss.uuidString)
    }

    var riverLoss: String? { riverPiece?.token }

    mutating func returnRiverPiece(_ token: String, in db: Database, at now: Date, for user: UserID) throws -> String? {
        guard let piece = riverPiece, piece.token == token else { return nil }
        let lost = kit.remove(at: piece.index)
        try restore(lost, in: db, at: now, for: user)
        return lost.id
    }

    private func restore(_ piece: Piece, in db: Database, at now: Date, for user: UserID) throws {
        if let source = piece.source {
            try db.execute(sql: """
                UPDATE equipment_drop SET discarded_at = NULL
                WHERE user_id = ? AND item_id = ? AND source_workout_id = ? AND discarded_at IS NOT NULL
                """, arguments: [user.rawValue, piece.id, source])
            guard db.changesCount == 1 else { throw RivalError.stale }
        } else {
            try bagAdjust(db, item: ItemID(rawValue: piece.id), by: 1, at: now, for: user)
        }
    }
}
