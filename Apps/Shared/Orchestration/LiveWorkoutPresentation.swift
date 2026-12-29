import Foundation
import IronroadCore

/// What a workout's page says, worked out from the workout and its figures and
/// nothing else: the rows of the exercise in hand, and the others beside it.
struct LiveWorkoutPresentation {
    let workout: LiveWorkout
    /// Nil when this app cannot work the XP out.
    let reading: LiveWorkoutScorer.Reading?
    let road: LiveWorkoutScorer.Road?

    struct Heads: Equatable {
        /// Nil where a set has no weight, and the column is left empty.
        let load: String?
        let count: String
    }

    struct Row: Equatable, Identifiable {
        enum State { case logged, current, toDo }
        enum XP: Equatable { case figure(String), waiting, blank }

        let id: LiveWorkout.RowReference
        /// "W", "1", "F" or "D".
        let mark: String
        let kind: String
        let state: State
        /// Last time's set, or by how much this one beat it or fell short of it. Nil when there was none.
        let last: String?
        let beatsLast: Bool
        let load: String?
        let count: String?
        let xp: XP
        /// It beat a record, and has the rosette.
        var hasRecord = false
        var fallsShort = false
    }

    // MARK: - An exercise

    func figures(_ block: LiveWorkout.Block) -> TrainExerciseFigures? {
        workout.figures.exercises.first { $0.templateID == block.templateID }
    }

    func kind(_ block: LiveWorkout.Block) -> LiftEntryKind { figures(block)?.entryKind ?? .weighted }

    /// The movement, with its mark only where two versions of it are in one
    /// workout; the whole title where the server gives no short name.
    func name(_ block: LiveWorkout.Block) -> String {
        guard let own = figures(block), let name = own.shortName else { return block.title }
        let hasTwin = workout.blocks.contains { $0.templateID != block.templateID && figures($0)?.shortName == name }
        return hasTwin ? own.mark.map { "\(name) \($0)" } ?? block.title : name
    }

    func heads(_ block: LiveWorkout.Block) -> Heads {
        switch kind(block) {
        case .weighted, .weightedBodyweight, .assisted: Heads(load: WorkoutLogCopy.kilogramsHead, count: WorkoutLogCopy.repsHead)
        case .bodyweight: Heads(load: nil, count: WorkoutLogCopy.repsHead)
        case .timed: Heads(load: nil, count: WorkoutLogCopy.secondsHead)
        case .distance: Heads(load: WorkoutLogCopy.metresHead, count: WorkoutLogCopy.timeHead)
        }
    }

    /// The road or the river of the set whose clock runs. Nil for a ride, a swim and stairs.
    var setRoad: SetRoad? {
        workout.distanceClock.flatMap { clock in
            SetRoad(activity: workout.block(clock.row.block).flatMap(figures)?.activity?.type, last: last(clock.row))
        }
    }

    /// Nil when last time had no such set.
    func last(_ row: LiveWorkout.RowReference) -> LoggedSet? {
        guard let block = workout.block(row.block), let index = block.rows.firstIndex(where: { $0.id == row.row }) else { return nil }
        return LastTime.set(index, of: block.rows.map(\.set), in: figures(block)?.lastSets ?? [])
    }

    /// Every set, but of a run, a row or a ride only the rounds done and the
    /// next one: those after it are the same again, and `facts` counts them.
    func rows(_ block: LiveWorkout.Block) -> [Row] {
        let own = figures(block), kind = kind(block)
        let marks = SetComparison.marks(block.rows.map(\.set.kind)), records = LiveRecords(workout)
        let inPanel = workout.correcting ?? workout.current
        return zip(block.rows, marks).map { row, mark in
            let reference = LiveWorkout.RowReference(block: block.id, row: row.id), last = last(reference)
            let isDone = row.loggedAt != nil && reference != inPanel
            let beaten = isDone ? SetComparison.line(row.set, last: last, kind: kind) : nil
            let short = isDone ? SetComparison.fall(row.set, last: last, kind: kind) : nil
            return Row(id: reference, mark: mark, kind: row.set.kind,
                       state: reference == inPanel ? .current : row.loggedAt != nil ? .logged : .toDo,
                       last: beaten ?? short ?? last.flatMap { Self.lastWords($0, kind: kind) }
                           ?? (own?.isFirstTime == true && own?.lastSets.isEmpty == true ? WorkoutLogCopy.firstTime : nil),
                       beatsLast: beaten != nil, load: Self.load(row.set, kind: kind), count: Self.count(row.set, kind: kind),
                       xp: xp(row, own), hasRecord: !records.hits(for: row.id).isEmpty, fallsShort: short != nil)
        }
        .filter { kind != .distance || $0.state != .toDo }
    }

    /// Only a logged set has XP. A lift never done before is paid as one sum,
    /// so its rows stay blank before and after it.
    private func xp(_ row: LiveWorkout.SetRow, _ own: TrainExerciseFigures?) -> Row.XP {
        guard row.loggedAt != nil else { return .blank }
        if case .xp(let xp)? = reading?.rows[row.id] { return .figure(xp < 0 ? XPFormat.signed(xp) : XPFormat.whole(xp)) }
        return own?.isFirstTime == true && reading != nil && workout.figures.player.bodyMassKilograms != nil ? .blank : .waiting
    }

    private static func load(_ set: LoggedSet, kind: LiftEntryKind) -> String? {
        switch kind {
        case .weighted, .weightedBodyweight, .assisted: WorkoutLogCopy.weight(set.weightKilograms, kind: kind)
        case .distance: set.distanceMetres.map(WorkoutLogCopy.number)
        case .bodyweight, .timed: nil
        }
    }

    private static func count(_ set: LoggedSet, kind: LiftEntryKind) -> String? {
        switch kind {
        case .distance: set.durationSeconds.map(WorkoutLogCopy.clock)
        case .timed: set.durationSeconds.map(WorkoutLogCopy.number)
        case .weighted, .weightedBodyweight, .assisted, .bodyweight: set.repetitions.map(String.init)
        }
    }

    /// "80 × 8", "15", "45" or "400 m 1:31".
    private static func lastWords(_ set: LoggedSet, kind: LiftEntryKind) -> String? {
        let load = kind == .distance ? set.distanceMetres.map(WorkoutLogCopy.metres)
            : set.weightKilograms == 0 && kind != .weighted ? nil : load(set, kind: kind)
        let parts = [load, count(set, kind: kind)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: kind == .distance ? " " : " × ")
    }

    /// Where the workout stands for whoever is not on its page: the exercise
    /// the next set is of, and "Set 3 of 4". Nil once every set is done.
    var nextUp: (name: String, place: String?)? {
        guard let block = (workout.current?.block).flatMap(workout.block) else { return nil }
        return (name(block), Self.place(in: block, kind: kind(block)))
    }

    // MARK: - The others

    /// Those still to do, in the routine's order, without the one in hand and
    /// the one offered next. A superset's partner stays with all its sets done,
    /// because its last set is off the page the moment it is logged.
    var stillToCome: [LiveWorkout.Block] {
        let partners = Set(workout.superset(of: workout.inHand).map(\.id))
        return workout.blocks.filter {
            ($0.loggedCount < $0.rows.count || partners.contains($0.id)) && $0.id != workout.inHand && $0.id != workout.next
        }
    }

    /// The same where the finished ones have a place of their own below them.
    var toDo: [LiveWorkout.Block] { stillToCome.filter { !$0.isFinished } }

    /// Those with nothing left to do, in the workout's order, a superset's
    /// partner as any other. Without the one in hand, whose sets are above.
    var finished: [LiveWorkout.Block] { workout.blocks.filter { $0.isFinished && $0.id != workout.inHand } }

    /// "3 sets, 45 kg", and "Set 2 of 3, 28 kg" for one begun. The one in hand
    /// has its sets beside it, so it says only which.
    func facts(_ block: LiveWorkout.Block) -> String {
        func load(_ set: LoggedSet?) -> String? { set.flatMap { WorkoutLogCopy.load($0, kind: kind(block)) } }
        func with(_ load: String?) -> String { load.map { ", \($0)" } ?? "" }
        if let place = Self.place(in: block, kind: kind(block)) {
            if workout.inHand == block.id { return place }
            if block.loggedCount > 0 { return place + with(load(block.rows.first { $0.loggedAt == nil }?.set)) }
        }
        let sets = block.rows.map(\.set), working = sets.filter { !$0.isWarmUp }, counted = working.isEmpty ? sets : working
        // Sets of different weights have no one weight to name.
        return WorkoutLogCopy.sets(counted.count) + with(Set(counted.map(load)).count == 1 ? load(counted[0]) : nil)
    }

    /// "Set 3 of 4": warm-ups are not counted, as in the table. Nil once it is done.
    static func place(in block: LiveWorkout.Block, kind: LiftEntryKind) -> String? {
        guard let row = block.rows.first(where: { $0.loggedAt == nil }) else { return nil }
        guard !row.set.isWarmUp else { return WorkoutLogCopy.warmUp }
        let working = block.rows.filter { !$0.set.isWarmUp }
        return working.firstIndex { $0.id == row.id }.map {
            kind == .distance ? WorkoutLogCopy.round($0 + 1, of: working.count) : WorkoutLogCopy.setNumber($0 + 1, of: working.count)
        }
    }

    /// What an exercise still pays, or what it has paid once it is done or is
    /// the one in hand. Nil when nobody can say.
    func paidOrToCome(_ block: LiveWorkout.Block) -> String? {
        let isDone = block.loggedCount == block.rows.count
        guard isDone || workout.inHand == block.id && block.loggedCount > 0 else { return toCome(block) }
        let paid = block.rows.compactMap { row -> Double? in
            guard case .xp(let xp)? = reading?.rows[row.id] else { return nil }
            return xp
        } + [reading?.sums[block.id]].compactMap { $0 }
        return paid.isEmpty ? nil : XPFormat.whole(max(0, paid.reduce(0, +)))
    }

    func toCome(_ block: LiveWorkout.Block) -> String? { road?.blocks[block.id].map { XPFormat.whole(max(0, $0)) } }

    // MARK: - Under a hold's ring

    struct HoldLevel: Equatable {
        let skill: Skill
        let level: Int
        /// How far through its level the skill is with this workout's XP, 0 to 1.
        let progress: Double
        /// "893 to go".
        let xpToGo: String
    }

    /// The level the exercise works towards most, counted down by what the
    /// workout has earned. The level itself stays as it is until Save.
    func level(_ block: LiveWorkout.Block) -> HoldLevel? {
        guard let skill = figures(block)?.mainSkill else { return nil }
        return Self.level(skill, of: workout.figures.player, earning: reading?.xpBySkill[skill] ?? 0)
    }

    static func level(_ skill: Skill, of player: TrainPlayerFigures, earning xp: Double) -> HoldLevel {
        let before = player.totalsBefore.first { $0.skill == skill.rawValue }
        let totals = SkillTotals(skill: skill, earned: before?.earned ?? 0, granted: before?.granted ?? 0,
                                 decayed: before?.decayed ?? 0, muscleMemory: before?.muscleMemory ?? 0)
        let level = totals.level, now = totals.total + max(0, xp)
        guard level < LevelCurve.maximumLevel else { return HoldLevel(skill: skill, level: level, progress: 1, xpToGo: WorkoutLogCopy.topLevel) }
        let from = Double(LevelCurve.xp(forLevel: level)), next = Double(LevelCurve.xp(forLevel: level + 1)), left = (next - now).rounded(.up)
        guard left > 0 else {
            let reached = LevelCurve.level(forXP: Int(min(now, 1e15)))
            return HoldLevel(skill: skill, level: level, progress: 1, xpToGo: WorkoutLogCopy.levelAtSave(reached))
        }
        return HoldLevel(skill: skill, level: level, progress: min(1, max(0, (now - from) / (next - from))),
                         xpToGo: WorkoutLogCopy.toGo(XPFormat.whole(left)))
    }

    /// What comes after the hold going on: "Set 3 of 3" and its length, or the
    /// next exercise and its sets. Finish when there is nothing left.
    var afterHold: (title: String, detail: String?)? {
        guard let hold = workout.hold else { return nil }
        var done = workout
        done.settleHold(now: hold.endsAt)
        guard let row = done.current, let block = done.block(row.block), let set = done.row(row) else { return (WorkoutLogCopy.finish, nil) }
        let page = LiveWorkoutPresentation(workout: done, reading: nil, road: nil)
        guard row.block == hold.row.block, let place = Self.place(in: block, kind: kind(block)) else { return (page.name(block), page.facts(block)) }
        return (place, WorkoutLogCopy.clock(Double(HoldClock.target(set, last: page.last(row)))))
    }

    // MARK: - The set in hand

    /// The count the strip opens on and rings: the set's own where it is not the
    /// routine's, because the player changed it on the Lock Screen or took it
    /// back; else the routine's, else last time's, else eight. Steps of five
    /// seconds for a hold.
    func aim(_ row: LiveWorkout.RowReference) -> Int {
        guard let block = workout.block(row.block), let set = workout.row(row) else { return Self.usualAim }
        let sets = [set.target, last(row), set.set]
        let changed = set.set.repetitions == set.target?.repetitions ? nil : set.set.repetitions
        // One that is logged and being put right opens on what it says.
        let holds = set.loggedAt == nil ? sets : [set.set]
        let aim = kind(block) == .timed
            ? holds.lazy.compactMap { $0?.durationSeconds }.first.map { Int(($0 / Double(LiveWorkoutScorer.holdStep)).rounded()) }
            : changed ?? sets.lazy.compactMap { $0?.repetitions }.first
        return min(max(1, aim ?? Self.usualAim), LiveWorkoutScorer.stripLength(workout, row: row))
    }

    static let usualAim = 8
}

extension TrainExerciseFigures {
    /// The one it trains most.
    var mainSkill: Skill? { shares.max { $0.share < $1.share }.flatMap { Skill(rawValue: $0.skill) } }
}

/// A weight as it is typed and stepped.
enum LoadEntry {
    /// The finest change of weight there is on a bar or a machine.
    static let finest = 0.25

    /// "82.5" or "82,5". Nil until there is a weight in it that can be kept.
    static func parse(_ typed: String) -> Double? {
        guard let typed = Double(typed.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")),
              typed.isFinite, (0...LoggedWorkoutLimits.kilograms).contains(typed) else { return nil }
        return (typed / finest).rounded() * finest
    }

    /// Dumbbells go up in twos. Everything else goes up in the smallest pair of plates.
    static func step(mark: String?) -> Double { mark == "DB" ? 2 : 2.5 }

    static func stepped(_ kilograms: Double?, by step: Double) -> Double {
        min(max(0, (kilograms ?? 0) + step), LoggedWorkoutLimits.kilograms)
    }

    /// The words under the figure, or none where "kg" says it all.
    static func caption(kind: LiftEntryKind, mark: String?) -> String? {
        switch kind {
        case .weightedBodyweight: WorkoutLogCopy.added
        case .assisted: WorkoutLogCopy.ofHelp
        case .weighted: mark == "DB" ? WorkoutLogCopy.eachHand : nil
        case .bodyweight, .timed, .distance: nil
        }
    }
}

/// A distance and a time as they are typed.
enum DistanceEntry {
    static func metres(_ typed: String) -> Double? {
        guard let metres = Double(typed.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")),
              metres > 0, metres <= LoggedWorkoutLimits.metres else { return nil }
        return metres
    }

    /// The number keys have no colon, so the figures fill from the right as on
    /// a kitchen timer: 135 is 1:35.
    static func seconds(_ typed: String) -> Double? {
        let figures = typed.filter(\.isASCIIDigit)
        guard let number = Int(figures), figures.count <= 6 else { return nil }
        let seconds = Double(number / 10_000 * 3_600 + number / 100 % 100 * 60 + number % 100)
        return seconds >= 1 && seconds <= LoggedWorkoutLimits.length ? seconds : nil
    }

    /// The figures typed so far with their colons: "135" is shown as "1:35".
    static func shown(_ typed: String) -> String {
        var figures = String(typed.filter(\.isASCIIDigit).suffix(6).drop { $0 == "0" })
        while figures.count < 3 { figures = "0" + figures }
        let tail = figures.suffix(2), middle = figures.dropLast(2).suffix(2), head = figures.dropLast(4)
        return (head.isEmpty ? "" : "\(head):") + "\(middle):\(tail)"
    }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}

/// A logged set's XP on its way to the total, by the seconds since the tap: the
/// board `Hit` moment by moment. One function of the time draws a live set and
/// a photograph of any moment of one.
enum SetHitMotion {
    static let plateTime = 1.05
    /// The total waits for the plate, and then counts up in nine steps.
    static let landing = 0.89
    static let countStep = 0.042
    static let steps = 9
    /// When everything stands still again.
    static let end = 1.3
    static let roadTime = 0.6
    static let flashTime = 0.9
    static let swellTime = 0.42

    /// How far from the row to the total the plate is, 0 to 1, or nil when it is gone.
    static func plate(_ time: Double, rise: Double) -> (rise: Double, opacity: Double)? {
        guard time >= 0, time < plateTime else { return nil }
        let part = time / plateTime, first = min(6, rise), last = max(first, rise - 34)
        if part < 0.1 { return (first * part / 0.1, part / 0.1) }
        if part < 0.78 { return (first + (last - first) * bezier((part - 0.1) / 0.68, 0.45, 0.05, 0.4, 1), 1) }
        let rest = (part - 0.78) / 0.22, eased = rest * rest
        return (last + (rise - last) * eased, 1 - eased)
    }

    /// How much of the set's XP is in the total, 0 to 1.
    static func counted(_ time: Double) -> Double {
        time < landing ? 0 : min(1, (((time - landing) / countStep).rounded(.down)) / Double(steps))
    }

    /// The total as it is drawn while a set's XP joins it, or leaves it: by whole XP, and
    /// never past the workout's own figure, or it would turn back as it comes to rest.
    static func total(_ before: Double, gain: Double, at time: Double) -> Double {
        let part = counted(time), moved = (gain * part).rounded()
        return before + (part >= 1 ? gain : gain < 0 ? max(gain, moved) : min(gain, moved))
    }

    /// The total swells as the plate lands on it.
    static func swell(_ time: Double) -> Double {
        let part = (time - landing) / swellTime
        guard part > 0, part < 1 else { return 1 }
        // Both ways it begins fast and ends slowly, so it has settled as the count ends.
        let left = part < 0.35 ? 1 - part / 0.35 : 1 - (part - 0.35) / 0.65
        return 1 + 0.13 * (part < 0.35 ? 1 - left * left : left * left)
    }

    /// How bright the new row still is, 1 to 0.
    static func flash(_ time: Double) -> Double {
        let left = 1 - min(1, max(0, time / flashTime))
        return left * left
    }

    /// How far the road has gone to where the set leaves it, 0 to 1.
    static func road(_ time: Double) -> Double {
        let part = min(1, max(0, (time - landing) / roadTime))
        return part * part * (3 - 2 * part)
    }

    /// A strip opens 150 points to the right of its place and slides in.
    static let rollTime = 0.52
    static func roll(_ time: Double) -> Double { pow(1 - min(1, max(0, time / rollTime)), 3) }
    /// From here each count is where it is seen to be, and a second touch of the
    /// finger that logged the last set is over.
    static let still = 0.4

    /// A panel from the foot: 1 out of sight, 0 in place.
    static let riseTime = 0.26
    static func below(_ time: Double) -> Double { pow(1 - min(1, max(0, time / riseTime)), 2) }

    /// The height at `x` of the curve CSS calls `cubic-bezier(a, b, c, d)`.
    static func bezier(_ x: Double, _ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
        func at(_ t: Double, _ p: Double, _ q: Double) -> Double { 3 * (1 - t) * (1 - t) * t * p + 3 * (1 - t) * t * t * q + t * t * t }
        var low = 0.0, high = 1.0
        for _ in 0..<20 {
            let middle = (low + high) / 2
            if at(middle, a, c) < x { low = middle } else { high = middle }
        }
        return at((low + high) / 2, b, d)
    }
}
