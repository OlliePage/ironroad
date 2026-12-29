import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// `pl-delete-one-workout`: deletes one workout, with all it gave.
///
/// The rule is in `docs/product/2026-12-29-deleting-one-workout.md`: whatever the
/// workout gave goes, and what it cost stays spent, but for wear. The question is
/// this same deletion, undone, so its figures cannot differ from the deed's.
///
/// Nothing here looks at a workout deleted before: what an older version left
/// standing of one, its Kinetics or what a Whetstone paid on it, stays standing.
extension SQLitePlayerDataStore {
    public func previewWorkout(_ id: String, at date: Date, for user: UserID) async throws -> WorkoutDeletionPayload {
        try await undone(at: date) { db in try removeWorkout(id, at: date, in: db, for: user) }
    }

    public func deleteWorkout(_ id: String, stamp: String, at date: Date, for user: UserID) async throws -> WorkoutDeletionPayload {
        try await done(at: date, stamp: stamp) { db in try removeWorkout(id, at: date, in: db, for: user) }
    }

    // MARK: What it is

    /// One recording of an activity, as `activity_record` has it.
    private struct Recording {
        let id: String
        let activityID: String
        /// From a workout's exercise, in Hevy or logged here. The others came as a
        /// session of their own.
        let isOfASet: Bool
        let sourceID: String
        let session: EndedSession
        /// "Same activity?" has not been answered.
        let isWaiting: Bool

        init(_ row: Row) {
            id = row["record_id"]
            activityID = row["activity_id"]
            isOfASet = (row["source"] as String) == ActivitySource.hevy.rawValue
            sourceID = row["source_workout_id"]
            session = EndedSession(kind: row["activity_type"], endedAt: row["window_end"])
            isWaiting = (row["link_state"] as String) == ActivityLinkState.pending.rawValue
        }
    }

    /// Whole workouts, by whoever recorded each part, and what keeps them out.
    private struct Whole {
        var going = SessionsGoing()
        /// By Apple Health's id, or by the id a phone gave a lift logged here.
        var samples: [String: EndedSession] = [:]
        /// Hevy's workouts, and when each ended.
        var hevys: [String: Double] = [:]
        var loggedHere: [String] = []
        /// Each app that has a copy of its own.
        var copies: Set<WorkoutDeletionPayload.Copy> = []
    }

    private func recordings(in db: Database, for user: UserID) throws -> [Recording] {
        try Row.fetchAll(db, sql: """
            SELECT record_id, activity_id, source, source_workout_id, activity_type, window_end, link_state
            FROM activity_record WHERE user_id = ? ORDER BY record_id
            """, arguments: [user.rawValue]).map(Recording.init)
    }

    /// The entry in the Log, or nil for one that is not there. The oldest
    /// workouts have an award and no entry.
    private func logEntry(_ id: String, in db: Database, for user: UserID) throws -> (title: String, endedAt: Double)? {
        if let row = try Row.fetchOne(db, sql: "SELECT title, ended_at, deleted_at FROM workout_log WHERE user_id = ? AND workout_id = ?",
                                      arguments: [user.rawValue, id]) {
            guard (row["deleted_at"] as Double?) == nil else { return nil }
            return (row["title"] ?? "Workout", row["ended_at"])
        }
        return try Double.fetchOne(db, sql: "SELECT occurred_at FROM xp_award WHERE user_id = ? AND workout_id = ? AND kind = 'earned'",
                                   arguments: [user.rawValue, id]).map { ("Workout", $0) }
    }

    private func wholeWorkout(_ id: String, endedAt: Double, in db: Database, for user: UserID) throws -> Whole {
        let all = try recordings(in: db, for: user)
        var found = Whole(), activities: Set<String> = []
        found.going.entries = [id]
        if ActivityAwards.isActivityAwardID(id) {
            // It is a part of a workout there, and goes with that.
            guard try logEntryHolding(activityID: id, in: db, for: user) == nil else { throw PlayerDataRefusal.nothingThere }
            activities = [id]
        } else if !DerivedAwards.isDerivedAwardID(id) {
            for recording in all where recording.isOfASet && recording.sourceID == id {
                // One that another app's recording holds up stays there on its own.
                if try !recording.isWaiting && logEntryHolding(activityID: recording.activityID, in: db, for: user) == id {
                    activities.insert(recording.activityID)
                } else {
                    found.going.records.insert(recording.id)
                }
            }
        }
        found.going.records.formUnion(all.filter { activities.contains($0.activityID) && !$0.isWaiting }.map(\.id))
        try addSource(of: id, endedAt: endedAt, to: &found, in: db, for: user)
        try add(all, to: &found, in: db, for: user)

        // A workout of Hevy's that was nothing but this run goes with it.
        for workoutID in Set(all.filter { $0.isOfASet && $0.sourceID != id && found.going.records.contains($0.id) }.map(\.sourceID)) {
            let sets = all.filter { $0.isOfASet && $0.sourceID == workoutID }
            let exercises = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_exercise WHERE user_id = ? AND workout_id = ?",
                                             arguments: [user.rawValue, workoutID]) ?? 0
            guard let there = try logEntry(workoutID, in: db, for: user), exercises <= sets.count,
                  sets.allSatisfy({ found.going.records.contains($0.id) }) else { continue }
            found.going.entries.insert(workoutID)
            try addSource(of: workoutID, endedAt: there.endedAt, to: &found, in: db, for: user)
        }
        return found
    }

    /// Where an entry of the Log came from.
    private func addSource(of id: String, endedAt: Double, to found: inout Whole, in db: Database, for user: UserID) throws {
        if ActivityAwards.isActivityAwardID(id) { return }
        if DerivedAwards.isDerivedAwardID(id) {
            let source = try String.fetchOne(db, sql: "SELECT source FROM derived_award WHERE user_id = ? AND award_id = ?",
                                             arguments: [user.rawValue, id])
            found.samples[String(id.dropFirst(DerivedAwardConstants.awardIDPrefix.count)).lowercased()] =
                EndedSession(kind: source == mindfulSource ? DiaryOutingKind.mindful.session : nil, endedAt: endedAt)
            found.copies.insert(.health)
        } else if LoggedWorkouts.isLoggedHere(workoutID: id) {
            found.loggedHere.append(id)
            found.samples[id] = EndedSession(kind: liftSession, endedAt: endedAt)
            for copy in try String.fetchAll(db, sql: "SELECT workout_id FROM logged_workout_repeat WHERE user_id = ? AND logged_workout_id = ?",
                                            arguments: [user.rawValue, id]) {
                found.hevys[copy] = endedAt
                found.copies.insert(.hevy)
            }
        } else {
            found.hevys[id] = endedAt
            found.copies.insert(.hevy)
        }
    }

    /// Whose the recordings that go are, and the outings that are the same runs.
    private func add(_ all: [Recording], to found: inout Whole, in db: Database, for user: UserID) throws {
        for recording in all where found.going.records.contains(recording.id) {
            if !recording.isOfASet {
                found.samples[recording.sourceID.lowercased()] = recording.session
                found.copies.insert(.health)
            } else if !LoggedWorkouts.isLoggedHere(workoutID: recording.sourceID) {
                found.copies.insert(.hevy)
            }
        }
        for row in try Row.fetchAll(db, sql: "SELECT outing_id, kind, started_at, ended_at, distance_metres FROM diary_outing WHERE user_id = ?",
                                    arguments: [user.rawValue]) {
            let id: String = row["outing_id"], endedAt: Double = row["ended_at"]
            guard let kind = DiaryOutingKind(rawValue: row["kind"]) else { continue }
            let recordID = try recordingOfOuting(
                id, kind: kind, start: Date(timeIntervalSince1970: row["started_at"]), end: Date(timeIntervalSince1970: endedAt),
                distanceMetres: row["distance_metres"], in: db, for: user)
            guard found.samples[id.lowercased()] != nil || recordID.map(found.going.records.contains) == true else { continue }
            found.going.outings.append(id)
            if found.samples[id.lowercased()] == nil { found.samples[id.lowercased()] = EndedSession(kind: kind.session, endedAt: endedAt) }
        }
    }

    // MARK: Taking it away

    private func removeWorkout(_ id: String, at now: Date, in db: Database, for user: UserID) throws -> WorkoutDeletionPayload {
        guard let entry = try logEntry(id, in: db, for: user) else { throw PlayerDataRefusal.nothingThere }
        let guards = try DeletionGuards(besides: user, in: db)
        let whole = try wholeWorkout(id, endedAt: entry.endedAt, in: db, for: user)
        let lifts = try liftsDone(in: whole.going.entries, in: db, for: user)
        let before = try Standing(at: now, lifts: Set(lifts.keys), of: self, in: db, for: user)

        var gave = Gave()
        let entries = try takeOut(whole.going, at: now, in: db, for: user, beforeReplay: { entries in
            gave.energySpent = try energySpent(on: entries, in: db, for: user)
            gave.whetstoneAwards = try removeWhetstonePay(on: entries, in: db, for: user)
            try removeScrolls(of: entries, into: &gave, in: db, for: user)
        }, alongside: { entries in
            for award in gave.whetstoneAwards { try DeletedSessions.clearHistory(of: award, kind: "grant", in: db, for: user) }
            try removeWinnings(of: entries, at: now, into: &gave, in: db, for: user)
            try DeletedSessions.clearRecorded(records: whole.going.records, loggedHere: whole.loggedHere, in: db, for: user)
            try DeletedSessions.clearWinnings(of: entries, in: db, for: user)
        })
        let after = try Standing(at: now, lifts: Set(lifts.keys), of: self, in: db, for: user)
        if let had = before.achievements, let has = after.achievements {
            try handBackRewards(of: had.whole.subtracting(has.whole), at: now, into: &gave, in: db, for: user)
        }
        let charges = try charge(gave.missing, forWorkout: id, at: now, in: db, for: user)
        try keepOut(whole, at: now, in: db, for: user)
        if let disturbance = try guards.disturbance(in: db) { throw SQLitePlayerDataStoreError.undone(disturbance) }

        let change = XPChange(from: before.totals, to: after.totals)
        let forged = Kinetics.balanceThousandths(bankedUnits: before.bankedUnits, ledgerThousandths: 0)
            - Kinetics.balanceThousandths(bankedUnits: after.bankedUnits, ledgerThousandths: 0)
        let balance = try kineticsBalanceThousandths(in: db, for: user)
        let items = gave.taken.sorted { $0.key.rawValue < $1.key.rawValue }
            .map { WorkoutDeletionPayload.Item(itemID: $0.key.rawValue, quantity: $0.value) }
        let medals = before.medalsLost(to: after), records = before.recordsLost(to: after, lifts: lifts)
        let achievements = (before.achievements?.ticked ?? []).subtracting(after.achievements?.ticked ?? []).count
        let rank = before.achievements?.rank == after.achievements?.rank ? nil
            : WorkoutDeletionPayload.Rank(before: before.achievements?.rankName, after: after.achievements?.rankName)

        var said = [id, "\(forged) \(balance)", "\(achievements) \(rank?.before ?? "") \(rank?.after ?? "")",
                    "\(gave.energySpent) \(gave.scrollsLost) \(gave.scrollsReopened)"] + change.said
        said += (items + charges).map { "\($0.itemID) \($0.quantity) \($0.thousandths ?? 0)" } + gave.pets
        said += medals.map { "\($0.medal) \($0.kind) \($0.metres) \($0.nextAt?.timeIntervalSince1970 ?? 0)" }
        said += records.map { "\($0.title) \($0.kind) \($0.kilogramsBefore) \($0.kilogramsAfter ?? 0)" } + entries.sorted()
        return WorkoutDeletionPayload(
            workoutID: id, title: entry.title, endedAt: Date(timeIntervalSince1970: entry.endedAt),
            xpBefore: change.before, xpAfter: change.after, levels: change.levels,
            forgedThousandths: forged, balanceThousandths: balance, items: items, charges: charges, pets: gave.pets.sorted(),
            medals: medals, records: records, achievements: achievements, rank: rank,
            scrollsLost: gave.scrollsLost, scrollsReopened: gave.scrollsReopened, energySpent: gave.energySpent,
            copies: WorkoutDeletionPayload.Copy.allCases.filter(whole.copies.contains), stamp: deletionStamp(of: said))
    }

    /// What it gave, found on the way.
    private struct Gave {
        var energySpent = 0
        var whetstoneAwards: [String] = []
        /// Out of the bag, or off the rack of Barbells.
        var taken: [ItemID: Int] = [:]
        /// Given, and no longer there to take.
        var missing: [ItemID: Int] = [:]
        var pets: [String] = []
        var scrollsLost = 0
        var scrollsReopened = 0
    }

    private func energySpent(on entries: Set<String>, in db: Database, for user: UserID) throws -> Int {
        let effective = try EffectiveDebitCostSQL(in: db)
        return try entries.reduce(0) { sum, id in
            try sum + (Int.fetchOne(db, sql: """
                SELECT \(effective.cost) FROM recovery_energy_workout_debit debit \(effective.join) WHERE debit.user_id = ? AND debit.workout_id = ?
                """, arguments: [user.rawValue, id]) ?? 0)
        }
    }

    /// A Whetstone pays as an award of its own, dated when it paid, and a replay
    /// keeps every award of that sort. So it goes before the replay. The stone
    /// stays as worn down as it is.
    private func removeWhetstonePay(on entries: Set<String>, in db: Database, for user: UserID) throws -> [String] {
        let awards = try String.fetchAll(db, sql: "SELECT workout_id FROM xp_award WHERE user_id = ? AND kind = 'granted' AND workout_id GLOB ?",
                                         arguments: [user.rawValue, "\(Whetstone.itemID.rawValue):*"])
            .filter { Whetstone.parse(awardID: $0).map { entries.contains($0.sessionID) } == true }
        for award in awards {
            for table in ["xp_event", "xp_award"] {
                try db.execute(sql: "DELETE FROM \(table) WHERE user_id = ? AND workout_id = ? AND kind = 'granted'",
                               arguments: [user.rawValue, award])
            }
        }
        return awards
    }

    /// A scroll this solved is open again, and its prize was in this workout's
    /// chest. That goes before the replay, which keeps the prize of every scroll
    /// it finds solved, and refuses one whose prize is not there.
    private func removeScrolls(of entries: Set<String>, into gave: inout Gave, in db: Database, for user: UserID) throws {
        for id in entries.sorted() {
            try db.execute(sql: """
                UPDATE clue_scroll SET completed_at = NULL, completed_workout_id = NULL WHERE user_id = ? AND completed_workout_id = ?
                """, arguments: [user.rawValue, id])
            gave.scrollsReopened += db.changesCount
            // One found here and solved since keeps the prize of the workout that solved it.
            try db.execute(sql: "DELETE FROM clue_scroll WHERE user_id = ? AND source = ? AND source_ref = ? AND completed_at IS NULL",
                           arguments: [user.rawValue, ClueScrollSource.session.rawValue, id])
            gave.scrollsLost += db.changesCount
        }
    }

    /// The loot and the pet. Loot in a chest still shut went with the replay.
    private func removeWinnings(of entries: Set<String>, at now: Date, into gave: inout Gave, in db: Database, for user: UserID) throws {
        var won: [ItemID: Int] = [:]
        for id in entries.sorted() {
            for row in try Row.fetchAll(db, sql: """
                SELECT item_id, quantity FROM session_drop WHERE user_id = ? AND workout_id = ? AND opened_at IS NOT NULL
                """, arguments: [user.rawValue, id]) { won[ItemID(rawValue: row["item_id"]), default: 0] += row["quantity"] as Int }
            try removeBarbells(wonBy: id, at: now, into: &gave, in: db, for: user)
            gave.pets += try String.fetchAll(db, sql: "SELECT skill FROM skill_pet WHERE user_id = ? AND source_workout_id = ?",
                                             arguments: [user.rawValue, id])
        }
        for (item, quantity) in won.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            let there = min(quantity, try held(item, in: db, for: user))
            try takeFromBag(item, there, at: now, into: &gave, in: db, for: user)
            if there < quantity { gave.missing[item, default: 0] += quantity - there }
        }
    }

    /// Barbells are not in the bag. A row says who won each, and when it went.
    private func removeBarbells(wonBy id: String, at now: Date, into gave: inout Gave, in db: Database, for user: UserID) throws {
        let rows = try Row.fetchAll(db, sql: "SELECT item_id, discarded_at FROM equipment_drop WHERE user_id = ? AND source_workout_id = ?",
                                    arguments: [user.rawValue, id])
        guard !rows.isEmpty else { return }
        for row in rows {
            let item = ItemID(rawValue: row["item_id"])
            if let discardedAt = row["discarded_at"] as Double? {
                // One thrown away brought nothing in.
                let wasSold = try Bool.fetchOne(db, sql: """
                    SELECT EXISTS (SELECT 1 FROM kinetics_ledger WHERE user_id = ? AND kind = ? AND item_id = ? AND occurred_at = ?)
                    """, arguments: [user.rawValue, ShopTransactionKind.sell.rawValue, item.rawValue, discardedAt]) ?? false
                if wasSold { gave.missing[item, default: 0] += 1 }
            } else {
                try refuseWhileFighting(in: db, for: user)
                gave.taken[item, default: 0] += 1
            }
        }
        let wornBefore = try equipmentStateJSON(in: db, for: user)
        try db.execute(sql: "DELETE FROM equipment_drop WHERE user_id = ? AND source_workout_id = ?", arguments: [user.rawValue, id])
        try recordWornGear(changedFrom: wornBefore, at: now, in: db, for: user)
    }

    private func held(_ item: ItemID, in db: Database, for user: UserID) throws -> Int {
        try Int.fetchOne(db, sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = ?", arguments: [user.rawValue, item.rawValue]) ?? 0
    }

    private func takeFromBag(_ item: ItemID, _ quantity: Int, at now: Date, into gave: inout Gave, in db: Database, for user: UserID) throws {
        guard quantity > 0 else { return }
        try refuseWhileFighting(in: db, for: user)
        try bagAdjust(db, item: item, by: -quantity, at: now, for: user)
        gave.taken[item, default: 0] += quantity
    }

    /// A fight counts on what was in the bag when it began.
    private func refuseWhileFighting(in db: Database, for user: UserID) throws {
        guard try fightOpenEncounter(db, for: user) == nil else { throw PlayerDataRefusal.fightIsOpen }
    }

    /// A tier's reward that nobody has touched goes back with the tick that
    /// finished the tier, and can be earned again. Once any of it is used the
    /// reward stands: what a lamp paid was another day's.
    private func handBackRewards(of tiers: Set<AchievementsStanding.Tier>, at now: Date, into gave: inout Gave,
                                 in db: Database, for user: UserID) throws {
        for tier in tiers.sorted(by: { ($0.diary.rawValue, $0.tier.rawValue) < ($1.diary.rawValue, $1.tier.rawValue) }) {
            let key: StatementArguments = [user.rawValue, tier.diary.rawValue, tier.tier.rawValue]
            guard let json = try String.fetchOne(db, sql: "SELECT items_json FROM diary_reward_claim WHERE user_id = ? AND diary_id = ? AND tier = ?",
                                                 arguments: key) else { continue }
            let items = try APIJSONCoding.decode([DiaryRewardItemPayload].self, from: Data(json.utf8))
                .reduce(into: [ItemID: Int]()) { $0[ItemID(rawValue: $1.itemID), default: 0] += $1.quantity }
            guard try items.allSatisfy({ try held($0.key, in: db, for: user) >= $0.value }) else { continue }
            for (item, quantity) in items { try takeFromBag(item, quantity, at: now, into: &gave, in: db, for: user) }
            try db.execute(sql: "DELETE FROM diary_reward_claim WHERE user_id = ? AND diary_id = ? AND tier = ?", arguments: key)
        }
    }

    /// Whatever was sold, mixed or used is paid for at the shop's price, below
    /// nothing if it comes to that. What the shop has no price for costs nothing.
    private func charge(_ missing: [ItemID: Int], forWorkout id: String, at now: Date, in db: Database,
                        for user: UserID) throws -> [WorkoutDeletionPayload.Item] {
        try missing.sorted { $0.key.rawValue < $1.key.rawValue }.compactMap { item, quantity in
            guard let price = KineticsPrices.sell(item).flatMap({ KineticsPrices.total($0, quantity: quantity) }), price > 0 else { return nil }
            try recordKinetics(KineticsLedgerEntry(kind: .workoutDeleted, itemID: item.rawValue, quantity: quantity, thousandths: -price),
                               transactionID: "workout-deletion:\(id):\(item.rawValue)", at: now, in: db, for: user)
            return .init(itemID: item.rawValue, quantity: quantity, thousandths: price)
        }
    }

    /// Its id, what kind of session it was and when it ended: what Hevy, Apple
    /// Health or a phone would need to have it counted again, and nothing more.
    private func keepOut(_ whole: Whole, at now: Date, in db: Database, for user: UserID) throws {
        try leaveOut(whole.samples, as: leftOutByItself, at: now, in: db, for: user)
        for (id, endedAt) in whole.hevys { try leaveOutHevys(id, endedAt: endedAt, at: now, in: db, for: user) }
    }

    // MARK: Before and after

    /// The exercises of these workouts, with their names.
    private func liftsDone(in entries: Set<String>, in db: Database, for user: UserID) throws -> [String: String] {
        try entries.sorted().reduce(into: [:]) { lifts, id in
            for row in try Row.fetchAll(db, sql: """
                SELECT template_id, title FROM workout_exercise WHERE user_id = ? AND workout_id = ? AND template_id IS NOT NULL
                """, arguments: [user.rawValue, id]) { lifts[row["template_id"] as String] = row["title"] ?? "" }
        }
    }

    /// Everything a workout can change besides what it won.
    private struct Standing {
        let totals: [SkillTotals]
        let bankedUnits: Int64
        let achievements: AchievementsStanding?
        let holders: [MedalHolder]
        /// Every effort that can hold a medal.
        let efforts: Set<String>
        let marks: [String: LiftRecordMarks]

        init(at now: Date, lifts: Set<String>, of store: SQLitePlayerDataStore, in db: Database, for user: UserID) throws {
            totals = try readTotals(in: db, for: user)
            bankedUnits = try bankedKineticsUnits(in: db, for: user)
            achievements = try store.achievements(db, now, user)
            var holders: [MedalHolder] = [], efforts: Set<String> = []
            for activity in ActivityType.allCases {
                let past = try readPastEfforts(activity, in: db, for: user)
                holders += medalHolders(activity, past)
                efforts.formUnion(past.filter { !$0.isDeleted }.map(\.id))
            }
            self.holders = holders
            self.efforts = efforts
            marks = try store.liftMarks(lifts, db, now, user)
        }

        func medalsLost(to after: Standing) -> [WorkoutDeletionPayload.LostMedal] {
            holders.filter { !after.efforts.contains($0.effort.id) }.map { lost in
                let next = after.holders.first { $0.medal == lost.medal && $0.kind == lost.kind && $0.distance == lost.distance }
                return .init(medal: lost.medal, kind: lost.kind, metres: lost.distance, nextAt: next?.effort.startedAt)
            }
        }

        /// The heaviest weight of each lift, or its one-rep max where only that
        /// falls. One line for all the versions of a movement, which share their
        /// records. A lift done with the body is measured with the player's own
        /// weight in it, which is no figure to show.
        func recordsLost(to after: Standing, lifts: [String: String]) -> [WorkoutDeletionPayload.LostRecord] {
            var told: Set<String> = []
            return lifts.sorted { ($0.value, $0.key) < ($1.value, $1.key) }.compactMap { id, title in
                guard let had = marks[id], had.bodyKilograms == nil, told.insert(had.group).inserted else { return nil }
                let has = after.marks[id]
                if had.heaviestKilograms > has?.heaviestKilograms ?? 0 {
                    return .init(title: title, kind: .heaviest, kilogramsBefore: had.heaviestKilograms, kilogramsAfter: has?.heaviestKilograms)
                }
                guard had.oneRepMaxKilograms > has?.oneRepMaxKilograms ?? 0 else { return nil }
                return .init(title: title, kind: .oneRepMax, kilogramsBefore: had.oneRepMaxKilograms, kilogramsAfter: has?.oneRepMaxKilograms)
            }
        }
    }
}

// MARK: - Those the Log only hid

/// Before this the Log's Delete hid a workout and kept all of it. Those stay
/// until the player says otherwise in Settings, and then what they were goes. It
/// is no second deletion: the XP went when each was hidden, and what an older
/// version left in the bag and the purse is not asked for now.
extension SQLitePlayerDataStore {
    public func hiddenWorkouts(at date: Date, for user: UserID) async throws -> HiddenWorkoutsPayload {
        try validate(occurredAt: date)
        return try await database.writer.read { db in
            guard let answer = try hiddenAnswer(hiddenEntries(in: db, for: user)) else { throw PlayerDataRefusal.nothingThere }
            return answer
        }
    }

    public func deleteHiddenWorkouts(stamp: String, at date: Date, for user: UserID) async throws -> HiddenWorkoutsPayload {
        try await done(at: date, stamp: stamp) { db in
            let hidden = try hiddenEntries(in: db, for: user)
            guard let answer = hiddenAnswer(hidden) else { throw PlayerDataRefusal.nothingThere }
            let guards = try DeletionGuards(besides: user, in: db), before = try owned(in: db, for: user)
            var whole = Whole()
            whole.going.entries = Set(hidden.keys)
            let all = try recordings(in: db, for: user)
            whole.going.records = Set(all.filter { hidden[$0.activityID] != nil }.map(\.id))
            for (id, endedAt) in hidden { try addSource(of: id, endedAt: endedAt, to: &whole, in: db, for: user) }
            try add(all, to: &whole, in: db, for: user)
            try withTriggersAside(in: db) {
                try DeletedSessions.clear(whole.going.entries, at: date, in: db, for: user)
                try DeletedSessions.clearBonuses(ofRecords: whole.going.records, in: db, for: user)
                try DeletedSessions.clearOutings(whole.going.outings, in: db, for: user)
                try DeletedSessions.clearRecorded(records: whole.going.records, loggedHere: whole.loggedHere, in: db, for: user)
            }
            try keepOut(whole, at: date, in: db, for: user)
            if let disturbance = try guards.disturbance(in: db) { throw SQLitePlayerDataStoreError.undone(disturbance) }
            guard try owned(in: db, for: user) == before else { throw SQLitePlayerDataStoreError.undone("it changed what the player has") }
            return answer
        }
    }

    /// Each one that still says what it was, and when it ended. One whose Energy is
    /// not settled yet, with cardio in the Log that waits to be paid at it, is left
    /// for later: without its result it could never be settled.
    private func hiddenEntries(in db: Database, for user: UserID) throws -> [String: Double] {
        try Row.fetchAll(db, sql: """
            SELECT workout_id, ended_at FROM workout_log log WHERE user_id = ? AND deleted_at IS NOT NULL AND (title <> 'Workout'
                OR EXISTS (SELECT 1 FROM workout_exercise held WHERE held.user_id = log.user_id AND held.workout_id = log.workout_id)
                OR EXISTS (SELECT 1 FROM activity held WHERE held.user_id = log.user_id AND held.activity_id = log.workout_id)
                OR EXISTS (SELECT 1 FROM derived_award held WHERE held.user_id = log.user_id AND held.award_id = log.workout_id)
                OR EXISTS (SELECT 1 FROM logged_workout held WHERE held.user_id = log.user_id AND held.workout_id = log.workout_id))
              AND NOT EXISTS (SELECT 1 FROM recovery_energy_xp_outcome outcome JOIN activity stands
                    ON stands.user_id = outcome.user_id AND stands.energy_workout_id = outcome.workout_id
                WHERE outcome.user_id = log.user_id AND outcome.workout_id = log.workout_id AND outcome.status = 'pending'
                  AND NOT \(activityIsDeletedSQL("stands")))
            """, arguments: [user.rawValue]).reduce(into: [:]) { $0[$1["workout_id"] as String] = $1["ended_at"] as Double }
    }

    private func hiddenAnswer(_ hidden: [String: Double]) -> HiddenWorkoutsPayload? {
        guard let first = hidden.values.min(), let last = hidden.values.max() else { return nil }
        return HiddenWorkoutsPayload(count: hidden.count, firstAt: Date(timeIntervalSince1970: first), lastAt: Date(timeIntervalSince1970: last),
                                     stamp: deletionStamp(of: [WorkoutDeletionPath.hidden] + hidden.keys.sorted()))
    }

    /// What none of this may change: XP, Kinetics, the bag, the pets.
    private struct Owned: Equatable {
        let totals: [SkillTotals]
        let balanceThousandths: Int64
        let things: [String]
    }

    private func owned(in db: Database, for user: UserID) throws -> Owned {
        try Owned(totals: readTotals(in: db, for: user), balanceThousandths: kineticsBalanceThousandths(in: db, for: user),
                  things: String.fetchAll(db, sql: """
                    SELECT item_id || ' ' || quantity || ' ' || COALESCE(worn_slot, '') FROM bag_item WHERE user_id = :user
                    UNION ALL SELECT item_id || ' ' || source_workout_id FROM equipment_drop WHERE user_id = :user
                    UNION ALL SELECT 'pet ' || skill FROM skill_pet WHERE user_id = :user ORDER BY 1
                    """, arguments: ["user": user.rawValue]))
    }
}
