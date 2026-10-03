import Foundation
import Testing

@testable import IronroadCore

/// Audit PC7 guards that read the app's own source and fixtures off disk,
/// the same root-finding approach `ReleaseLogFileTests` uses: these files
/// belong to no SwiftPM target, so this is the free gate that holds them.
@Suite("Energy copy tells the server's truth")
struct EnergyCopyTruthTests {
    /// Three `deletingLastPathComponent()`s from this file (file,
    /// `IronroadCoreTests`, `Tests`) reach the repo root.
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// Every app file that draws an Energy forecast, an Energy history row
    /// or a workout's Energy outcome.
    private static let energySurfaces = [
        "Apps/iOS/PhoneEnergyCard.swift",
        "Apps/iOS/PhoneEnergyDetailScreen.swift",
        "Apps/iOS/PhoneHomeScreen.swift",
        "Apps/iOS/PhoneAdventureLogScreen.swift",
        "Apps/Shared/RecoveryEnergyPresentation.swift",
        "Apps/watchOS/WatchEnergyDetailScreen.swift"
    ]

    // MARK: - F16: no raw routine title in Energy copy

    /// The audit fixture's own routine title, read from the fixture rather
    /// than retyped, so the guard follows the fixture.
    private static func fixtureRoutineTitle() throws -> String {
        struct Workout: Decodable { let title: String }
        let data = try Data(contentsOf: root.appendingPathComponent("qa/fixtures/full-body-a.json"))
        return try JSONDecoder().decode(Workout.self, from: data).title
    }

    private static func workoutEntry(title: String, delta: Int = -23) -> RecoveryEnergyLedgerEntry {
        RecoveryEnergyLedgerEntry(
            event: RecoveryEnergyEvent(
                id: "workout:fixture",
                kind: .workout,
                effectiveAt: Date(timeIntervalSince1970: 1_800_000_000),
                requestedDelta: delta,
                title: title,
                detail: nil,
                sleepDurationSeconds: nil
            ),
            balanceBefore: 23,
            appliedDelta: delta,
            balanceAfter: 23 + delta
        )
    }

    @Test("No Energy string contains the fixture's raw routine title")
    func energyStringsUseTheDisplayTitle() throws {
        let raw = try Self.fixtureRoutineTitle()
        #expect(raw == "Reintro - Full Body A (4 to 6 weeks)")
        let entry = Self.workoutEntry(title: raw)
        for text in [entry.displayTitle, entry.changeSummary, entry.accessibilitySummary] {
            #expect(!text.contains(raw), "\(text)")
        }
        #expect(entry.displayTitle == "Full Body A")
        #expect(entry.changeSummary == "-23 after Full Body A")
    }

    @Test(
        "Display titles drop programme scaffolding",
        arguments: [
            ("Reintro - Full Body A (4 to 6 weeks)", "Full Body A"),
            ("PPL – Push", "Push"),
            ("Week 2: Upper [deload]", "Upper"),
            ("Upper Body", "Upper Body"),
            ("  Legs   day  ", "Legs day"),
            ("(4 to 6 weeks)", "Workout")
        ]
    )
    func displayTitles(raw: String, expected: String) {
        #expect(WorkoutDisplayTitle.make(raw) == expected)
    }

    @Test("Sleep and rest rows keep their own titles; a zero change still shows its sign")
    func otherKindsKeepTheirTitles() {
        let sleep = RecoveryEnergyLedgerEntry(
            event: RecoveryEnergyEvent(
                id: "sleep:night", kind: .sleep,
                effectiveAt: Date(timeIntervalSince1970: 1_800_000_000),
                requestedDelta: 27, title: "Sleep recovery - night", detail: nil,
                sleepDurationSeconds: 28_800
            ),
            balanceBefore: 50, appliedDelta: 27, balanceAfter: 77
        )
        #expect(sleep.displayTitle == "Sleep recovery - night")
        #expect(sleep.changeSummary == "+27 from sleep")
        #expect(Self.workoutEntry(title: "Upper", delta: 0).changeSummary == "+0 after Upper")
    }

    @Test("Energy views never print an entry's raw title")
    func energyViewsUseDisplayTitle() throws {
        let pattern = try NSRegularExpression(pattern: #"\b(entry|latest)\??\.title\b"#)
        for path in Self.energySurfaces {
            let text = try Self.source(path)
            let range = NSRange(text.startIndex..., in: text)
            #expect(pattern.firstMatch(in: text, range: range) == nil, "\(path)")
        }
    }

    // MARK: - F05/F15: no forecast from the balance alone

    @Test("No app file forecasts from the balance alone or hard-codes a multiplier")
    func noHardCodedForecast() throws {
        let apps = Self.root.appendingPathComponent("Apps")
        let files = FileManager.default.enumerator(at: apps, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" } ?? []
        #expect(!files.isEmpty)
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            let name = file.path.replacingOccurrences(of: Self.root.path + "/", with: "")
            #expect(!text.contains("RecoveryEnergyXPCalculator.tier(for:"), "\(name)")
            #expect(!text.contains("× XP\""), "\(name)")
            #expect(!text.contains("nextWorkoutHeadline"), "\(name)")
        }
    }

    @Test("Every Energy surface renders outcome copy through the one shared function")
    func outcomeCopyIsShared() throws {
        for path in Self.energySurfaces {
            let text = try Self.source(path)
            #expect(!text.contains("outcome.headline"), "\(path)")
            #expect(!text.contains("outcome.explanation"), "\(path)")
            #expect(!text.contains("Recovery evidence was incomplete"), "\(path)")
        }
    }
}
