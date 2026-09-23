import Foundation
import IronroadCore
import Testing

@testable import IronroadAppOrchestration

/// The Energy screen's visible words pass the app-wide speech rule (Ollie,
/// 2026-09-24: "workout" is reworded, not exempted), both in `EnergyCopy` and
/// in any sentence typed straight into the Energy views.
@Suite("Energy copy")
struct EnergyCopyTests {
    /// The Energy card, the detail screen and the Watch detail.
    static let energyViews = [
        "Apps/iOS/PhoneEnergyCard.swift",
        "Apps/iOS/PhoneEnergyDetailScreen.swift",
        "Apps/watchOS/WatchEnergyDetailScreen.swift"
    ]

    @Test("Every fixed Energy string passes the strict speech rule and is registered")
    func energyCopyPasses() {
        EnergyCopy.registerDisplayStrings()
        let entries = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "energyCopy" }
        #expect(entries.map(\.text) == EnergyCopy.allDisplayStrings)
        #expect(entries.map(\.text).contains(EnergyCopy.tierBadge(.normal)))
        for entry in entries {
            let violations = DisplayCopyPolicy.violations(in: entry.text, context: entry.context)
            #expect(violations.isEmpty, "\"\(entry.text)\" contains \(violations)")
        }
        #expect(EnergyCopy.tierBadge(.normal) == "NEXT ACTIVITY · FULL XP")
    }

    @Test("No string literal in the Energy views breaks the speech rule")
    func viewLiteralsPass() throws {
        var literals = 0
        for path in Self.energyViews {
            let source = try String(
                contentsOf: ReduceMotionGateTests.repositoryRoot.appendingPathComponent(path), encoding: .utf8
            )
            for literal in SwiftStringLiterals.shipped(in: source) {
                literals += 1
                #expect(DisplayCopyPolicy.violations(in: literal).isEmpty, "\(path): \"\(literal)\"")
            }
        }
        #expect(literals > 0, "the scan found no string literals, so it proved nothing")
    }

    @Test("The literal scan reads interpolated and multi-line strings and skips comments and DEBUG code")
    func scannerCatchesTheOldWording() {
        let source = #"""
        // "Completed workouts spend Energy." in a comment is not shown
        Text("REST RESTORES\nWORKOUTS SPEND")
        Text("\(count) after \(entry.title)")
        #if DEBUG
            #Preview("Energy card · long workout title") { }
        #endif
        Text("""
            Energy never blocks a workout.
            """)
        """#
        let literals = SwiftStringLiterals.shipped(in: source)
        #expect(literals.count == 3)
        #expect(literals.filter { !DisplayCopyPolicy.violations(in: $0).isEmpty }.count == 2)
        #expect(!literals.contains { $0.contains("Preview") || $0.contains("comment") })
    }
}

/// The contents of every string literal outside comments and `#if DEBUG`
/// blocks, with each interpolation replaced by a space.
enum SwiftStringLiterals {
    static func shipped(in source: String) -> [String] {
        literals(in: withoutDebugBlocks(source))
    }

    static func withoutDebugBlocks(_ source: String) -> String {
        var kept: [Substring] = []
        var depth = 0
        for line in source.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if depth > 0 {
                if trimmed.hasPrefix("#if") { depth += 1 }
                if trimmed.hasPrefix("#endif") { depth -= 1 }
                continue
            }
            if trimmed.hasPrefix("#if DEBUG") { depth = 1; continue }
            kept.append(line)
        }
        return kept.joined(separator: "\n")
    }

    static func literals(in source: String) -> [String] {
        MotionSiteScanner.literals(source)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
