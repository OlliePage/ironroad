import Foundation
import Testing

@testable import Ironroad

/// `ReleaseLog.load(from:)` -- the loading seam behind the bundled "What's
/// new" log Settings reads on both iPhone and Watch.
@Suite("Release log")
struct ReleaseLogTests {

    /// Writes a `releases.json` into a throwaway bundle directory, the same
    /// shape `BundledWorldsTests.bundle(containing:)` uses for
    /// `BundledWorlds.json`.
    private func bundle(containing json: String) throws -> Bundle {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("ReleaseLogTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true
        )
        try Data(json.utf8).write(
            to: directory.appendingPathComponent("releases.json")
        )
        return try #require(Bundle(url: directory))
    }

    private let good = """
    {"version":1,"releases":[
      {"date":"2026-09-27","label":"Server v13","notes":["First note.","Second note."]},
      {"date":"2026-09-20","label":null,"notes":["Earlier note."]}
    ]}
    """

    @Test("Both releases decode, newest first, with an optional label")
    func decodesReleases() throws {
        let log = ReleaseLog.load(from: try bundle(containing: good))
        #expect(log.version == 1)
        #expect(log.releases.map(\.date) == ["2026-09-27", "2026-09-20"])
        #expect(log.releases[0].label == "Server v13")
        #expect(log.releases[0].notes == ["First note.", "Second note."])
        #expect(log.releases[1].label == nil)
        #expect(log.releases[0].id == "2026-09-27")
    }

    @Test("A build with no releases file simply has no log")
    func absentFileIsNotAnError() throws {
        let empty = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("ReleaseLogTests-empty-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: empty, withIntermediateDirectories: true
        )
        let log = ReleaseLog.load(from: try #require(Bundle(url: empty)))
        #expect(log.version == 1)
        #expect(log.releases.isEmpty)
    }

    @Test("Unreadable, future-versioned or malformed files fall back to empty, never crash")
    func refusesWhatItCannotTrust() throws {
        let cases = [
            "not json at all",
            #"{"version":2,"releases":[{"date":"2026-09-27","notes":["x"]}]}"#,
            #"{"version":1}"#,
            #"{"version":1,"releases":[{"date":"2026-09-27"}]}"#
        ]
        for json in cases {
            let log = ReleaseLog.load(from: try bundle(containing: json))
            #expect(log.releases.isEmpty, "expected an empty log for: \(json)")
        }
    }

    @Test("Display date reads as a fixed GMT calendar day, in UK long style")
    func displayDateDoesNotShiftDay() {
        // Regression: an unfixed formatter can read a UTC midnight as the
        // previous day in a negative-offset time zone, or the next day in a
        // positive one. Pinning both parsing and display to GMT rules that
        // out regardless of where this test (or a player's phone) runs.
        let release = ReleaseLog.Release(date: "2026-09-27", label: nil, notes: ["x"])
        #expect(release.displayDate == "27 September 2026")
    }

    @Test("An unparseable date falls back to the raw string rather than nothing")
    func unparseableDateFallsBackToRawString() {
        let release = ReleaseLog.Release(date: "not-a-date", label: nil, notes: ["x"])
        #expect(release.displayDate == "not-a-date")
    }

    @Test("The app bundle's real releases.json decodes end to end")
    func bundledReleasesDecodes() throws {
        // The one test that exercises the real bundled file rather than a
        // hand-made fixture, the same role
        // `BundledBakeStoreTests.bundledDefaultBakeDecodes()` plays for the
        // avatar bake index: it exists so a malformed committed file fails
        // here rather than silently showing an empty "What's new" screen.
        let log = ReleaseLog.load(from: .main)
        #expect(log.version == 1)
        #expect(!log.releases.isEmpty)
        #expect(log.releases[0].notes.allSatisfy { !$0.isEmpty })
    }
}
