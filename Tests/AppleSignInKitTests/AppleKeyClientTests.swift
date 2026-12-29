import AppleSignInKit
import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadServer
import Testing

/// Against a server on this machine. Nothing here goes near Apple.
@Suite("The call for Apple's public keys")
struct AppleKeyClientTests {
    private typealias MakeRequest = @Sendable (_ path: String, _ limit: Int) -> ApplePublicKeys.Request

    /// Set when a test has what it came for, so that the slow answer does not hold up the server's end.
    private actor Finished {
        private(set) var isSo = false
        func now() { isSo = true }
    }

    private func withServer(_ body: @escaping @Sendable (AppleKeyClient, @escaping MakeRequest) async throws -> Void) async throws {
        let router = Router(), finished = Finished()
        router.get("/keys") { _, _ in "the keys" }
        router.get("/moved") { _, _ in Response(status: .found, headers: [.location: "/keys"]) }
        router.get("/slow") { _, _ in
            let end = ContinuousClock.now + .seconds(30)
            while await !finished.isSo, ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(50)) }
            return "too late"
        }
        try await Application(router: router, configuration: .init(address: .hostname("127.0.0.1", port: 0))).test(.live) { server in
            let port = try #require(server.port)
            let client = AppleKeyClient()
            do {
                try await body(client) { path, limit in
                    // The test server listens on "localhost", which is ::1 on some Macs.
                    ApplePublicKeys.Request(url: URL(string: "http://localhost:\(port)\(path)")!, followsRedirects: false,
                                            timeLimit: .seconds(60), maximumBodyBytes: limit)
                }
            } catch {
                await finished.now()
                try? await client.shutdown()
                throw error
            }
            await finished.now()
            try await client.shutdown()
        }
    }

    @Test("It brings back the answer, up to the size allowed")
    func answer() async throws {
        try await withServer { client, request in
            let answer = try await client.fetch(request("/keys", 8))
            #expect(answer.status == 200)
            #expect(answer.body == Data("the keys".utf8))
            await #expect(throws: (any Error).self) { try await client.fetch(request("/keys", 7)) }
        }
    }

    @Test("It does not follow a redirect")
    func redirect() async throws {
        try await withServer { client, request in
            let answer = try await client.fetch(request("/moved", 1_024))
            #expect(answer.status == 302)
            #expect(answer.body.isEmpty)
        }
    }

    @Test("It stops when it is cancelled")
    func cancelled() async throws {
        try await withServer { client, request in
            let started = ContinuousClock.now
            let call = Task { try await client.fetch(request("/slow", 1_024)) }
            try await Task.sleep(for: .milliseconds(200))
            call.cancel()
            await #expect(throws: (any Error).self) { try await call.value }
            // Left alone it would answer after thirty.
            #expect(ContinuousClock.now - started < .seconds(25))
        }
    }
}
