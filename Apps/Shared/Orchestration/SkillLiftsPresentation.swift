import Foundation
import IronroadCore

/// One row of a skill's lifts list, everything already formatted for
/// display (`design/concepts/records/2026-09-22-1-skill-lifts.png`).
public struct SkillLiftRow: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    /// "best 112.5 kg" | "Best: bodyweight" | nil when never tried.
    public let bestText: String?
    /// "512" | "0"
    public let countText: String
    public let countCaption: String
    /// Variant template IDs, most-logged first.
    public let pictureTemplateIDs: [String]
    public let isTried: Bool
}

/// One workout in a lift's history, newest first.
public struct LiftHistoryRow: Identifiable, Equatable, Sendable {
    public let id: String
    /// "14 Sep 2026"
    public let dateText: String
    /// "12.5 kg × 10", one per working set, in the order lifted. No
    /// equipment marks: Ollie dropped them on 28 Sep 2026 as adding nothing.
    public let sets: [String]
}

/// Pure formatting and filtering for the skill lifts list and one lift's
/// record page, over the payloads `LiftRecords` builds server-side. Plan
/// 2026-09-27, Task 11.
public enum SkillLiftsPresentation {
    /// Only lifts already logged: the server still lists never-tried lifts
    /// for older builds, but browsing new exercises is Hevy's job.
    public static func loggedLifts(_ payload: SkillLiftsPayload) -> [LiftRecordPayload] {
        payload.lifts.filter { $0.sessions > 0 }
    }

    public static func rows(_ payload: SkillLiftsPayload) -> [SkillLiftRow] {
        loggedLifts(payload).map(row)
    }

    public static func historyRows(_ payload: LiftSessionsPayload) -> [LiftHistoryRow] {
        payload.sessions.map { session in
            LiftHistoryRow(
                id: session.workoutID,
                dateText: date(session.endedAt),
                sets: session.sets.map { set in
                    LiftRecordCopy.historySet(
                        kilograms: set.weightKilograms.flatMap { $0 > 0 ? kilograms($0) : nil },
                        loadKind: set.loadKind,
                        reps: set.repetitions.flatMap { $0 > 0 ? trimmedDecimal($0) : nil }
                    )
                }
            )
        }
    }

    /// Not `private`: `LogLiftsPresentation` (the Log tab's merged Lifts
    /// view, plan sh-log-lifts) reuses this same row shape from another file
    /// in this target rather than duplicating it.
    static func row(_ lift: LiftRecordPayload) -> SkillLiftRow {
        let bestText: String?
        if lift.sessions == 0 {
            bestText = nil
        } else if let best = lift.bestEstimatedOneRepMaxKilograms {
            bestText = LiftRecordCopy.best(kilograms: kilograms(best))
        } else {
            bestText = LiftRecordCopy.bestBodyweight
        }

        let pictureTemplateIDs = lift.variants
            .sorted { $0.sessions > $1.sessions }
            .map(\.templateID)

        return SkillLiftRow(
            id: lift.key,
            name: lift.name,
            bestText: bestText,
            countText: count(lift.sessions),
            countCaption: LiftRecordCopy.timesUnit,
            pictureTemplateIDs: pictureTemplateIDs,
            isTried: lift.sessions > 0
        )
    }

    /// "112.5 kg", "100 kg": en_GB, at most one decimal.
    public static func kilograms(_ value: Double) -> String {
        "\(trimmedDecimal(value)) kg"
    }

    /// < 1,000 kg: "850 kg"; < 100 t: "12.5 t"; else "1,479 t".
    public static func volume(_ kilograms: Double) -> String {
        guard kilograms >= 1_000 else {
            return "\(groupedInteger(kilograms)) kg"
        }
        let tonnes = kilograms / 1_000
        guard tonnes >= 100 else {
            return "\(trimmedDecimal(tonnes)) t"
        }
        return "\(groupedInteger(tonnes)) t"
    }

    /// "20,036"
    public static func count(_ value: Int) -> String {
        groupingFormatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    /// "14 Jan 2021", en_GB, Europe/London.
    public static func date(_ value: Date) -> String {
        dateFormatter.string(from: value)
    }

    private static func groupedInteger(_ value: Double) -> String {
        groupingFormatter.string(from: NSNumber(value: value.rounded())) ?? String(Int(value.rounded()))
    }

    /// At most one decimal place, trailing zero dropped, en_GB grouping.
    /// The shared formatter is never reconfigured per call: callers format from
    /// several threads, and its zero-to-one fraction digits already drop ".0".
    private static func trimmedDecimal(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        return oneDecimalFormatter.string(from: NSNumber(value: rounded)) ?? String(rounded)
    }

    private static let groupingFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.groupingSeparator = ","
        formatter.maximumFractionDigits = 0
        return formatter
    }()

    private static let oneDecimalFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.groupingSeparator = ","
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 1
        return formatter
    }()

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = TimeZone(identifier: "Europe/London")
        formatter.dateFormat = "d MMM yyyy"
        return formatter
    }()
}

/// The game's one XP formatter, on the iPhone and the Watch alike (app audit
/// R2): whole XP, British thousands grouping whatever the device's region,
/// rounding half to even, never negative. XP is stored to fractions of a
/// point, but the player only ever sees whole XP, so a total, a ledger row
/// and a receipt tile always agree. A signed figure (a decay loss, a change)
/// formats its magnitude here and adds its own sign.
///
/// It lives in this SwiftPM-tested target so `XPFormatTests` pins it under
/// `swift test`; `XPFormatScanTests` fails on a second XP formatter in `Apps/`.
public enum XPFormat {
    /// "16,435" for 16,434.61; "0" for a negative amount; "—" when there is no
    /// finite figure to show.
    public static func text(_ value: Double) -> String {
        guard value.isFinite else { return "—" }
        let whole = max(0, value).rounded(.toNearestOrEven)
        // Far beyond any reachable XP total; only keeps `Int(_:)` from trapping.
        return text(Int(min(whole, 1e15)))
    }

    public static func text(_ value: Int) -> String {
        max(0, value).formatted(.number.locale(locale))
    }

    private static let locale = Locale(identifier: "en_GB")
}
