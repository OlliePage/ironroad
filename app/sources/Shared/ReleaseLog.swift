import Foundation

/// The dated "What's new" log shown in Settings on iPhone and Watch.
///
/// The log is keyed by date, because a day can hold several releases. A day's
/// label is the newest one it had, "Version 60", and the app built from it
/// takes its own version from there (`tools/scripts/release_version.py`). The
/// content lives in
/// `app/sources/Shared/releases.json`, bundled into both apps the same way
/// `SkillAssets.manifest.json` is; see `CLAUDE.md`'s "Release log (What's
/// new)" section for who updates it and when.
public struct ReleaseLog: Decodable, Equatable, Sendable {
    public let version: Int
    public let releases: [Release]

    public struct Release: Decodable, Equatable, Identifiable, Sendable {
        public let date: String
        public let label: String?
        public let notes: [String]

        /// Dates are unique and already sortable; nothing else needs
        /// generating. (`game/tests/IronroadCoreTests/ReleaseLogFileTests.swift`
        /// enforces the uniqueness this relies on.)
        public var id: String { date }

        /// `date` read as a calendar day, or `nil` for a string that does
        /// not parse. Settings falls back to the raw string rather than
        /// showing nothing.
        public var displayDate: String {
            guard let parsed = ReleaseLog.parse(date: date) else { return date }
            return ReleaseLog.displayFormatter.string(from: parsed)
        }
    }

    /// Read once, like `BundledWorlds.loaded`: the bundle cannot change
    /// while the app runs.
    public static let current: ReleaseLog = load(from: .main)

    static let resourceName = "releases"

    private static let empty = ReleaseLog(version: 1, releases: [])

    /// Separated from `current` so tests can read a fixture bundle instead
    /// of the app's own, the same seam `BundledWorlds.load(from:)` uses.
    /// Never throws: a missing file, unreadable JSON or a future/unknown
    /// `version` all simply mean an empty log, not a crashed Settings
    /// screen.
    static func load(from bundle: Bundle) -> ReleaseLog {
        guard let url = bundle.url(forResource: resourceName, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let log = try? JSONDecoder().decode(ReleaseLog.self, from: data),
              log.version == 1
        else { return empty }
        return log
    }

    private static let gmt = TimeZone(identifier: "GMT")!

    /// `en_US_POSIX` for parsing the fixed `yyyy-MM-dd` shape: a POSIX-locale
    /// formatter never changes behaviour with the device's region or
    /// calendar settings, so "2026-09-27" always parses the same way.
    private static let parseFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = gmt
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    /// `en_GB` for display, so `.long` reads "27 September 2026" rather than
    /// POSIX's own "September 27, 2026" -- UK English throughout, per
    /// `HANDOVER.md`. Both formatters pin the time zone to GMT so the parsed
    /// day is exactly the day written in the JSON, whatever time zone the
    /// device is actually in.
    private static let displayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = gmt
        formatter.dateStyle = .long
        formatter.timeStyle = .none
        return formatter
    }()

    private static func parse(date: String) -> Date? {
        parseFormatter.date(from: date)
    }
}
