import Foundation
import IronroadCore
import Testing

/// Validates the content of `app/sources/Shared/releases.json` by reading it
/// straight off disk, the same root-finding approach
/// `LevelUpNotificationContentTests.nativeFixturePair()` uses for
/// `app/sources/Fixtures/...`. The file itself belongs to no SwiftPM target --
/// XcodeGen bundles it into both apps by globbing the `app/sources/Shared`
/// directory -- so this is the only place its content is checked by the
/// free gate (`./tools/scripts/test.sh`).
///
/// This is a content check, not the loader: `ReleaseLog.load(from:)` (see
/// `app/tests/Shared/ReleaseLogTests.swift`) only has to survive a malformed
/// file, not prove this one is well written. Those are deliberately
/// different jobs.
@Suite("Release log content")
struct ReleaseLogFileTests {
    private struct File: Decodable {
        let version: Int
        let releases: [Entry]
    }

    private struct Entry: Decodable {
        let date: String
        let label: String?
        let notes: [String]
    }

    private static let maxNoteLength = 100

    /// `#123`, a PR number, or `(pr-foo)`, a node id -- neither means
    /// anything to the player reading Settings.
    private static let referencePattern = try! NSRegularExpression(
        pattern: #"#\d+|\(pr-[^)]*\)"#, options: [.caseInsensitive]
    )

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    /// `game/tests/IronroadCoreTests/ReleaseLogFileTests.swift` -> up three
    /// components (file, `IronroadCoreTests`, `Tests`) reaches the repo root.
    private static var releasesJSONURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("app/sources/Shared/releases.json")
    }

    @Test("version 1, non-empty, newest first, and every entry well formed")
    func fileIsValid() throws {
        let data = try Data(contentsOf: Self.releasesJSONURL)
        let file = try JSONDecoder().decode(File.self, from: data)
        #expect(file.version == 1)
        #expect(!file.releases.isEmpty, "releases.json has no entries")

        var previousDate: Date?
        var previousDateString: String?
        var seenDates = Set<String>()
        for entry in file.releases {
            guard let parsed = Self.dateFormatter.date(from: entry.date) else {
                Issue.record("releases.json: \"\(entry.date)\" is not a valid yyyy-MM-dd date")
                continue
            }
            #expect(
                seenDates.insert(entry.date).inserted,
                "releases.json: \"\(entry.date)\" appears more than once"
            )
            if let previousDate, let previousDateString {
                #expect(
                    parsed < previousDate,
                    """
                    releases.json: "\(entry.date)" is not strictly older than the previous \
                    entry "\(previousDateString)" (dates must be newest first)
                    """
                )
            }
            if let label = entry.label, label != "Welcome" {
                #expect(
                    label.range(of: "^Version [1-9][0-9]*$", options: .regularExpression) != nil,
                    "releases.json: \(entry.date) label is \"\(label)\"; write it as \"Version 60\""
                )
            }
            previousDate = parsed
            previousDateString = entry.date

            #expect(!entry.notes.isEmpty, "releases.json: \(entry.date) has no notes")
            for note in entry.notes {
                let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
                #expect(
                    trimmed == note,
                    "releases.json: \(entry.date) note is not trimmed: \"\(note)\""
                )
                #expect(!trimmed.isEmpty, "releases.json: \(entry.date) has an empty note")
                #expect(
                    trimmed.count <= Self.maxNoteLength,
                    """
                    releases.json: \(entry.date) note is \(trimmed.count) characters, over the \
                    \(Self.maxNoteLength) limit: "\(note)"
                    """
                )
                #expect(
                    DeveloperWords.found(in: trimmed).isEmpty,
                    "releases.json: \(entry.date) note uses developer words \(DeveloperWords.found(in: trimmed)): \"\(note)\""
                )
                let range = NSRange(trimmed.startIndex..., in: trimmed)
                #expect(
                    Self.referencePattern.firstMatch(in: trimmed, range: range) == nil,
                    """
                    releases.json: \(entry.date) note names a PR or node id, not what a player \
                    would notice: "\(note)"
                    """
                )
            }
        }
    }
}
