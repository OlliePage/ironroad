import Foundation
import IronroadCore

/// Which lifts `SkillLiftsPresentation.rows(_:filter:)` keeps.
public enum SkillLiftsFilter: CaseIterable, Sendable, Equatable, Hashable {
    case all
    case logged
    case never
}

/// One row of a skill's lifts list, everything already formatted for
/// display (`design/concepts/records/2026-09-22-1-skill-lifts.png`).
public struct SkillLiftRow: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    /// Variant marks, de-duplicated, in variant order; nil marks skipped.
    public let marks: [String]
    /// "best 112.5 kg" | "Best: bodyweight" | nil when never tried.
    public let bestText: String?
    /// "512" | "0"
    public let countText: String
    public let countCaption: String
    /// Variant template IDs, most-logged first.
    public let pictureTemplateIDs: [String]
    public let isTried: Bool
}

/// Pure formatting and filtering for the skill lifts list and one lift's
/// record page, over the payloads `LiftRecords` builds server-side. Plan
/// 2026-09-27, Task 11.
public enum SkillLiftsPresentation {
    public static func rows(_ payload: SkillLiftsPayload, filter: SkillLiftsFilter) -> [SkillLiftRow] {
        let lifts: [LiftRecordPayload]
        switch filter {
        case .all: lifts = payload.lifts
        case .logged: lifts = payload.lifts.filter { $0.sessions > 0 }
        case .never: lifts = payload.lifts.filter { $0.sessions == 0 }
        }
        return lifts.map(row)
    }

    /// Not `private`: `LogLiftsPresentation` (the Log tab's merged Lifts
    /// view, plan sh-log-lifts) reuses this same row shape from another file
    /// in this target rather than duplicating it.
    static func row(_ lift: LiftRecordPayload) -> SkillLiftRow {
        var seenMarks = Set<String>()
        var marks: [String] = []
        for variant in lift.variants {
            guard let mark = variant.mark, !seenMarks.contains(mark) else { continue }
            seenMarks.insert(mark)
            marks.append(mark)
        }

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
            marks: marks,
            bestText: bestText,
            countText: count(lift.sessions),
            countCaption: LiftRecordCopy.timesUnit,
            pictureTemplateIDs: pictureTemplateIDs,
            isTried: lift.sessions > 0
        )
    }

    public static func filterLabel(_ filter: SkillLiftsFilter, payload: SkillLiftsPayload) -> String {
        switch filter {
        case .all: LiftRecordCopy.filterAll(payload.total)
        case .logged: LiftRecordCopy.filterLogged(payload.tried)
        case .never: LiftRecordCopy.filterNever(payload.total - payload.tried)
        }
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
    private static func trimmedDecimal(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        oneDecimalFormatter.maximumFractionDigits = rounded == rounded.rounded() ? 0 : 1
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
