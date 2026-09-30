import Foundation
import IronroadCore

/// Validate the read contract without recalculating a standard or its award.
/// Numbers and attainment remain the server's historical projection.
enum StrengthStandardsReadValidation {
    static func validate(_ report: StrengthStandardsPayload) throws {
        let definitions = StrengthStandardsRegistry.standards
        guard report.standards.count == definitions.count,
              Set(report.standards.map(\.id)) == Set(definitions.map(\.id)),
              report.achieved == report.standards.filter(\.achieved).count,
              report.awarded == report.standards.filter(\.awarded).count else { throw invalid }
        for row in report.standards {
            guard let definition = definitions.first(where: { $0.id == row.id }),
                  row.skill == definition.skill.rawValue,
                  !row.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !row.requirement.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  row.progress.isFinite, row.progress >= 0,
                  row.awarded == (row.achieved && row.verified),
                  row.achieved || row.verified,
                  row.verified || (row.bodyMassSource == "measured" && row.ratio != nil),
                  row.achieved == (row.achievedAt != nil),
                  row.achieved == (row.qualifyingLift != nil),
                  row.bestLift != nil || row.progress == 0,
                  !row.achieved || row.progress >= 1,
                  row.achievedAt.map(validDate) ?? true,
                  row.bodyMassSource.map({ ["configured", "measured"].contains($0) }) ?? true
            else { throw invalid }
            switch definition.requirement {
            case .bodyMassRatio:
                guard positive(row.ratio), row.repetitions == nil,
                      row.bestLift == nil || row.bodyMassSource != nil else { throw invalid }
            case .repetitions:
                guard positive(row.repetitions), row.ratio == nil, row.bodyMassSource == nil else { throw invalid }
            }
            for lift in [row.bestLift, row.qualifyingLift].compactMap({ $0 }) {
                guard !lift.workoutID.isEmpty, !lift.templateID.isEmpty, !lift.title.isEmpty,
                      validDate(lift.occurredAt), positive(lift.repetitions),
                      lift.weightKilograms.map({ $0.isFinite && $0 >= 0 }) ?? true,
                      lift.estimatedOneRepMaxKilograms.map({ $0.isFinite && $0 > 0 }) ?? true,
                      lift.bodyMassKilograms.map({ $0.isFinite && $0 > 0 }) ?? true else { throw invalid }
                if row.ratio != nil {
                    guard positive(lift.weightKilograms), positive(lift.estimatedOneRepMaxKilograms),
                          positive(lift.bodyMassKilograms) else { throw invalid }
                } else {
                    guard lift.estimatedOneRepMaxKilograms == nil, lift.bodyMassKilograms == nil,
                          lift.weightKilograms == nil || lift.weightKilograms == 0 else { throw invalid }
                }
            }
            if let date = row.achievedAt {
                guard date == row.qualifyingLift?.occurredAt else { throw invalid }
            }
        }
    }

    private static var invalid: SkillsAPIError { .malformedResponse }
    private static func positive(_ number: Double?) -> Bool {
        number.map { $0.isFinite && $0 > 0 } ?? false
    }
    private static func validDate(_ date: Date) -> Bool {
        let seconds = date.timeIntervalSince1970
        return seconds.isFinite && (-62_135_596_800...253_402_300_799.999).contains(seconds)
    }
}
