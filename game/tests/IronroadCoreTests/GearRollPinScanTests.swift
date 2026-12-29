import Foundation
import Testing

/// A test that pins `dropRoll` wants exact loot. Gear rolls come from their
/// own `gearRoll` closure (ruling R6), which defaults to `Double.random`, and
/// a gear win is a loot-box row, so a pinned `dropRoll` without a pinned
/// `gearRoll` gains an unexpected weapon now and then. A source scan, because
/// the flake is too rare for any one run to show.
@Suite("Tests that pin drop rolls pin gear rolls too")
struct GearRollPinScanTests {
    private static let constructors = ["SQLiteDerivedAwardStore(", "ScoringWorkoutProcessor("]

    /// "path:line" of every construction that passes `dropRoll:` without `gearRoll:`.
    static func unpinnedGearRolls(in source: String, path: String) -> [String] {
        let code = SwiftLiteralMask.mask(source)
        var found: [String] = []
        for constructor in constructors {
            let token = Array(constructor.utf8)
            var index = 0
            while index + token.count <= code.count {
                guard Array(code[index..<index + token.count]) == token else { index += 1; continue }
                var depth = 0, end = index + token.count - 1
                repeat {
                    if code[end] == UInt8(ascii: "(") { depth += 1 }
                    if code[end] == UInt8(ascii: ")") { depth -= 1 }
                    end += 1
                } while depth > 0 && end < code.count
                let call = String(decoding: code[index..<end], as: UTF8.self)
                if call.contains("dropRoll:"), !call.contains("gearRoll:") {
                    let line = code[..<index].filter { $0 == UInt8(ascii: "\n") }.count + 1
                    found.append("\(path):\(line)")
                }
                index = end
            }
        }
        return found
    }

    @Test("the check flags a pinned drop roll alone and spares a pinned pair, a comment and a pilot roll")
    func checkCanFail() {
        #expect(Self.unpinnedGearRolls(in: "SQLiteDerivedAwardStore(database: d, dropRoll: { f(0) })", path: "x") == ["x:1"])
        #expect(Self.unpinnedGearRolls(in: "ScoringWorkoutProcessor(a: b,\n dropRoll: { 0 },\n gearRoll: { _ in 0.999 })", path: "x").isEmpty)
        #expect(Self.unpinnedGearRolls(in: "// SQLiteDerivedAwardStore(database: d, dropRoll: { 0 })", path: "x").isEmpty)
        #expect(Self.unpinnedGearRolls(in: "SQLiteDerivedAwardStore(database: d, pilotDropRoll: { 0 })", path: "x").isEmpty)
    }

    @Test("every test that pins dropRoll on a scoring processor or Health award store also pins gearRoll")
    func everyPinnedDropRollPinsGearRoll() throws {
        let offenders = try SwiftLiteralMask.swiftFiles(under: "game/tests").flatMap {
            Self.unpinnedGearRolls(in: $0.source, path: $0.path)
        }
        #expect(offenders.isEmpty, "pass gearRoll: { _ in 0.999 } beside dropRoll: \(offenders)")
    }
}
