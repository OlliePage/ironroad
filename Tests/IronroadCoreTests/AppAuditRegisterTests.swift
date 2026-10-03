import Foundation
import Testing

/// Enforces the rules of `docs/product/2026-10-03-app-audit-register.json`,
/// so a finding cannot be marked closed by assertion: closing one needs a
/// guard test and an after-capture that exist in the repository.
@Suite("App audit register")
struct AppAuditRegisterTests {
    struct Register: Decodable {
        let roots: [String: String]
        let findings: [Finding]
        let proposals: [Proposal]
        let rejected: [Rejected]
    }

    struct Finding: Decodable {
        let id: String
        let status: String
        let capture: String?
        let root: String?
        let card: String?
        let guardTest: String?
        let after: String?
        let reason: String?
        let decision: String?

        private enum CodingKeys: String, CodingKey {
            case id, status, capture, root, card, after, reason, decision
            case guardTest = "guard"
        }
    }

    struct Proposal: Decodable {
        let id: String
        let status: String
    }

    struct Rejected: Decodable {
        let id: String
        let ruling: String
    }

    private static let statuses: Set<String> = ["open", "closed", "not-a-fault", "decided", "unproven"]
    private static let proposalStatuses: Set<String> = ["proposed", "planned", "rejected"]
    private static let auditFolder = "design/reviews/2026-10-03-app-audit/"

    /// `Tests/IronroadCoreTests/AppAuditRegisterTests.swift` -> up three
    /// components (file, `IronroadCoreTests`, `Tests`) reaches the repo root.
    private static var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private static func load() throws -> Register {
        let url = repoRoot.appendingPathComponent("docs/product/2026-10-03-app-audit-register.json")
        return try JSONDecoder().decode(Register.self, from: Data(contentsOf: url))
    }

    private static func exists(_ relativePath: String) -> Bool {
        FileManager.default.fileExists(atPath: repoRoot.appendingPathComponent(relativePath).path)
    }

    private static func isBlank(_ text: String?) -> Bool {
        (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// One line per broken rule; empty means the register is sound.
    static func violations(in register: Register) -> [String] {
        var problems: [String] = []
        let cards = Set((0...10).map { "PC\($0)" })

        for id in Set(register.findings.map(\.id)) where register.findings.filter({ $0.id == id }).count > 1 {
            problems.append("\(id): id used more than once")
        }

        for finding in register.findings {
            let id = finding.id
            guard statuses.contains(finding.status) else {
                problems.append("\(id): unknown status '\(finding.status)'")
                continue
            }
            if let capture = finding.capture, !exists(auditFolder + "before/\(capture).jpg") {
                problems.append("\(id): capture '\(capture)' has no file in before/")
            }
            switch finding.status {
            case "open", "closed", "unproven":
                if finding.root.map({ register.roots[$0] != nil }) != true {
                    problems.append("\(id): needs a root from the roots map")
                }
                if finding.card.map({ cards.contains($0) }) != true {
                    problems.append("\(id): needs a card from PC0 to PC10")
                }
            case "not-a-fault":
                if isBlank(finding.reason) { problems.append("\(id): not-a-fault needs a reason") }
            case "decided":
                if isBlank(finding.decision) { problems.append("\(id): decided needs a decision") }
            default:
                break
            }
            if finding.status == "closed" {
                if finding.guardTest.map(exists) != true {
                    problems.append("\(id): closed needs a guard test that exists")
                }
                if finding.after.map({ $0.hasPrefix(auditFolder + "after/") && exists($0) }) != true {
                    problems.append("\(id): closed needs an after-capture that exists under after/")
                }
            }
        }

        var seenProposals: Set<String> = []
        for proposal in register.proposals {
            if !seenProposals.insert(proposal.id).inserted {
                problems.append("\(proposal.id): proposal id used more than once")
            }
            if !proposalStatuses.contains(proposal.status) {
                problems.append("\(proposal.id): unknown proposal status '\(proposal.status)'")
            }
        }
        for item in register.rejected where isBlank(item.ruling) {
            problems.append("\(item.id): rejected idea needs a ruling")
        }
        return problems
    }

    @Test("the committed register obeys every rule")
    func committedRegisterIsSound() throws {
        let problems = Self.violations(in: try Self.load())
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    @Test("finding ids run F01 to F50 with no gaps or repeats")
    func idsAreContiguous() throws {
        let ids = try Self.load().findings.map(\.id)
        #expect(ids == (1...50).map { String(format: "F%02d", $0) })
    }

    private func register(finding: String, proposals: String = "[]") throws -> Register {
        let json = """
        {"roots": {"R1": "text"}, "findings": [\(finding)], "proposals": \(proposals), "rejected": []}
        """
        return try JSONDecoder().decode(Register.self, from: Data(json.utf8))
    }

    private func flagged(_ finding: String, proposals: String = "[]") throws -> Bool {
        !Self.violations(in: try register(finding: finding, proposals: proposals)).isEmpty
    }

    @Test("a finding with no root or no card is rejected")
    func rootAndCardRequired() throws {
        #expect(try flagged(#"{"id":"F01","status":"open","root":null,"card":"PC1"}"#))
        #expect(try flagged(#"{"id":"F01","status":"open","root":"R1","card":null}"#))
        #expect(try flagged(#"{"id":"F01","status":"unproven","root":"R9","card":"PC1"}"#))
        #expect(try flagged(#"{"id":"F01","status":"open","root":"R1","card":"PC11"}"#))
        #expect(try !flagged(#"{"id":"F01","status":"open","root":"R1","card":"PC1"}"#))
    }

    @Test("a closed finding needs a guard test and an after-capture that exist")
    func closedNeedsEvidence() throws {
        let guardFile = "Tests/IronroadCoreTests/AppAuditRegisterTests.swift"
        let afterFile = "design/reviews/2026-10-03-app-audit/README.md"
        let closed = #"{"id":"F01","status":"closed","root":"R1","card":"PC1","#
        #expect(try flagged(closed + #""guard":null,"after":"\#(afterFile)"}"#))
        #expect(try flagged(closed + #""guard":"Tests/NoSuchTests.swift","after":"\#(afterFile)"}"#))
        #expect(try flagged(closed + #""guard":"\#(guardFile)","after":null}"#))
        #expect(try flagged(closed + #""guard":"\#(guardFile)","after":"design/reviews/2026-10-03-app-audit/after/PC1/nope.jpg"}"#))
        // An existing file outside the after folder is not an after-capture.
        #expect(try flagged(closed + #""guard":"\#(guardFile)","after":"\#(afterFile)"}"#))
    }

    @Test("not-a-fault and decided findings record why")
    func rulingsNeedReasons() throws {
        #expect(try flagged(#"{"id":"F01","status":"not-a-fault","reason":"  "}"#))
        #expect(try flagged(#"{"id":"F01","status":"decided","decision":null}"#))
        #expect(try !flagged(#"{"id":"F01","status":"not-a-fault","reason":"Approved design."}"#))
        #expect(try !flagged(#"{"id":"F01","status":"decided","decision":"Ollie chose X."}"#))
    }

    @Test("an unknown status or a capture with no file is rejected")
    func statusAndCaptureChecked() throws {
        #expect(try flagged(#"{"id":"F01","status":"done","root":"R1","card":"PC1"}"#))
        #expect(try flagged(#"{"id":"F01","status":"open","root":"R1","card":"PC1","capture":"99-nothing"}"#))
        #expect(try !flagged(#"{"id":"F01","status":"open","root":"R1","card":"PC1","capture":"13-home"}"#))
    }

    @Test("proposals need unique ids and a proposal status")
    func proposalsChecked() throws {
        let finding = #"{"id":"F01","status":"not-a-fault","reason":"ok"}"#
        #expect(try flagged(finding, proposals: #"[{"id":"P1","status":"maybe"}]"#))
        #expect(try flagged(finding, proposals: #"[{"id":"P1","status":"proposed"},{"id":"P1","status":"planned"}]"#))
        #expect(try !flagged(finding, proposals: #"[{"id":"P1","status":"proposed"},{"id":"P2","status":"rejected"}]"#))
    }
}
