import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// `account-xp`: each skill of one account in both logs, as they were last set
/// side by side, and then its history, newest first. It works nothing out, so
/// it needs only the database and costs the server nothing to speak of.
enum AccountXPReport {
    enum ReadError: Error, CustomStringConvertible {
        case olderDatabase, nothingYet

        var description: String {
            switch self {
            case .olderDatabase: "This database was last used by an older server, which kept no history of XP."
            case .nothingYet: "Nothing is kept for this account. Look at the id in account-list."
            }
        }
    }

    /// - Parameter since: A day in UTC, as 2026-12-29.
    static func text(databasePath: String, user: UserID, skill: Skill?, since: String?) throws -> String {
        try IronroadDatabase.existing(path: databasePath, readOnly: true).writer.read { db in
            guard try db.tableExists("xp_history") else { throw ReadError.olderDatabase }
            return try text(in: db, user: user, skill: skill, since: since)
        }
    }

    static func text(in db: Database, user: UserID, skill: Skill?, since: String?) throws -> String {
        let lines = try Row.fetchAll(db, sql: """
            SELECT * FROM xp_history WHERE user_id = :user AND (:skill IS NULL OR skill = :skill)
                AND (:since IS NULL OR recorded_at >= CAST(strftime('%s', :since) AS INTEGER)) ORDER BY id DESC
            """, arguments: ["user": user.rawValue, "skill": skill?.rawValue, "since": since])
        let checks = try Row.fetchAll(db, sql: """
            SELECT * FROM xp_check WHERE user_id = :user AND (:skill IS NULL OR skill = :skill)
                AND checked_at = (SELECT checked_at FROM xp_check WHERE user_id = :user ORDER BY id DESC LIMIT 1) ORDER BY id
            """, arguments: ["user": user.rawValue, "skill": skill?.rawValue])
        guard !lines.isEmpty || !checks.isEmpty else { throw ReadError.nothingYet }

        var said: [String] = []
        if let first = checks.first {
            let apart = checks.filter { abs(difference($0)) > 1 }
            said.append("Compared \(time(first["checked_at"])), \(occasion(first["occasion"])): "
                + (apart.isEmpty ? "both logs agree." : "\(apart.count) of \(checks.count) differ."))
            said.append(row("Skill", "Records", "Phone", "Difference", "Level"))
            for check in checks {
                let books: Double = check["books_xp"], phone: Double = check["phone_xp"], name: String = check["skill"]
                let level = Skill(rawValue: name).map { SkillTotals(skill: $0, earned: phone, granted: 0).level }
                said.append(row(name, xp(books), xp(phone), signed(phone - books), level.map { "\($0)" } ?? ""))
            }
            said += apart.map(parting)
        }
        if let sent = try Row.fetchOne(db, sql: "SELECT * FROM xp_sent WHERE user_id = ? ORDER BY id DESC LIMIT 1", arguments: [user.rawValue]) {
            let scoring = (sent["scoring_version"] as Int?).map { ", scoring version \($0)" } ?? ""
            said.append("The phone's figures were last kept \(time(sent["sent_at"])), from server \(sent["server_version"] as String)\(scoring).")
        }
        said += ["", "History, newest first (UTC)"]
        said += lines.map { line -> String in
            let own: Double = line["own_lines_xp"], after: Double = line["xp_after"], level: Int = line["level_after"]
            let why = words(XPHistoryReason(rawValue: line["reason"]))
                + (own == 0 ? "" : " (its own lines, \(signed(own)), went with it)")
            return "\(time(line["happened_at"]))  " + row(line["skill"], signed(line["xp"]), xp(after), "level \(level)") + "  " + why
        }
        return said.joined(separator: "\n")
    }

    private static func difference(_ check: Row) -> Double { (check["phone_xp"] as Double) - (check["books_xp"] as Double) }

    /// The first entry in which a skill's two figures part.
    private static func parting(_ check: Row) -> String {
        let skill: String = check["skill"]
        guard let at: Double = check["parted_at"], let books: Double = check["books_entry_xp"],
              let phone: Double = check["phone_entry_xp"] else { return "\(skill): no single entry differs." }
        func both(_ name: String, _ books: String, _ phone: String, _ unit: String = "") -> String {
            let one = check[books] as Double?, other = check[phone] as Double?
            guard one != nil || other != nil else { return "" }
            func number(_ value: Double?) -> String { value.map { $0.formatted(.number.grouping(.never)) + unit } ?? "none" }
            return "; \(name) \(number(one)) and \(number(other))"
        }
        let reason = (check["parted_reason"] as String?).flatMap(XPHistoryReason.init(rawValue:))
        return "\(skill) parts first at \(words(reason)) of \(time(at)): "
            + "records \(xp(books)) XP, phone \(xp(phone)) XP"
            + both("body weight", "books_body_mass_kg", "phone_body_mass_kg", " kg")
            + both("scoring version", "books_scoring_version", "phone_scoring_version") + "."
    }

    private static func words(_ reason: XPHistoryReason?) -> String {
        switch reason {
        case .opening: "opening balance"
        case .workout: "a workout"
        case .wonBack: "XP won back"
        case .fading: "fading"
        case .grant: "a lamp or other grant"
        case .correction: "a correction"
        case .deletion: "a deleted workout"
        case nil: "an entry"
        }
    }

    private static func occasion(_ word: String) -> String {
        switch XPCheckOccasion(rawValue: word) {
        case .start: "when the server started"
        case .day: "at the end of the day"
        case .change: "after a change"
        case nil: word
        }
    }

    private static func time(_ seconds: Double) -> String {
        Date(timeIntervalSince1970: seconds).formatted(.iso8601).prefix(16).replacingOccurrences(of: "T", with: " ")
    }

    private static func xp(_ value: Double) -> String { String(format: "%.1f", value) }
    private static func signed(_ value: Double) -> String { String(format: "%+.1f", value) }

    /// The first column to the left, the others to the right.
    private static func row(_ name: String, _ others: String...) -> String {
        others.reduce(name.padding(toLength: 13, withPad: " ", startingAt: 0)) { line, other in
            line + "  " + String(repeating: " ", count: max(0, 10 - other.count)) + other
        }
    }
}
