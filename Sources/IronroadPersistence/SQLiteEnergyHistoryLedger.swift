import Foundation
import GRDB
import IronroadCore
import IronroadServer

private struct EnergyLedgerGroup {
    let time: Double
    let rank: Int
    let key: String
    let entries: () throws -> [SkillLedgerEntryPayload]
}
private struct EnergyLedgerCursor: Codable {
    let version: Int
    let user: String
    let skill: String
    let decay: Bool
    let time: Double
    let rank: Int
    let key: String
}

func readEnergyHistoryLedger(skill: Skill, limit: Int, includeDecay: Bool, after: String?,
                             in db: Database, for user: UserID) throws -> SkillLedgerPage {
    let cursor: EnergyLedgerCursor?
    if let after {
        let base64 = after.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let padded = base64 + String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard after.count <= 4096, let data = Data(base64Encoded: padded),
              let decoded = try? JSONDecoder().decode(EnergyLedgerCursor.self, from: data),
              decoded.version == 1, decoded.user == user.rawValue, decoded.skill == skill.rawValue,
              decoded.decay == includeDecay, decoded.time.isFinite, (0...4).contains(decoded.rank), !decoded.key.isEmpty else {
            throw SkillLedgerContinuationError.invalidCursor
        }
        cursor = decoded
    } else { cursor = nil }
    let protected = try readHistoricalEnergySources(in: db, for: user)
    let vector = try readEnergyHistoryContributions(in: db, for: user)
    let floorIDs = try db.tableExists("recovery_energy_check") ? Set(String.fetchAll(db,
        sql: "SELECT floor_award_id FROM recovery_energy_check WHERE user_id = ? AND floor_award_id IS NOT NULL", arguments: [user.rawValue])) : []
    var groups: [EnergyLedgerGroup] = []
    func appendSource(kind: String, id: String, time: Date, amounts: [String: Double], original: StoredEnergyHistorySource?) {
        if kind == "grant" && floorIDs.contains(id) { return }
        if kind == "decay" && !includeDecay { return }
        guard amounts.values.contains(where: { $0 != 0 }) else { return }
        // Keep source groups intact. Fetch/expand the selected sources only
        // after filtering, seek and limit; a page never splits an exercise trace.
        groups.append(.init(time: time.timeIntervalSince1970, rank: kind == "decay" ? 1 : 0,
            key: "\(kind):\(id)", entries: {
            let display: EnergyHistoryDisplay
            if let original { display = original.display }
            else {
                let snapshot = try readEnergyHistorySnapshot(source: .init(kind: kind, id: id,
                    capturedAt: time, requireReceiptAgreement: false), contributions: vector, in: db, for: user)
                display = try JSONDecoder().decode(EnergyHistoryDisplay.self, from: Data(snapshot.displayJSON.utf8))
            }
            let title: String
            if kind == "grant" {
                title = LampSpend.grade(fromAwardID: id).flatMap { ItemCatalog.item($0.itemID)?.name } ?? "Granted XP"
            } else { title = display.title }
            var entries: [SkillLedgerEntryPayload] = []
            func entry(component: String, xp: Double, label: String, entryKind: String) -> SkillLedgerEntryPayload {
                SkillLedgerEntryPayload(id: "history:\(kind):\(id):\(skill.rawValue):\(component)", workoutID: id,
                    workoutTitle: label, occurredAt: time, exerciseIndex: nil, exerciseTitle: nil,
                    setCount: 0, xp: xp, kind: entryKind, detailsAvailable: false,
                    parentWorkoutID: display.activity?.parentWorkoutID, parentWorkoutTitle: display.activity?.parentWorkoutTitle,
                    frozenOriginal: original == nil ? nil : true, sourceRemoved: original?.removed)
            }
            let earned = amounts["earned"] ?? 0
            if kind == "award", earned != 0 {
                for exercise in display.exercises {
                    let shares = exercise.sets.flatMap(\.attributions).filter { $0.skill == skill.rawValue }.map(\.xp)
                    let xp = try energyHistorySum(shares)
                    if xp == 0 { continue }
                    entries.append(SkillLedgerEntryPayload(id: "history:award:\(id):\(skill.rawValue):exercise:\(exercise.index)",
                        workoutID: id, workoutTitle: title, occurredAt: time, exerciseIndex: exercise.index,
                        exerciseTitle: exercise.title, exerciseTemplateID: exercise.templateID,
                        setCount: exercise.sets.filter { $0.attributions.contains { $0.skill == skill.rawValue && $0.xp != 0 } }.count,
                        xp: xp, kind: "earned", detailsAvailable: true,
                        frozenOriginal: original == nil ? nil : true, sourceRemoved: original?.removed))
                }
                if entries.isEmpty { entries.append(entry(component: "earned", xp: earned, label: title, entryKind: "earned")) }
                else if !WorkoutHistoryConstants.default.reconciles(try energyHistorySum(entries.map(\.xp)), earned) {
                    throw SQLiteSkillLedgerError.attributionMismatch(workoutID: id, skill: skill)
                }
            }
            for (component, label, entryKind) in [
                ("muscleMemory", "Muscle memory · \(title)", SkillLedgerEntryKind.muscleMemory),
                ("granted", title, "granted"), ("decay", "Nightly atrophy", SkillLedgerEntryKind.decay),
                ("clamp", "Balance adjustment", SkillLedgerEntryKind.balanceAdjustment)
            ] {
                if let xp = amounts[component], xp != 0 { entries.append(entry(component: component, xp: xp, label: label, entryKind: entryKind)) }
            }
            return entries
        }))
    }
    for source in protected {
        let amounts = Dictionary(uniqueKeysWithValues: source.amounts.filter { $0.key.skill == skill }.map { ($0.key.component, $0.value) })
        appendSource(kind: source.kind, id: source.id, time: source.occurredAt, amounts: amounts, original: source)
    }
    let live = vector.filter { key, _ in key.skill == skill && !protected.contains { $0.kind == key.sourceKind && $0.id == key.sourceID } }
    let liveSources = Dictionary(grouping: live.keys) { $0.sourceKind + ":" + $0.sourceID }
    for keys in liveSources.values {
        let first = keys[0]
        let amounts = Dictionary(uniqueKeysWithValues: keys.map { ($0.component, live[$0]!.amount) })
        let time = keys.compactMap { live[$0]?.occurredAt }.min()!
        appendSource(kind: first.sourceKind, id: first.sourceID, time: time, amounts: amounts, original: nil)
    }
    for check in try readHistoricalEnergyChecks(in: db, for: user) {
        guard let totals = check.totals.skills.first(where: { $0.skill == skill && $0.affected }) else { continue }
        let payload = check.payload
        let scoped = RecoveryEnergyCheckPayload(id: payload.id, checkedAt: payload.checkedAt, source: payload.source,
            fromTier: payload.fromTier, toTier: payload.toTier, fromBalance: payload.fromBalance,
            fromProvisional: payload.fromProvisional, toBalance: payload.toBalance,
            xpChange: check.amounts[skill] ?? 0, levelKept: totals.floorCredit > 0,
            includesLaterProgression: payload.includesLaterProgression)
        let entry = SkillLedgerEntryPayload(id: "\(payload.id):\(skill.rawValue)", workoutID: check.workoutID,
            workoutTitle: "Energy check", occurredAt: payload.checkedAt, exerciseIndex: nil, exerciseTitle: nil,
            setCount: 0, xp: scoped.xpChange, kind: SkillLedgerEntryKind.energyCheck, detailsAvailable: false, energyCheck: scoped)
        groups.append(.init(time: payload.checkedAt.timeIntervalSince1970, rank: 2, key: payload.id, entries: { [entry] }))
    }
    let adjustments = try Row.fetchAll(db, sql: """
        SELECT * FROM energy_history_adjustment WHERE user_id = ? AND skill = ?
          AND operation_kind <> 'energyCheck' AND amount <> 0
        ORDER BY operation_key, source_kind, source_id, component
        """, arguments: [user.rawValue, skill.rawValue])
    for (key, rows) in Dictionary(grouping: adjustments, by: { $0["operation_key"] as String }) {
        let amount = try energyHistorySum(rows.map { $0["amount"] as Double })
        if amount == 0 { continue }
        let row = rows[0], kind: String = rows[0]["operation_kind"]
        let label: String, entryKind: String
        switch kind {
        case "projection": label = "Progression adjustment"; entryKind = SkillLedgerEntryKind.projectionAdjustment
        case "award": label = "Award adjustment"; entryKind = SkillLedgerEntryKind.awardAdjustment
        case "decay": label = "Decay adjustment"; entryKind = SkillLedgerEntryKind.decayAdjustment
        default: throw Projection.Error.invalidEntry
        }
        let at: Double = row["occurred_at"]
        groups.append(.init(time: at, rank: 3, key: key, entries: { [.init(id: "\(key):\(skill.rawValue)",
            workoutID: key, workoutTitle: label, occurredAt: Date(timeIntervalSince1970: at),
            exerciseIndex: nil, exerciseTitle: nil, setCount: 0, xp: amount, kind: entryKind, detailsAvailable: false)] }))
    }
    groups.sort { ($0.time, $0.rank, $0.key) > ($1.time, $1.rank, $1.key) }
    if let cursor { groups.removeAll { ($0.time, $0.rank, $0.key) >= (cursor.time, cursor.rank, cursor.key) } }
    let page = Array(groups.prefix(limit)), hasMore = groups.count > limit
    let next: String?
    if hasMore, let last = page.last {
        // Sorted, so that one place in the ledger has one cursor.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        next = try encoder.encode(EnergyLedgerCursor(version: 1, user: user.rawValue, skill: skill.rawValue,
            decay: includeDecay, time: last.time, rank: last.rank, key: last.key)).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    } else { next = nil }
    return SkillLedgerPage(entries: try page.flatMap { try $0.entries() }, hasMore: hasMore, nextCursor: next)
}
