import Foundation
import Testing

@testable import IronroadCore

/// Looks for the numbers of rules v7, or measures the ones there are: many
/// guesses in one process after one compile. Runs only when it is asked, with
/// one line of JSON:
///
///     IRONROAD_FIGHT_SWEEP='{}' swift test --filter FightSweepTests
///
/// measures what ships. With "blows", a list of percentages, it looks for the
/// numbers first: every creature's hit points at every level for each strength
/// of blow, then the best row of blows, then the hit points again on more seeds.
/// Shares are always printed for seeds that no number was found on. "strength"
/// lays other values over the shipped `CreatureStrength`, by its own names.
@Suite("Fight numbers tried")
struct FightSweepTests {
    struct Plan: Decodable {
        var strength: [String: JSONValue]?
        var superEffectivePercent: Int?
        var notVeryEffectivePercent: Int?
        var unguardedHeavyPercent: Int?
        var stoneSkinsPerFight: Int?
        var blows: [Int]?
        /// Tried for `formerSelfPercentPerLevelAhead`.
        var ahead: [Int]?
        var seeds: UInt64?
        /// Everything stops after this many seconds, a search half done too.
        var seconds: Double?

        func rules(with strength: CreatureStrength) -> CombatRules {
            .hard(strength, superEffectivePercent: superEffectivePercent ?? CombatRules.v7.superEffectivePercent,
                  notVeryEffectivePercent: notVeryEffectivePercent ?? CombatRules.v7.notVeryEffectivePercent,
                  unguardedHeavyPercent: unguardedHeavyPercent ?? CombatRules.v7.unguardedHeavyPercent,
                  stoneSkinsPerFight: stoneSkinsPerFight ?? CombatRules.v7.stoneSkinsPerFight ?? 1)
        }

        /// The shipped numbers with this plan's laid over them.
        func base() throws -> CreatureStrength {
            var whole = try JSONDecoder().decode([String: JSONValue].self, from: JSONEncoder().encode(CreatureStrength.v7))
            for (key, value) in strength ?? [:] {
                try #require(whole[key] != nil, "\(key) is not one of CreatureStrength's numbers")
                whole[key] = value
            }
            return try JSONDecoder().decode(CreatureStrength.self, from: JSONEncoder().encode(whole))
        }
    }

    enum JSONValue: Codable, Equatable {
        case number(Int), numbers([Int]), rows([String: [Int]])
        init(from decoder: any Decoder) throws {
            let one = try decoder.singleValueContainer()
            if let value = try? one.decode(Int.self) {
                self = .number(value)
            } else if let value = try? one.decode([Int].self) {
                self = .numbers(value)
            } else {
                self = .rows(try one.decode([String: [Int]].self))
            }
        }
        func encode(to encoder: any Encoder) throws {
            var one = encoder.singleValueContainer()
            switch self {
            case .number(let value): try one.encode(value)
            case .numbers(let value): try one.encode(value)
            case .rows(let value): try one.encode(value)
            }
        }
    }

    typealias Tally = FightPlayer.Tally

    /// One creature at one level.
    struct Cell: Sendable {
        let species: Species
        let level: Int
        var name: String { "\(species.id.rawValue) L\(level)" }
    }

    struct OutOfTime: Error {}

    static let asked = ProcessInfo.processInfo.environment["IRONROAD_FIGHT_SWEEP"]

    static func cells(_ strength: CreatureStrength, at levels: [Int]) -> [Cell] {
        SpeciesRegistry.all.flatMap { species in
            levels.filter { $0 >= strength.ownLevel(of: species) }.map { Cell(species: species, level: $0) }
        }
    }

    /// `work` for everything in `items` at once, answers in the items' order.
    /// Past `end` it stops with `OutOfTime`; one piece is a few hundred fights.
    static func together<Item: Sendable, Answer: Sendable>(
        _ items: [Item], until end: Date, _ work: @escaping @Sendable (Item) throws -> Answer
    ) async throws -> [Answer] {
        try await withThrowingTaskGroup(of: (Int, Answer).self) { group in
            for (index, item) in items.enumerated() {
                group.addTask {
                    guard Date.now < end else { throw OutOfTime() }
                    return (index, try work(item))
                }
            }
            var answers = [Answer?](repeating: nil, count: items.count)
            for try await (index, answer) in group { answers[index] = answer }
            return answers.compactMap(\.self)
        }
    }

    @Test("Numbers tried", .enabled(if: FightSweepTests.asked != nil), .timeLimit(.minutes(10)))
    func sweep() async throws {
        let plan = try JSONDecoder().decode(Plan.self, from: Data(try #require(Self.asked).utf8))
        let begun = Date.now
        let end = begun.addingTimeInterval(plan.seconds ?? 480)
        func after() -> String { "after \(Int(Date.now.timeIntervalSince(begun))) s" }
        var strength = try plan.base()
        print("KITS " + strength.rowLevels.map {
            "\($0): \(FightPlayer.shopKit(at: $0, rules: .v7))"
        }.joined(separator: ", "))
        do {
            if let blows = plan.blows {
                strength = try await Self.found(strength, blows: blows, plan, until: end)
                let creatures = try Self.written(strength)
                print("NUMBERS \(after()): \(creatures)")
                strength.formerSelfHitPointsPercent = try await Self.formerSelf(strength, plan, until: end)
                let everything = try Self.written(strength)
                print("NUMBERS \(after()), the former self's too: \(everything)")
            }
            let seeds = 1...max(1, plan.seeds ?? 100)
            try await Self.report(strength, at: strength.rowLevels, plan, seeds: seeds, until: end)
            print("  \(after())")
            try await Self.reportFormerSelf(strength, plan, seeds: seeds, until: end)
            print("  \(after())")
            // Between two rows, where a new weapon is one level away.
            try await Self.report(strength, at: [3, 8, 13, 19, 24, 29, 34, 44, 49, 54, 59, 64, 69, 74, 79, 84, 93], plan,
                                  seeds: seeds, until: end, onlyLimits: true)
            print("  \(after())")
        } catch is OutOfTime {
            print("STOPPED \(after()): out of time")
        }
    }

    static func written(_ strength: CreatureStrength) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return String(decoding: try encoder.encode(strength), as: UTF8.self)
    }

    // MARK: Looking

    /// The share of wins aimed at for a creature whose blows are known.
    static func aim(_ species: Species) -> Double { species.isBoss ? 0.5 : 0.75 }

    /// The hit points between `low` and `high` at which `share` comes to `aim`,
    /// looked for in logarithms: as many times too few as too many.
    static func hitPoints(
        from low: Double, to high: Double, steps: Int, aim: Double, until end: Date, share: (Int) throws -> Double
    ) throws -> Double {
        var (low, high) = (log(low), log(high))
        for _ in 0..<steps {
            guard Date.now < end else { throw OutOfTime() }
            let middle = (low + high) / 2
            if try share(max(1, Int(exp(middle).rounded()))) > aim { low = middle } else { high = middle }
        }
        return exp((low + high) / 2)
    }

    struct Guess: Sendable {
        let blow: Int
        let cell: Cell
    }

    struct Tried: Sendable {
        let cell: Cell
        let blow: Int
        let hitPoints: Double
        let careless: Tally, best: Tally, first: Tally, known: Tally

        /// How far from the targets it is. 0 is on all of them.
        var fault: Double {
            let turns: Double = known.averageTurns
            var fault: Double = max(0, careless.share - 0.01) * 300
            fault += max(0, best.share - 0.02) * 60
            fault += max(0, turns - 11) * 3
            fault += max(0, 5 - turns) * 3
            // A boss is to beat a stranger, and an ordinary creature not always.
            if cell.species.isBoss { fault += max(0, first.share - 0.3) * 20 }
            return fault
        }
    }

    static func found(
        _ start: CreatureStrength, blows: [Int], _ plan: Plan, until end: Date
    ) async throws -> CreatureStrength {
        let levels = start.rowLevels
        let cells = Self.cells(start, at: levels)
        let base = start.heaviestBlow
        func row(_ percent: Int) -> [Int] { base.map { $0 * percent / 100 } }
        let rows = blows.map(row)
        let tries = blows.indices.flatMap { blow in cells.map { Guess(blow: blow, cell: $0) } }
        let tried: [Tried] = try await together(tries, until: end) { guess in
            let (blow, cell) = (guess.blow, guess.cell)
            var alone = start
            alone.heaviestBlow = rows[blow]
            let foe = FightPlayer.Opponent.creature(cell.species)
            func rules(_ hitPoints: Int) -> CombatRules {
                alone.hitPoints[cell.species.id.rawValue] = levels.map { _ in hitPoints }
                return plan.rules(with: alone)
            }
            let hitPoints = try Self.hitPoints(from: 15, to: 12_000, steps: 8, aim: aim(cell.species), until: end) {
                try FightPlayer.tenth.meets(foe, level: cell.level, seeds: 10_001...10_040, rules: rules($0)).share
            }
            let set = rules(Int(hitPoints.rounded()))
            func meets(_ player: FightPlayer, _ kit: FightPlayer.Kit = .shop) throws -> Tally {
                try player.meets(foe, level: cell.level, seeds: 20_001...20_050, rules: set, kit: kit)
            }
            return Tried(cell: cell, blow: blow, hitPoints: hitPoints, careless: try meets(.careless),
                         best: try meets(.careless, .best), first: try meets(.first), known: try meets(.tenth))
        }
        // One strength of blow a level, never weaker than the level before it,
        // with the least fault over all the creatures met there.
        var faults: [[Double]] = []
        for (index, level) in levels.enumerated() {
            var row: [Double] = []
            for blow in blows.indices {
                let here = tried.filter { $0.blow == blow && $0.cell.level == level }
                let fault = here.isEmpty ? 0 : here.map(\.fault).reduce(0, +) / Double(here.count)
                let columns: [[Tally]] = [here.map(\.careless), here.map(\.best), here.map(\.first), here.map(\.known)]
                let shares: [String] = columns.map { told($0.reduce(Tally(), +)) }
                print("BLOW L\(level) \(rows[blow][index]): fault \((fault * 10).rounded() / 10); careless, in the best "
                      + "gear, first, known \(shares.joined(separator: " "))")
                if let worst = here.max(by: { $0.fault < $1.fault }), worst.fault > 1 {
                    print("    worst \(worst.cell.name): \(told(worst.careless)) \(told(worst.best)) \(told(worst.known))")
                }
                row.append(fault + abs(log(Double(blows[blow]) / 100)) / 10)
            }
            faults.append(row)
        }
        let chosen = Self.least(faults) { index, before, now in rows[before][index - 1] <= rows[now][index] }
        var strength = start
        strength.heaviestBlow = levels.indices.map { rows[chosen[$0]][$0] }
        print("BLOWS \(strength.heaviestBlow)")
        // The hit points again, on more seeds and close around what was found.
        let near = Dictionary(uniqueKeysWithValues: tried.filter { tried in
            levels.firstIndex(of: tried.cell.level).map { chosen[$0] == tried.blow } ?? false
        }.map { ($0.cell.name, $0.hitPoints) })
        let settled = strength
        let exact = try await together(cells, until: end) { cell -> Double in
            var alone = settled
            let around = near[cell.name] ?? 100
            return try Self.hitPoints(
                from: around / 1.5, to: around * 1.5, steps: 6, aim: aim(cell.species), until: end
            ) { hitPoints in
                alone.hitPoints[cell.species.id.rawValue] = levels.map { _ in hitPoints }
                return try FightPlayer.tenth.meets(
                    .creature(cell.species), level: cell.level, seeds: 30_001...30_200, rules: plan.rules(with: alone)).share
            }
        }
        for species in SpeciesRegistry.all {
            let own = cells.indices.filter { cells[$0].species.id == species.id }
            let at = Dictionary(uniqueKeysWithValues: own.map { (cells[$0].level, Int(exact[$0].rounded())) })
            // Below its own level it is what it is there, and it never falls.
            var last = own.first.map { Int(exact[$0].rounded()) } ?? 1
            strength.hitPoints[species.id.rawValue] = levels.map { level in
                let here = at[level] ?? last
                if here < last { print("FALLS \(species.id.rawValue) L\(level): \(here) after \(last), held there") }
                last = max(last, here)
                return last
            }
        }
        return strength
    }

    /// The choice at every step with the least sum of `faults`, where each two
    /// neighbours are `allowed`.
    static func least(_ faults: [[Double]], allowed: (Int, Int, Int) -> Bool) -> [Int] {
        guard let first = faults.first else { return [] }
        var sums = first
        var ways = first.indices.map { [$0] }
        for index in faults.indices.dropFirst() {
            var (nextSums, nextWays) = ([Double](), [[Int]]())
            for now in faults[index].indices {
                let from = sums.indices.filter { sums[$0] < .infinity && allowed(index, $0, now) }.min { sums[$0] < sums[$1] }
                nextSums.append(from.map { sums[$0] + faults[index][now] } ?? .infinity)
                nextWays.append(from.map { ways[$0] + [now] } ?? [])
            }
            (sums, ways) = (nextSums, nextWays)
        }
        return sums.indices.min { sums[$0] < sums[$1] }.map { ways[$0] } ?? []
    }

    /// What a former self needs of its own hit points at each level for an even
    /// fight with somebody exactly as strong who knows it.
    static func formerSelf(_ start: CreatureStrength, _ plan: Plan, until end: Date) async throws -> [Int] {
        try await together(start.rowLevels, until: end) { level in
            var alone = start
            return Int(try hitPoints(from: 30, to: 2_000, steps: 8, aim: 0.5, until: end) { percent in
                alone.formerSelfHitPointsPercent = start.rowLevels.map { _ in percent }
                return try FightPlayer.tenth.meets(
                    .formerSelf(ahead: 0), level: level, seeds: 30_001...30_200, rules: plan.rules(with: alone)).share
            }.rounded())
        }
    }

    // MARK: Telling

    static func told(_ tally: Tally) -> String {
        tally.fights == 0 ? "-"
            : "\((tally.share * 1_000).rounded() / 10)%/\((tally.averageTurns * 10).rounded() / 10)t"
    }

    static func reportFormerSelf(
        _ start: CreatureStrength, _ plan: Plan, seeds: ClosedRange<UInt64>, until end: Date
    ) async throws {
        for percent in plan.ahead ?? [start.formerSelfPercentPerLevelAhead] {
            var strength = start
            strength.formerSelfPercentPerLevelAhead = percent
            let rules = plan.rules(with: strength)
            for ahead in [-10, -3, 0, 1, FightDifficultyTests.softness, 10] {
                let levels = strength.rowLevels.filter { $0 + ahead >= LevelCurve.minimumLevel }
                let rows = try await together(levels, until: end) { level in
                    try FightPlayer.allCases.map {
                        try $0.meets(.formerSelf(ahead: ahead), level: level, seeds: seeds, rules: rules)
                    }
                }
                let all: [Tally] = FightPlayer.allCases.indices.map { player in
                    rows.map { $0[player] }.reduce(Tally(), +)
                }
                print("FORMER SELF \(percent)% a level, \(ahead) ahead (careless, first, known): "
                      + all.map(told).joined(separator: " ") + " | "
                      + zip(levels, rows).map { "L\($0) \($1.map(told).joined(separator: " "))" }.joined(separator: " | "))
            }
        }
    }

    static func report(
        _ strength: CreatureStrength, at levels: [Int], _ plan: Plan, seeds: ClosedRange<UInt64>, until end: Date,
        onlyLimits: Bool = false
    ) async throws {
        let cells = Self.cells(strength, at: levels)
        let rules = plan.rules(with: strength)
        let names = ["careless", "careless in the best gear", "first", "known", "known in the best gear",
                     "known in broken armour", "known with everything broken"]
        let shares: [[Tally]] = try await together(cells, until: end) { cell in
            func meets(_ player: FightPlayer, _ kit: FightPlayer.Kit = .shop) throws -> Tally {
                try player.meets(.creature(cell.species), level: cell.level, seeds: seeds, rules: rules, kit: kit)
            }
            let short = onlyLimits
            return [
                try meets(.careless), try meets(.careless, .best), try meets(.first), try meets(.tenth),
                try short ? .init() : meets(.tenth, .best), try short ? .init() : meets(.tenth, .brokenArmour),
                try short ? .init() : meets(.tenth, .broken)
            ]
        }
        func pooled(_ indices: [Int]) -> String {
            let columns: [String] = names.indices.map { column in
                let tallies: [Tally] = indices.map { shares[$0][column] }
                return told(tallies.reduce(Tally(), +))
            }
            return columns.joined(separator: " ")
        }
        print("SHARES at \(levels): \(names.joined(separator: ", "))")
        for isBoss in [true, false] {
            let rows = cells.indices.filter { cells[$0].species.isBoss == isBoss }
            print("  \(isBoss ? "bosses" : "the rest") in all: \(pooled(rows))")
            for level in levels { print("    L\(level): \(pooled(rows.filter { cells[$0].level == level }))") }
            for species in SpeciesRegistry.all where species.isBoss == isBoss && !onlyLimits {
                let its = rows.filter { cells[$0].species.id == species.id }
                print("    \(species.id.rawValue): \(pooled(its)) | " + its.map {
                    "L\(cells[$0].level) \(shares[$0].prefix(4).map(told).joined(separator: " "))"
                }.joined(separator: " | "))
            }
        }
        // One line for each pair outside its limit, with what explains it.
        for (cell, share) in zip(cells, shares) {
            let isBoss = cell.species.isBoss
            var over: [String] = []
            if share[0].share > 0.01 { over.append("careless wins \(told(share[0]))") }
            if share[1].share > 0.01 { over.append("careless in the best gear wins \(told(share[1]))") }
            if isBoss, share[2].share > 0.3 { over.append("a first meeting is won \(told(share[2]))") }
            if share[2].share > share[3].share + 0.05 { over.append("first \(told(share[2])) beats known \(told(share[3]))") }
            if !(isBoss ? 0.35...0.65 : 0.6...0.9).contains(share[3].share) { over.append("known wins \(told(share[3]))") }
            if !(4...12).contains(share[3].averageTurns) { over.append("known takes \(share[3].averageTurns) turns") }
            guard !over.isEmpty else { continue }
            let met = strength.meeting(cell.species, against: cell.level)
            func brought(_ player: FightPlayer, _ kit: FightPlayer.Kit) -> String {
                let input = player.input(against: .creature(cell.species), level: cell.level, rules: rules, kit: kit)
                let block = (try? FightState(input: input, rules: rules))?.blockValue ?? 0
                let weapon = input.weapon?.rawValue ?? "bare hands"
                let body = input.character
                return "\(weapon) armour \(input.armourDefence) stamina \(body.stamina)+\(body.staminaRegen) "
                    + "hit points \(body.hitPoints) block \(block)"
            }
            let blows = met.moves.map(\.power)
            let weak = met.weakness?.rawValue ?? "-"
            let resists = met.resistances.map(\.rawValue)
            let parts: [String] = [
                "LIMIT \(cell.name): \(over.joined(separator: "; "))",
                "it has \(met.hitPoints) hit points, defence \(met.defence), blows \(blows), weak \(weak), resists \(resists)",
                "careless \(brought(.careless, .shop))",
                "best \(brought(.careless, .best))",
                "known \(brought(.tenth, .shop))"
            ]
            print(parts.joined(separator: " | "))
        }
    }
}
