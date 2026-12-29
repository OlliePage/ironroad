import Foundation
import Testing

@testable import IronroadCore

/// Looks for the numbers of rules v7, or measures the ones there are: many
/// guesses in one process after one compile. Runs only when it is asked, with
/// one line of JSON:
///
///     IRONROAD_FIGHT_SWEEP='{"seeds":100,"tries":[{}]}' swift test --filter FightSweepTests
///
/// A try is what differs from the shipped numbers. The keys of
/// `CreatureStrength` go in "strength". With "fit": true the hit points are
/// found first, on seeds that the shares printed afterwards do not use.
@Suite("Fight numbers tried")
struct FightSweepTests {
    struct Try: Decodable {
        var name: String?
        var strength: [String: JSONValue]?
        var superEffectivePercent: Int?
        var notVeryEffectivePercent: Int?
        var stoneSkinsPerFight: Int?
        var fit: Bool?

        func rules(with strength: CreatureStrength) -> CombatRules {
            .hard(strength, superEffectivePercent: superEffectivePercent ?? CombatRules.v7.superEffectivePercent,
                  notVeryEffectivePercent: notVeryEffectivePercent ?? CombatRules.v7.notVeryEffectivePercent,
                  stoneSkinsPerFight: stoneSkinsPerFight ?? CombatRules.v7.stoneSkinsPerFight ?? 1)
        }

        /// The shipped numbers with this try's laid over them.
        func base() throws -> CreatureStrength {
            var whole = try JSONDecoder().decode([String: JSONValue].self, from: JSONEncoder().encode(CreatureStrength.v7))
            for (key, value) in strength ?? [:] {
                try #require(whole[key] != nil, "\(key) is not one of CreatureStrength's numbers")
                whole[key] = value
            }
            return try JSONDecoder().decode(CreatureStrength.self, from: JSONEncoder().encode(whole))
        }
    }

    struct Plan: Decodable {
        var seeds: UInt64?
        /// Everything stops after this many seconds, a try half done too.
        var seconds: Double?
        var tries: [Try]
    }

    enum JSONValue: Codable, Equatable {
        case number(Int), numbers([Int]), named([String: Int])
        init(from decoder: any Decoder) throws {
            let one = try decoder.singleValueContainer()
            if let value = try? one.decode(Int.self) {
                self = .number(value)
            } else if let value = try? one.decode([Int].self) {
                self = .numbers(value)
            } else {
                self = .named(try one.decode([String: Int].self))
            }
        }
        func encode(to encoder: any Encoder) throws {
            var one = encoder.singleValueContainer()
            switch self {
            case .number(let value): try one.encode(value)
            case .numbers(let value): try one.encode(value)
            case .named(let value): try one.encode(value)
            }
        }
    }

    /// One creature at one level.
    struct Cell: Sendable {
        let species: Species
        let level: Int
    }

    static let asked = ProcessInfo.processInfo.environment["IRONROAD_FIGHT_SWEEP"]
    static let levels = [5, 10, 20, 30, 40, 50, 60, 70, 80, 90]
    /// Seeds a fit is made on. Never the ones it is judged on.
    static let fitSeeds: ClosedRange<UInt64> = 10_001...10_040

    static func cells(_ strength: CreatureStrength) -> [Cell] {
        SpeciesRegistry.all.flatMap { species in
            levels.filter { $0 >= strength.ownLevel(of: species) }.map { Cell(species: species, level: $0) }
        }
    }

    struct OutOfTime: Error {}

    /// `work` for everything in `items` at once, answers in the items' order.
    /// Past `end` it stops with `OutOfTime`; one piece is at most 700 fights.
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
        let seeds = 1...max(1, plan.seeds ?? 100)
        let begun = Date.now
        let end = begun.addingTimeInterval(plan.seconds ?? 480)
        print("kitMeasured: " + FightDifficultyTests.levels.map {
            "\($0): \(FightPlayer.shopKit(at: $0, rules: .v7))"
        }.joined(separator: ", "))
        for (index, one) in plan.tries.enumerated() {
            let name = one.name ?? "try \(index + 1)"
            do {
                var strength = try one.base()
                if one.fit == true {
                    strength = try await Self.fitted(strength, one, until: end)
                    print("FITTED \(name) after \(Int(Date.now.timeIntervalSince(begun))) s: \(try Self.written(strength))")
                }
                try await Self.report(name, strength, one.rules(with: strength), seeds: seeds, until: end)
                print("  after \(Int(Date.now.timeIntervalSince(begun))) s")
            } catch is OutOfTime {
                print("STOPPED in try \(index + 1) of \(plan.tries.count), \(name): out of time")
                break
            }
        }
    }

    static func written(_ strength: CreatureStrength) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return String(decoding: try encoder.encode(strength), as: UTF8.self)
    }

    // MARK: Fitting hit points

    /// Every creature's hit points at every level for the share of wins aimed
    /// at, then drawn together into one row a kind and one figure a creature.
    static func fitted(_ start: CreatureStrength, _ one: Try, until end: Date) async throws -> CreatureStrength {
        let cells = Self.cells(start)
        let found = try await together(cells, until: end) { cell -> Double in
            let id = cell.species.id.rawValue
            let aim = cell.species.isBoss ? 0.5 : 0.75
            var alone = start
            alone.hitPointsPercent[id] = 100
            let whole = Double(alone.meeting(cell.species, against: cell.level).hitPoints)
            // In logarithms: as many times too few as too many.
            var (low, high) = (log(0.1), log(10.0))
            for _ in 0..<7 {
                guard Date.now < end else { throw OutOfTime() }
                let middle = (low + high) / 2
                alone.hitPointsPercent[id] = max(1, Int((exp(middle) * 100).rounded()))
                let share = try FightPlayer.tenth.meets(
                    .creature(cell.species), level: cell.level, seeds: fitSeeds, rules: one.rules(with: alone)).share
                if share > aim { low = middle } else { high = middle }
            }
            return log(whole) + (low + high) / 2
        }
        var strength = start
        strength.hitPointsPercent = [:]
        let stands = cells.map { start.level(of: $0.species, against: $0.level) }
        strength.rowLevels = Set(stands).sorted()
        // The blows keep their line at the new levels.
        strength.heaviestBlow = strength.rowLevels.map { level in line(start.rowLevels, start.heaviestBlow, at: level) }
        for isBoss in [true, false] {
            let own = cells.indices.filter { cells[$0].species.isBoss == isBoss }
            var creature: [String: Double] = [:]
            var row: [Int: Double] = [:]
            for _ in 0..<30 {
                for level in strength.rowLevels {
                    let here = own.filter { stands[$0] == level }
                    guard !here.isEmpty else { continue }
                    row[level] = here.map { found[$0] - (creature[cells[$0].species.id.rawValue] ?? 0) }.reduce(0, +)
                        / Double(here.count)
                }
                for id in Set(own.map { cells[$0].species.id.rawValue }) {
                    let its = own.filter { cells[$0].species.id.rawValue == id }
                    creature[id] = its.map { found[$0] - (row[stands[$0]] ?? 0) }.reduce(0, +) / Double(its.count)
                }
            }
            for (id, value) in creature { strength.hitPointsPercent[id] = Int((exp(value) * 100).rounded()) }
            // A level nobody of this kind stands at takes its neighbours' line,
            // and none is easier than the level before it.
            let known = row.keys.sorted()
            var values = strength.rowLevels.map { level -> Int in
                line(known, known.map { Int(exp(row[$0] ?? 0).rounded()) }, at: level)
            }
            for index in values.indices.dropFirst() { values[index] = max(values[index], values[index - 1]) }
            if isBoss { strength.bossHitPoints = values } else { strength.lesserHitPoints = values }
        }
        return strength
    }

    static func line(_ levels: [Int], _ values: [Int], at level: Int) -> Int {
        guard let first = levels.first, let last = levels.last, level > first else { return values.first ?? 1 }
        guard level < last else { return values.last ?? 1 }
        let upper = levels.firstIndex { level <= $0 } ?? levels.count - 1
        return values[upper - 1] + (values[upper] - values[upper - 1]) * (level - levels[upper - 1])
            / (levels[upper] - levels[upper - 1])
    }

    // MARK: Telling

    static func report(
        _ name: String, _ strength: CreatureStrength, _ rules: CombatRules, seeds: ClosedRange<UInt64>,
        until end: Date
    ) async throws {
        let cells = Self.cells(strength)
        typealias Shares = [FightPlayer.Tally]
        let shares: [Shares] = try await together(cells, until: end) { cell in
            let foe = FightPlayer.Opponent.creature(cell.species)
            let bareBacked = cell.species.isBoss
            return try [
                FightPlayer.careless.meets(foe, level: cell.level, seeds: seeds, rules: rules),
                FightPlayer.careless.meets(foe, level: cell.level, seeds: seeds, rules: rules, kit: .best),
                FightPlayer.first.meets(foe, level: cell.level, seeds: seeds, rules: rules),
                FightPlayer.tenth.meets(foe, level: cell.level, seeds: seeds, rules: rules),
                FightPlayer.tenth.meets(foe, level: cell.level, seeds: seeds, rules: rules, kit: .best),
                bareBacked ? FightPlayer.tenth.meets(foe, level: cell.level, seeds: seeds, rules: rules, kit: .brokenArmour) : .init(),
                bareBacked ? FightPlayer.tenth.meets(foe, level: cell.level, seeds: seeds, rules: rules, kit: .broken) : .init()
            ]
        }
        func told(_ tally: FightPlayer.Tally) -> String {
            tally.fights == 0 ? "-" : "\(Int((tally.share * 100).rounded()))%/\((tally.averageTurns * 10).rounded() / 10)t"
        }
        func pooled(_ rows: [Shares]) -> Shares {
            rows.reduce(Shares(repeating: .init(), count: 7)) { sum, row in zip(sum, row).map { $0 + $1 } }
        }
        print("TRY \(name): careless, careless in the best gear, first, known, known in the best gear, broken armour, broken")
        for isBoss in [true, false] {
            let rows = cells.indices.filter { cells[$0].species.isBoss == isBoss }
            print("  \(isBoss ? "bosses" : "the rest") in all: \(pooled(rows.map { shares[$0] }).map(told).joined(separator: " "))")
            for species in SpeciesRegistry.all where species.isBoss == isBoss {
                let its = rows.filter { cells[$0].species.id == species.id }
                let byLevel = its.map { "L\(cells[$0].level) \(shares[$0].prefix(4).map(told).joined(separator: " "))" }
                print("    \(species.id.rawValue): \(pooled(its.map { shares[$0] }).map(told).joined(separator: " ")) | "
                      + byLevel.joined(separator: " | "))
            }
        }
        for ahead in [0, FightDifficultyTests.softness, 10] {
            let rows = try await together(levels, until: end) { level in
                try FightPlayer.allCases.map {
                    try $0.meets(.formerSelf(ahead: ahead), level: level, seeds: seeds, rules: rules)
                }
            }
            let all = rows.reduce(Shares(repeating: .init(), count: 3)) { sum, row in zip(sum, row).map { $0 + $1 } }
            print("    former_self \(ahead) ahead: \(all.map(told).joined(separator: " ")) | "
                  + zip(levels, rows).map { "L\($0) \($1.map(told).joined(separator: " "))" }.joined(separator: " | "))
        }
        print("  NUMBERS \(try written(strength))")
    }
}
