import Foundation
import IronroadCore

/// One row of the Log tab's merged Lifts view: the lift itself (needed to
/// push `PhoneLiftRecordScreen`) alongside the same formatted row shape
/// `PhoneSkillLiftsSection` already uses, so the two lists render with one
/// row view.
public struct LogLiftRow: Identifiable, Equatable, Sendable {
    public let lift: LiftRecordPayload
    public let row: SkillLiftRow
    /// True when doing this lift would tick or advance an unfinished,
    /// non-struck diary task (owner decision, 28 Sep 2026) — any of the
    /// row's equipment variants' template ids, trained or not, appears in
    /// some open task's `advancingTemplateIDs`.
    public let isDiaryMarked: Bool
    public var id: String { row.id }
    public var skill: Skill { lift.skill }

    public init(lift: LiftRecordPayload, row: SkillLiftRow, isDiaryMarked: Bool = false) {
        self.lift = lift
        self.row = row
        self.isDiaryMarked = isDiaryMarked
    }
}

/// Merge, sort and search for the Log tab's Lifts view (plan sh-log-lifts):
/// every lift the player has done across every lifting skill, most-done
/// first, with a name search. Pure and independent of SwiftUI or the
/// network, so it is unit-testable on its own.
public enum LogLiftsPresentation {
    /// Every lift with `sessions > 0` across `payloads`, one row per `key` —
    /// when two skills' payloads name the same key (Hevy's own template can
    /// be tagged into more than one skill's lift table), the entry with more
    /// sessions wins. Order otherwise follows first appearance; callers sort
    /// separately with `sorted(_:)`.
    public static func merge(_ payloads: [SkillLiftsPayload]) -> [LiftRecordPayload] {
        var bestByKey: [String: LiftRecordPayload] = [:]
        var order: [String] = []
        for payload in payloads {
            for lift in payload.lifts where lift.sessions > 0 {
                if let existing = bestByKey[lift.key] {
                    if lift.sessions > existing.sessions {
                        bestByKey[lift.key] = lift
                    }
                } else {
                    bestByKey[lift.key] = lift
                    order.append(lift.key)
                }
            }
        }
        return order.compactMap { bestByKey[$0] }
    }

    /// Most-done first: sessions descending, then repetitions descending,
    /// then name (locale-aware, case-insensitive), then `key` as a final,
    /// fully deterministic tie-break.
    public static func sorted(_ lifts: [LiftRecordPayload]) -> [LiftRecordPayload] {
        lifts.sorted { a, b in
            if a.sessions != b.sessions { return a.sessions > b.sessions }
            if a.repetitions != b.repetitions { return a.repetitions > b.repetitions }
            let comparison = a.name.localizedCaseInsensitiveCompare(b.name)
            if comparison != .orderedSame { return comparison == .orderedAscending }
            return a.key < b.key
        }
    }

    /// Case- and diacritic-insensitive substring match against a lift's
    /// name. An empty or whitespace-only query matches everything.
    public static func search(_ lifts: [LiftRecordPayload], query: String) -> [LiftRecordPayload] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return lifts }
        let foldedQuery = fold(trimmed)
        return lifts.filter { fold($0.name).contains(foldedQuery) }
    }

    /// `search(_:query:)` then `sorted(_:)`, mapped to display rows —
    /// the one call the view needs once it already has the merged lifts.
    /// `diaries` is the cached book (nil when diaries are off or not yet
    /// loaded, in which case no row is ever marked and nothing errors).
    public static func rows(_ lifts: [LiftRecordPayload], query: String, diaries book: DiariesPayload? = nil) -> [LogLiftRow] {
        let advancing = advancingTemplateIDs(book)
        return sorted(search(lifts, query: query)).map { lift in
            let marked = advancing.map { ids in lift.variants.contains { ids.contains($0.templateID) } } ?? false
            return LogLiftRow(lift: lift, row: SkillLiftsPresentation.row(lift), isDiaryMarked: marked)
        }
    }

    /// The union of every unfinished, non-struck task's advancing template
    /// ids across the whole book. Nil (not merely empty) when there is no
    /// book at all, so `rows(_:query:diaries:)` can tell "diaries off" apart
    /// from "diaries on, nothing currently advances".
    static func advancingTemplateIDs(_ book: DiariesPayload?) -> Set<String>? {
        guard let book else { return nil }
        var ids = Set<String>()
        for diary in book.diaries {
            for tier in diary.tiers {
                for task in tier.tasks {
                    guard let advancing = task.advancingTemplateIDs else { continue }
                    ids.formUnion(advancing)
                }
            }
        }
        return ids
    }

    /// The status line to show above the list, across every loaded skill:
    /// the most severe state wins (a failed import over a still-counting
    /// one, over a complete or disabled one), so one skill's trouble is
    /// never hidden by another's clean status. Nil once nothing is loaded.
    public static func historyStatus(_ payloads: [SkillLiftsPayload]) -> LiftHistoryStatusPayload? {
        payloads.map(\.history).min { severity($0.state) < severity($1.state) }
    }

    private static func severity(_ state: LiftHistoryState) -> Int {
        switch state {
        case .failed: 0
        case .waiting, .counting: 1
        case .complete, .disabled: 2
        }
    }

    private static func fold(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_GB"))
    }
}

// MARK: - Collections

/// What the Log's Collections tab shows (audit 3 Oct 2026, F45). It opens
/// straight onto the item collection with Pets as a second section, never a
/// menu of links. Each part stands on its own: a missing store costs only
/// its own section, which becomes a plain message, so the tab is never an
/// empty panel. The tab is offered while either part can be shown.
public enum LogCollectionsPresentation {
    public enum Part: Hashable, Sendable {
        case items
        case pets
    }

    public enum Section: Hashable, Sendable {
        case items
        case pets
        case unavailable(Part)
    }

    public static func showsTab(hasItemLog: Bool, hasPets: Bool) -> Bool {
        hasItemLog || hasPets
    }

    /// Always one section per part, item collection first.
    public static func sections(hasItemLog: Bool, hasPets: Bool) -> [Section] {
        [hasItemLog ? .items : .unavailable(.items),
         hasPets ? .pets : .unavailable(.pets)]
    }

    public static func unavailableMessage(_ part: Part) -> String {
        switch part {
        case .items: "Your item collection can't be shown here yet."
        case .pets: "Your pets can't be shown here yet."
        }
    }
}
