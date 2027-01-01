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
        var sessionID: String?
        var copyID: UUID?
        var retired: Bool?
    }

    private struct Hold: Codable {
        let season: Int
        var player, rival: Piece
        let acceptedAt: Date
        let workoutID: UUID?

        func stake(_ status: String, playerXP: Int? = nil, rivalXP: Int? = nil) -> RivalStake {
            RivalStake(season: season, yourItem: player.id, rivalItem: rival.id, status: status,
                       workoutID: workoutID, playerXP: playerXP, rivalXP: rivalXP)
        }
    }

    private var kit: [Piece] = []
    private var quarantine: [Piece]?
    private var peaks: [String: Int]?
    private var uses: [String: Int]?
    private var hold: Hold?
    private var last: RivalStake?
    var isLocked: Bool { hold != nil }

    /// A source-less copy in the old starter set cannot prove ownership.
    /// Keep it for reconciliation and honour any existing lock exactly once.
    mutating func retireStarterKit() {
        // Freeze the retired list independently of any future outfit table.
        let starters: Set<String> = ["blackiron_helm", "blackiron_cuirass", "blackiron_greaves",
                                     "blackiron_gauntlets", "blackiron_sabatons"]
        // A settled loss appends the exact transferred piece. A subsequent
        // lock removes the last copy of that ID first. Preserve either case.
        if let last, last.status == "lost", starters.contains(last.yourItem) {
            if hold?.rival.id == last.yourItem {
                hold?.rival.copyID = UUID()
            } else if let index = kit.lastIndex(where: { $0.id == last.yourItem }) {
                kit[index].copyID = UUID()
            }
        }
        func ambiguous(_ piece: Piece) -> Bool {
            starters.contains(piece.id) && piece.lossID == nil && piece.source == nil
                && piece.sessionID == nil && piece.copyID == nil
        }
        quarantine = kit.filter(ambiguous)
        kit.removeAll(where: ambiguous)
        if let rival = hold?.rival, ambiguous(rival) { hold?.rival.retired = true }
    }

    private mutating func release(_ piece: Piece) {
        if piece.retired == true { quarantine?.append(piece) }
        else { kit.append(piece) }
    }

    mutating func dress(at levels: FriendLevels, after session: RivalSession? = nil) {
        // Human gear checks peak levels. Only Rook's own peaks since
        // introduction count, never the player's historical best.
        if peaks == nil { peaks = [:] }
        for entry in levels.skills {
            let prior = peaks?[entry.skill] ?? 1
            peaks?[entry.skill] = max(prior, entry.level)
        }
        guard let session else { return }
        // Keep acquired copies independently, including two finds with the same item ID.
        let index = kit.firstIndex(where: { $0.sessionID == nil }) ?? kit.endIndex
        let found = session.found.compactMap { id -> Piece? in
            guard ItemCatalog.item(ItemID(rawValue: id))?.slot != nil else { return nil }
            return Piece(id: id, source: nil, sessionID: session.id, copyID: UUID())
        }
        kit.insert(contentsOf: found, at: index)
    }

    /// The wear ledger is per item ID, just like a player's. Finding a
    /// second copy cannot repair a broken piece.
    mutating func wear(_ worn: [String]) {
        guard !worn.isEmpty else { return }
        if uses == nil { uses = [:] }
        for id in Set(worn) where GearWear.use(of: ItemID(rawValue: id)) == .workout {
            uses?[id, default: 0] += 1
        }
    }

    var reserve: [String] { Set(kit.map(\.id)).subtracting(equipped).sorted() }

    var sources: [String: String] {
        var result: [String: String] = [:]
        for piece in kit { result[piece.id] = piece.sessionID }
        return result
    }

    var equipped: [String] {
        var skills: [Skill: Int] = [:]
        for (name, value) in peaks ?? [:] {
            if let skill = Skill(rawValue: name) { skills[skill] = value }
        }
        var occupied = Set<WornSlot>()
        var worn = [String]()
        for piece in kit.reversed() {
            guard let item = ItemCatalog.item(ItemID(rawValue: piece.id)), let slot = item.slot,
                  GearWear.left(after: uses?[piece.id] ?? 0, of: .workout) > 0,
                  ItemCatalog.canEquip(item, levelsBySkill: skills), !occupied.contains(slot),
                  !(item.twoHanded && occupied.contains(.shield)) else { continue }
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
        if !revoked(held.rival) { release(held.rival) }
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
              // Rook's own bars have no human source workout to restore.
              kit[index].sessionID == nil || EquipmentItemID(rawValue: terms.rivalItem) == nil,
              let player = try available(in: db, for: user).first(where: { $0.id == terms.yourItem }),
              try fightOpenEncounter(db, for: user) == nil else { throw RivalError.unavailable }

        if let workoutID = terms.workoutID {
            try validateRivalWorkout(workoutID: workoutID, difficulty: settings.difficulty, in: db, at: now, for: user)
        }
        if let source = player.source {
            guard try discardEquipmentCopy(itemID: player.id, sourceWorkoutID: source, at: now, in: db, for: user)
            else { throw RivalError.stale }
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

    mutating func finishWorkout(in db: Database, at now: Date, for user: UserID) throws -> (Date, RivalMatch)? {
        guard let held = hold, let id = held.workoutID,
              let score = try rivalWorkoutResult(workoutID: id,
                                                 acceptedAt: held.acceptedAt, in: db, at: now, for: user) else { return nil }
        try settle(held, player: score.player, rival: score.rival, in: db, at: now, for: user)
        // Missing, invalid and expired logs return a synthetic 0–0 to release gear.
        guard score.player > 0 || score.rival > 0 else { return nil }
        let workoutID = LoggedWorkouts.workoutID(for: id.uuidString.lowercased())
        if try saveRookResult(workoutID: workoutID, mode: "gear", player: score.player, rival: score.rival,
                              won: score.player > score.rival, at: now, in: db, for: user) {
            try grantPlumKnot(workoutID: workoutID, at: now, in: db, for: user)
        }
        guard let ended = try Double.fetchOne(db, sql: """
            SELECT ended_at FROM workout_log WHERE user_id = ? AND workout_id = ?
            """, arguments: [user.rawValue, workoutID]) else { return nil }
        return (Date(timeIntervalSince1970: ended), try lockedMatch(id, in: db, for: user))
    }

    private mutating func settle(_ held: Hold, player: Int, rival: Int, in db: Database, at now: Date, for user: UserID) throws {
        if player > rival {
            try restore(held.rival, in: db, at: now, for: user)
        } else {
            release(held.rival)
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
            guard try restoreWageredCopy(itemID: piece.id, sourceWorkoutID: source, in: db, for: user)
            else { throw RivalError.stale }
        } else {
            try bagAdjust(db, item: ItemID(rawValue: piece.id), by: 1, at: now, for: user)
        }
    }
}
