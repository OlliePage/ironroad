import CryptoExtras
import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadServer
import Logging
import Testing

@testable import IronroadQA

@Suite("The stand-in for Apple")
struct StandInAppleTests {
    private static let nonce = String(repeating: "a", count: 64)
    private static let logger = Logger(label: "test.stand-in") { _ in SwiftLogNoOpLogHandler() }
    private static let request = ApplePublicKeys.Request(
        url: URL(string: "https://appleid.apple.com/auth/keys")!, followsRedirects: false, timeLimit: .seconds(5),
        maximumBodyBytes: 65_536)

    private struct NoAnswer: Error {}

    private func keyNames(_ standIn: StandInApple, beside apple: @escaping ApplePublicKeys.Transport) async throws -> [String] {
        let answer = try await standIn.transport(beside: apple, logger: Self.logger)(Self.request)
        #expect(answer.status == 200)
        let list = try #require(JSONSerialization.jsonObject(with: answer.body) as? [String: [[String: Any]]])
        return try #require(list["keys"]).compactMap { $0["kid"] as? String }
    }

    @Test("It signs only for people it made up", arguments: [
        ("test.sam", true), ("test.sam_2-b.c", true), ("test.", false), ("TEST.sam", false), ("sam", false), ("", false),
        ("001234.9f8e7d6c5b4a39281706f5e4d3c2b1a0.0917", false), (" test.sam", false), ("test.sam\n", false),
        ("test." + String(repeating: "a", count: 65), false)
    ])
    func madeUpPeopleOnly(subject: String, signs: Bool) throws {
        let standIn = try StandInApple()
        if signs {
            #expect(try standIn.note(for: subject, nonce: Self.nonce).split(separator: ".").count == 3)
        } else {
            #expect(throws: StandInApple.Refusal.notMadeUp) { try standIn.note(for: subject, nonce: Self.nonce) }
        }
    }

    @Test("Each start makes a new key, so a note from before a restart is worth nothing")
    func newKeyEachStart() async throws {
        let silent: ApplePublicKeys.Transport = { _ in throw NoAnswer() }
        let first = try await keyNames(try StandInApple(), beside: silent)
        let second = try await keyNames(try StandInApple(), beside: silent)
        #expect(first.count == 1 && second.count == 1 && first != second)
    }

    /// Apple's first, and all of them, so that a real iPhone can sign in.
    @Test("Apple's own keys are kept beside its own")
    func besideApple() async throws {
        let names = try await keyNames(try StandInApple()) { request in
            #expect(request.url == Self.request.url && !request.followsRedirects && request.timeLimit < Self.request.timeLimit)
            return .init(status: 200, body: Data(#"{"keys":[{"kid":"ONE","kty":"RSA"},{"kid":"TWO"}]}"#.utf8))
        }
        #expect(names.count == 3 && names.prefix(2) == ["ONE", "TWO"])
    }

    @Test("Made-up people can sign in while Apple cannot be reached", arguments: ["silent", "error", "not a list"])
    func appleDown(how: String) async throws {
        let names = try await keyNames(try StandInApple()) { _ in
            switch how {
            case "silent": throw NoAnswer()
            case "error": .init(status: 503, body: Data(#"{"keys":[{"kid":"ONE"}]}"#.utf8))
            default: .init(status: 200, body: Data("<html>".utf8))
            }
        }
        #expect(names.count == 1 && names != ["ONE"])
    }

    @Test("The route turns down anybody real, and a body that makes no sense")
    func route() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("stand-in-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        struct NoTimeouts: WorkoutEnergyXPTimeoutStore {
            func finalizeExpired(at now: Date, limit: Int) async throws -> WorkoutEnergyXPTimeoutBatch { throw NoAnswer() }
        }
        let router = Router<BasicRequestContext>()
        QADevRoutes.mount(on: router, clock: try QAClock(stateFile: root.appendingPathComponent("clock.json")),
            stash: FixtureStash(directory: root), ingestLedger: InMemoryIngestLedger(), energyXPTimeouts: NoTimeouts(),
            sweepBatchLimit: 1, authenticator: WebhookAuthenticator(expectedHeader: "Bearer the-webhook-secret"),
            standInApple: try StandInApple())
        try await Application(router: router).test(.router) { client in
            for (body, status) in [(#"{"subject":"test.sam","nonce":"abc"}"#, HTTPResponse.Status.ok),
                                   (#"{"subject":"001234.9f8e.0917","nonce":"abc"}"#, .badRequest),
                                   (#"{"subject":"test.sam","nonce":""}"#, .badRequest), (#"{"subject":"test.sam"}"#, .badRequest),
                                   ("", .badRequest), (String(repeating: " ", count: 1_025), .contentTooLarge)] {
                try await client.execute(uri: "/dev/apple/note", method: .post,
                    headers: [.authorization: "Bearer the-webhook-secret"], body: ByteBuffer(string: body)) {
                    #expect($0.status == status, "\(body.prefix(60))")
                    if status == .ok { #expect($0.headers[.cacheControl] == "no-store") }
                }
            }
        }
    }
}

/// A note the stand-in signs opens an account, so the live server's program must
/// never hold it. These read the package as it is written, because this test's
/// own program links both servers.
@Suite("The stand-in for Apple stays out of the live server")
struct StandInAppleStaysHereTests {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// Each target, and the targets of this package that it names.
    private static func targets() throws -> [String: Set<String>] {
        let package = try String(contentsOf: root.appendingPathComponent("game/Package.swift"), encoding: .utf8)
        let starts = package.matches(of: #/\.(?:target|executableTarget|testTarget)\(\s*name: "([^"]+)"/#)
        let names = Set(starts.map { String($0.output.1) })
        var targets: [String: Set<String>] = [:]
        for (index, start) in starts.enumerated() {
            let end = index + 1 < starts.count ? starts[index + 1].range.lowerBound : package.endIndex
            let named = package[start.range.upperBound..<end].matches(of: #/"([^"]+)"/#).map { String($0.output.1) }
            targets[String(start.output.1)] = names.intersection(named)
        }
        return targets
    }

    /// Everything that is built into a program.
    private static func parts(of program: String, in targets: [String: Set<String>]) -> Set<String> {
        var (parts, left) = (Set<String>(), [program])
        while let next = left.popLast() {
            if parts.insert(next).inserted { left += targets[next] ?? [] }
        }
        return parts
    }

    @Test("Nothing the live server is built from is the test server's, or can sign as Apple")
    func liveServerHoldsNoStandIn() throws {
        let targets = try Self.targets()
        #expect(Self.parts(of: "ironroad-qa-server", in: targets).contains("IronroadQA"), "this no longer finds what it looks for")
        let live = Self.parts(of: "ironroad-server", in: targets)
        #expect(live.isSuperset(of: ["ironroad-server", "IronroadServer", "IronroadPersistence", "AppleSignInKit", "IronroadCore"]))
        #expect(!live.contains("IronroadQA"))

        var read = 0
        for part in live {
            let folder = Self.root.appendingPathComponent("game/sources/\(part)")
            let files = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
            for case let file as URL in files where file.pathExtension == "swift" {
                read += 1
                let source = try String(contentsOf: file, encoding: .utf8)
                for banned in ["import IronroadQA", "StandInApple", "_RSA.Signing.PrivateKey", "apple/note"] {
                    #expect(!source.contains(banned), "\(file.lastPathComponent) names \(banned)")
                }
            }
        }
        #expect(read > 200)
    }

    @Test("The live server's image is built from its own program alone")
    func imageNamesOneProgram() throws {
        let image = try String(contentsOf: Self.root.appendingPathComponent("game/deploy/Dockerfile"), encoding: .utf8)
        #expect(image.contains("--product ironroad-server"))
        #expect(!image.contains("ironroad-qa"))
    }
}
