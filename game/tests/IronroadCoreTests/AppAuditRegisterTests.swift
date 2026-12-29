import Foundation
import Testing

/// Enforces the rules of `docs/product/2026-10-03-app-audit-register.json`,
/// so a finding cannot be marked closed by assertion: closing one needs a
/// guard test and an after-capture that exist in the repository, the commit
/// that fixed it and a TestFlight build that carries the commit.
@Suite("App audit register")
struct AppAuditRegisterTests {
    struct Register: Decodable {
        let roots: [String: String]
        /// The builds that closed findings name, by build number.
        let builds: [String: Build]
        let findings: [Finding]
        let proposals: [Proposal]
        let rejected: [Rejected]
    }

    struct Build: Decodable {
        let source: String
    }

    struct Finding: Decodable {
        let id: String
        let status: String
        let capture: String?
        let root: String?
        let card: String?
        let guardTest: String?
        let after: String?
        let commit: String?
        let build: Int?
        let reason: String?
        let decision: String?

        private enum CodingKeys: String, CodingKey {
            case id, status, capture, root, card, after, commit, build, reason, decision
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

    /// `game/tests/IronroadCoreTests/AppAuditRegisterTests.swift` -> up three
    /// components (file, `IronroadCoreTests`, `Tests`) reaches the repo root.
    private static var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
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

    /// Evidence must live in this checkout: an absolute path or a `..`
    /// component could point at a file that exists on one machine only.
    private static func isRepositoryRelative(_ path: String) -> Bool {
        !path.hasPrefix("/") && !path.split(separator: "/").contains("..")
    }

    /// A Swift test under a test tree whose name ends `Tests.swift`, or a
    /// Python `test_*.py`. A support file such as `FooTestSupport.swift`
    /// holds no tests, so it cannot be the guard that fails if a fault returns.
    private static func isTestFile(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent
        let inTestTree = path.hasPrefix("game/tests/") || path.hasPrefix("app/tests/")
        return (inTestTree && name.hasSuffix("Tests.swift"))
            || (name.hasPrefix("test_") && name.hasSuffix(".py"))
    }

    /// Seven to forty lower-case hexadecimal digits. The test cannot ask Git
    /// whether the commit exists: a build machine may hold a shallow copy.
    private static func isCommit(_ text: String) -> Bool {
        (7...40).contains(text.count) && text.allSatisfy { "0123456789abcdef".contains($0) }
    }

    private static func isBlank(_ text: String?) -> Bool {
        (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// One line per broken rule; empty means the register is sound.
    /// `exists` is injectable so a fixture can name a file that is not in the
    /// repository (a closed finding's after-capture does not exist until the
    /// capture run) and so prove a rule other than existence is the one firing.
    static func violations(in register: Register, exists: (String) -> Bool = AppAuditRegisterTests.exists) -> [String] {
        var problems: [String] = []
        let cards = Set((0...10).map { "PC\($0)" })

        for id in Set(register.findings.map(\.id)) where register.findings.filter({ $0.id == id }).count > 1 {
            problems.append("\(id): id used more than once")
        }
        for (number, build) in register.builds where Int(number) == nil || !isCommit(build.source) {
            problems.append("build \(number): needs a number and the commit it was made from")
        }

        for finding in register.findings {
            let id = finding.id
            guard statuses.contains(finding.status) else {
                problems.append("\(id): unknown status '\(finding.status)'")
                continue
            }
            if let capture = finding.capture {
                let path = auditFolder + "before/\(capture).jpg"
                if !isRepositoryRelative(path) || !exists(path) {
                    problems.append("\(id): capture '\(capture)' has no file in before/")
                }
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
                if finding.guardTest.map({ isRepositoryRelative($0) && isTestFile($0) && exists($0) }) != true {
                    problems.append("\(id): closed needs a guard that is a test file and exists in the repository")
                }
                if finding.after.map({
                    $0.hasPrefix(auditFolder + "after/") && isRepositoryRelative($0) && exists($0)
                }) != true {
                    problems.append("\(id): closed needs an after-capture that exists under after/")
                }
                if finding.commit.map(isCommit) != true {
                    problems.append("\(id): closed needs the commit that fixed it")
                }
                if finding.build.map({ register.builds["\($0)"] != nil }) != true {
                    problems.append("\(id): closed needs a build from the builds map")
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
        {"roots": {"R1": "text"}, "builds": {"3568": {"source": "7679d2abb"}}, "findings": [\(finding)], "proposals": \(proposals), "rejected": []}
        """
        return try JSONDecoder().decode(Register.self, from: Data(json.utf8))
    }

    /// The start of a closed finding that lacks only its evidence files.
    private static let closed =
        #"{"id":"F01","status":"closed","root":"R1","card":"PC1","commit":"e9a8f734f","build":3568,"#

    private func flagged(
        _ finding: String,
        proposals: String = "[]",
        exists: (String) -> Bool = AppAuditRegisterTests.exists
    ) throws -> Bool {
        !Self.violations(in: try register(finding: finding, proposals: proposals), exists: exists).isEmpty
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
        let guardFile = "game/tests/IronroadCoreTests/AppAuditRegisterTests.swift"
        let afterFile = "design/reviews/2026-10-03-app-audit/README.md"
        let closed = Self.closed
        #expect(try flagged(closed + #""guard":null,"after":"\#(afterFile)"}"#))
        #expect(try flagged(closed + #""guard":"game/tests/NoSuchTests.swift","after":"\#(afterFile)"}"#))
        #expect(try flagged(closed + #""guard":"\#(guardFile)","after":null}"#))
        #expect(try flagged(closed + #""guard":"\#(guardFile)","after":"design/reviews/2026-10-03-app-audit/after/PC1/nope.jpg"}"#))
        // An existing file outside the after folder is not an after-capture.
        #expect(try flagged(closed + #""guard":"\#(guardFile)","after":"\#(afterFile)"}"#))
    }

    @Test("a closed finding with a real guard and after-capture passes")
    func closedWithEvidencePasses() throws {
        // The after-capture does not exist until the capture run, so this
        // injects `exists`; a rule that flagged every closed finding would
        // otherwise go unnoticed until the first real closure.
        let closed = Self.closed
        let afterPath = "design/reviews/2026-10-03-app-audit/after/PC1/01.jpg"
        let guardPath = "game/tests/IronroadCoreTests/XPFormatScanTests.swift"
        #expect(try !flagged(closed + #""guard":"\#(guardPath)","after":"\#(afterPath)"}"#, exists: { _ in true }))
        #expect(try !flagged(closed + #""guard":"app/tests/iOS/SomeScreenTests.swift","after":"\#(afterPath)"}"#, exists: { _ in true }))
    }

    @Test("a closed finding needs the commit that fixed it and a build that is listed")
    func closedNeedsItsCommitAndBuild() throws {
        let start = #"{"id":"F01","status":"closed","root":"R1","card":"PC1","guard":"game/tests/IronroadCoreTests/SomeTests.swift","#
            + #""after":"design/reviews/2026-10-03-app-audit/after/PC1/01.jpg""#
        #expect(try flagged(start + "}", exists: { _ in true }))
        #expect(try flagged(start + #","commit":"e9a8f734f"}"#, exists: { _ in true }))
        #expect(try flagged(start + #","build":3568}"#, exists: { _ in true }))
        #expect(try flagged(start + #","commit":"the merge","build":3568}"#, exists: { _ in true }))
        #expect(try flagged(start + #","commit":"e9a8f734f","build":3569}"#, exists: { _ in true }))
        #expect(try !flagged(start + #","commit":"e9a8f734f","build":3568}"#, exists: { _ in true }))
    }

    @Test("a guard must be a test file, not any file that exists")
    func guardMustBeATestFile() throws {
        let afterPath = "design/reviews/2026-10-03-app-audit/after/PC1/01.jpg"
        let closed = Self.closed + #""after":"\#(afterPath)","guard":""#
        // Everything exists, so only the test-file rule can fire.
        #expect(try flagged(closed + #"game/sources/IronroadCore/XPFormat.swift"}"#, exists: { _ in true }))
        #expect(try flagged(closed + #"game/tests/IronroadCoreTests/SomeTestSupport.swift"}"#, exists: { _ in true }))
        #expect(try flagged(closed + #"docs/product/2026-10-03-app-audit-register.json"}"#, exists: { _ in true }))
        #expect(try flagged(closed + #"Scripts/SomeTests.swift"}"#, exists: { _ in true }))
        #expect(try !flagged(closed + #"game/tests/IronroadCoreTests/SomeTests.swift"}"#, exists: { _ in true }))
    }

    @Test("the Python test branch accepts test_*.py and nothing else")
    func pythonGuardsAreTestFiles() throws {
        let afterPath = "design/reviews/2026-10-03-app-audit/after/PC1/01.jpg"
        let closed = Self.closed + #""after":"\#(afterPath)","guard":""#
        #expect(try !flagged(closed + #"tools/test_a.py"}"#, exists: { _ in true }))
        #expect(try flagged(closed + #"tools/a_test.py"}"#, exists: { _ in true }))
        #expect(try flagged(closed + #"tools/test_a.txt"}"#, exists: { _ in true }))
        #expect(try flagged(closed + #"tools/helper.py"}"#, exists: { _ in true }))
        // An absolute path to a real test-file name is still refused.
        #expect(try flagged(closed + #"/x/test_a.py"}"#, exists: { _ in true }))
        #expect(try flagged(closed + #"/x/SomeTests.swift"}"#, exists: { _ in true }))
    }

    @Test("evidence paths must be relative to the repository, with no .. component")
    func evidencePathsMustStayInRepository() throws {
        let closed = Self.closed
        let afterPath = "design/reviews/2026-10-03-app-audit/after/PC1/01.jpg"
        let guardPath = "game/tests/IronroadCoreTests/SomeTests.swift"
        let absolute = Self.repoRoot.appendingPathComponent(guardPath).path
        #expect(try flagged(closed + #""guard":"\#(absolute)","after":"\#(afterPath)"}"#, exists: { _ in true }))
        #expect(try flagged(closed + #""guard":"game/tests/../Tests/IronroadCoreTests/SomeTests.swift","after":"\#(afterPath)"}"#, exists: { _ in true }))
        #expect(try flagged(closed + #""guard":"\#(guardPath)","after":"design/reviews/2026-10-03-app-audit/after/../after/PC1/01.jpg"}"#, exists: { _ in true }))
        #expect(try flagged(#"{"id":"F01","status":"open","root":"R1","card":"PC1","capture":"../13-home"}"#, exists: { _ in true }))
        #expect(try !flagged(closed + #""guard":"\#(guardPath)","after":"\#(afterPath)"}"#, exists: { _ in true }))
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
