import Foundation
import Testing

/// Checks `docs/product/2026-10-03-app-audit-register.json`, the register of
/// findings from the 3 October app audit, so a finding cannot be marked
/// closed by assertion (`docs/superpowers/plans/2026-10-03-app-audit-punchcards.md`,
/// "How proof works"). Read straight off disk, the same root-finding
/// approach `ReleaseLogFileTests` uses: the register belongs to no SwiftPM
/// target, so this is the only place the free gate (`./scripts/test.sh`)
/// sees it.
///
/// The allowed statuses are read from the register's own `statuses` table,
/// so adding one there needs no change here. What each of the statuses
/// below *demands* is hard-coded, because that is the proof rule itself and
/// must not be editable from the file it checks.
@Suite("App audit register")
struct AppAuditRegisterTests {
    private struct Register: Decodable {
        let statuses: [String: String]
        let roots: [String: String]
        let findings: [Finding]
    }

    private struct Finding: Decodable {
        let id: String?
        let root: String?
        let card: String?
        let status: String?
        /// A test that fails if the fault returns.
        let guardPath: String?
        /// A capture showing the fault gone.
        let after: String?
        /// Why a `not-a-fault` finding is not one, or what was decided.
        let reason: String?

        enum CodingKeys: String, CodingKey {
            case id, root, card, status, after, reason
            case guardPath = "guard"
        }
    }

    private static let closed = "closed"
    private static let fixed = "fixed"
    private static let notAFault = "not-a-fault"
    private static let decided = "decided"

    private static let idPattern = try! NSRegularExpression(pattern: #"^F\d\d$"#)

    /// `Tests/IronroadCoreTests/AppAuditRegisterTests.swift` -> up three
    /// components (file, `IronroadCoreTests`, `Tests`) reaches the repo root.
    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private static func loadRegister() throws -> Register {
        let url = repositoryRoot.appendingPathComponent("docs/product/2026-10-03-app-audit-register.json")
        return try JSONDecoder().decode(Register.self, from: Data(contentsOf: url))
    }

    /// A repo-relative path (no leading `/`, no `..`) naming a regular file
    /// that exists in this checkout.
    private static func existingFile(_ path: String?) -> Bool {
        guard let path, !path.isEmpty, !path.hasPrefix("/"),
              !path.split(separator: "/").contains("..")
        else { return false }
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(
            atPath: repositoryRoot.appendingPathComponent(path).path,
            isDirectory: &isDirectory
        )
        return exists && !isDirectory.boolValue
    }

    /// A Swift test file under one of the test trees (`Tests/`, `AppsTests/`)
    /// whose name ends `Tests.swift`, or a Python test (`test_*.py`). Test
    /// support files such as `…TestSupport.swift` hold no tests and do not
    /// count as a guard.
    private static func isTestFile(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent
        let inTestTree = path.hasPrefix("Tests/") || path.hasPrefix("AppsTests/")
        return (inTestTree && name.hasSuffix("Tests.swift"))
            || (name.hasPrefix("test_") && name.hasSuffix(".py"))
    }

    private static func isBlank(_ value: String?) -> Bool {
        value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true
    }

    @Test("Every finding has a unique F-number id, a known status, a root and a card")
    func everyFindingIsWellFormed() throws {
        let register = try Self.loadRegister()
        #expect(!register.findings.isEmpty, "the register has no findings")
        #expect(!register.statuses.isEmpty, "the register has no statuses table")

        var seen = Set<String>()
        for (index, finding) in register.findings.enumerated() {
            guard let id = finding.id else {
                Issue.record("finding #\(index) has no id")
                continue
            }
            let range = NSRange(id.startIndex..., in: id)
            #expect(Self.idPattern.firstMatch(in: id, range: range) != nil, "\(id): id does not match F\\d\\d")
            #expect(seen.insert(id).inserted, "\(id) appears more than once")

            guard let status = finding.status else {
                Issue.record("\(id) has no status")
                continue
            }
            #expect(
                register.statuses[status] != nil,
                "\(id): status \"\(status)\" is not in the register's statuses (\(register.statuses.keys.sorted()))"
            )

            // A finding that is not a fault has no cause to name, so no root
            // and no card; a ruled one may need no card.
            if status != Self.notAFault {
                #expect(
                    finding.root.map { register.roots[$0] != nil } ?? false,
                    "\(id): root \(finding.root ?? "null") is not a key of the register's roots"
                )
            }
            if status != Self.notAFault && status != Self.decided {
                #expect(!Self.isBlank(finding.card), "\(id): has no card")
            }
        }
    }

    @Test("A closed finding names an existing guard test and an existing after-capture")
    func closedFindingsCarryProof() throws {
        for finding in try Self.loadRegister().findings where finding.status == Self.closed {
            let id = finding.id ?? "?"
            #expect(Self.existingFile(finding.guardPath), "\(id): guard \(finding.guardPath ?? "null") does not exist in the repository")
            if let guardPath = finding.guardPath {
                #expect(Self.isTestFile(guardPath), "\(id): guard \(guardPath) is not a test file")
            }
            #expect(Self.existingFile(finding.after), "\(id): after-capture \(finding.after ?? "null") does not exist in the repository")
        }
    }

    @Test("A fixed finding names an existing guard test")
    func fixedFindingsCarryAGuard() throws {
        for finding in try Self.loadRegister().findings where finding.status == Self.fixed {
            let id = finding.id ?? "?"
            #expect(Self.existingFile(finding.guardPath), "\(id): guard \(finding.guardPath ?? "null") does not exist in the repository")
            if let guardPath = finding.guardPath {
                #expect(Self.isTestFile(guardPath), "\(id): guard \(guardPath) is not a test file")
            }
        }
    }

    @Test("A not-a-fault or decided finding records its reason")
    func dismissedFindingsRecordAReason() throws {
        for finding in try Self.loadRegister().findings
        where finding.status == Self.notAFault || finding.status == Self.decided {
            #expect(!Self.isBlank(finding.reason), "\(finding.id ?? "?"): \(finding.status ?? "") with no reason")
        }
    }
}
