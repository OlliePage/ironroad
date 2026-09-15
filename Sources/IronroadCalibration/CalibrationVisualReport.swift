import Foundation
import IronroadCore

/// A portable, offline view of the same population summaries as results.json.
/// The HTML never loads a network resource or repeats the simulation in JavaScript.
public enum CalibrationVisualReport {
    public static func render(_ report: CalibrationReport) throws -> String {
        guard let url = Bundle.module.url(forResource: "calibration-report", withExtension: "html") else {
            throw CalibrationError.invalid("The visual report template is missing from the calibration build")
        }
        let template = try String(contentsOf: url, encoding: .utf8)
        let marker = "__CALIBRATION_DATA__"
        guard template.components(separatedBy: marker).count == 2 else {
            throw CalibrationError.invalid("The visual report template must contain exactly one data slot")
        }
        let skills = Skill.allCases.sorted { $0.rawValue < $1.rawValue }
        let payload = Payload(schemaVersion: 1, sourceRevision: report.sourceRevision,
            manifestSHA256: report.manifestSHA256, sourceFilesSHA256: report.sourceFilesSHA256,
            fixtureSHA256: report.fixtureSHA256,
            simulationVersion: report.manifest.simulationVersion, horizonDays: report.manifest.horizonDays,
            skills: skills.map { .init(id: $0.rawValue, name: $0.displayName) },
            candidates: report.candidates.map(Candidate.init),
            groups: report.groups.map { group in
                let completion = Dictionary(uniqueKeysWithValues: skills.compactMap { skill -> (String, Double)? in
                    guard let distribution = group.milestoneDays["\(skill.rawValue).99"] else { return nil }
                    return (skill.rawValue, 1 - distribution.unreachedFraction)
                })
                return Group(candidateID: group.candidateID, scheduleID: group.scheduleID,
                    variant: group.variant, population: group.population, curves: group.curves,
                    completion99: completion, firstUpgrade: group.firstUsableUpgradeDays)
            })
        // JSON inside a script element must not terminate that element even if
        // a manifest-authored identifier contains HTML. Keep exact JSON values.
        let json = String(decoding: try CalibrationEncoding.json(payload), as: UTF8.self)
            .replacingOccurrences(of: "<", with: "\\u003c")
            .replacingOccurrences(of: ">", with: "\\u003e")
            .replacingOccurrences(of: "&", with: "\\u0026")
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
        return template.replacingOccurrences(of: marker, with: json)
    }

    private struct Payload: Encodable {
        let schemaVersion: Int
        let sourceRevision: String
        let manifestSHA256: String
        let sourceFilesSHA256: [String: String]
        let fixtureSHA256: [String: String]
        let simulationVersion: String
        let horizonDays: Double
        let skills: [NamedSkill]
        let candidates: [Candidate]
        let groups: [Group]
    }

    private struct NamedSkill: Encodable {
        let id: String
        let name: String
    }

    private struct Candidate: Encodable {
        let id: String
        let label: String
        let base: Double
        let pCoefficient: Double
        let requirements: [Int]
        let density: Double
        let control: String?

        init(_ candidate: CalibrationCandidate) {
            id = candidate.id
            base = candidate.base
            pCoefficient = candidate.residualCoefficient
            requirements = Set(candidate.items.map(\.requiredLevel)).sorted()
            density = candidate.density
            control = candidate.control
            if control == "registered-v2" {
                label = "Released v2 · no equipment"
            } else if control == "registered-v2-barbell" {
                label = "Released v2 · Barbell drops"
            } else {
                let ladder = requirements.map(String.init).joined(separator: "/")
                label = "Base \(base.formattedForLabel) · P \(pCoefficient.formattedForLabel) · levels \(ladder) · drops \(density.formattedForLabel)×"
            }
        }
    }

    private struct Group: Encodable {
        let candidateID: String
        let scheduleID: String
        let variant: String
        let population: Int
        let curves: CalibrationCurves?
        let completion99: [String: Double]
        let firstUpgrade: CalibrationDistribution
    }
}

private extension Double {
    var formattedForLabel: String {
        String(format: "%.3g", locale: Locale(identifier: "en_US_POSIX"), self)
    }
}
