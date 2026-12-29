import AsyncHTTPClient
import Foundation
import HevyKit
import Hummingbird
import HTTPTypes
import Logging
import ServiceLifecycle
import Testing

/// A player who presses Refresh is watching for the answer. Hevy is asked again
/// only while that costs them next to nothing.
@Suite("How long a Refresh waits for Hevy")
struct HevyRefreshPatienceTests {
    private actor Calls {
        private(set) var count = 0
        func add() { count += 1 }
    }

    enum Trouble: CaseIterable, Sendable {
        /// No answer in the time a try has.
        case late
        /// An error at once.
        case unwell
        /// Too many calls, and a minute to wait.
        case busy

        var tries: Int { self == .unwell ? 3 : 1 }
    }

    @Test(arguments: Trouble.allCases)
    func tries(_ trouble: Trouble) async throws {
        let calls = Calls()
        let router = Router()
        router.get("/v1/routines") { _, _ -> Response in
            await calls.add()
            switch trouble {
            case .late:
                try await Task.sleep(for: .milliseconds(7_500))
                return Response(status: .ok)
            case .unwell:
                return Response(status: .serviceUnavailable)
            case .busy:
                return Response(status: .tooManyRequests, headers: [.retryAfter: "60"])
            }
        }
        let (ports, listening) = AsyncStream.makeStream(of: Int.self)
        let hevy = ServiceGroup(
            services: [Application(
                router: router,
                configuration: .init(address: .hostname("127.0.0.1", port: 0)),
                onServerRunning: { listening.yield($0.localAddress?.port ?? 0) }
            )],
            logger: Logger(label: "test.hevy")
        )

        try await withThrowingTaskGroup(of: Void.self) { tasks in
            tasks.addTask {
                defer { listening.finish() }
                try await hevy.run()
            }
            for await port in ports {
                // Three quick tries can be slow on a busy Mac.
                let patience: Duration = trouble == .late ? .milliseconds(4_900) : .seconds(30)
                let client = HevyClient(
                    apiKey: "made-up", httpClient: .shared,
                    configuration: .init(baseURL: "http://127.0.0.1:\(port)", baseRetryDelay: .milliseconds(1),
                                         requestTimeout: trouble == .late ? .seconds(5) : .seconds(30), patience: patience)
                )
                await #expect(throws: HevyError.self) { try await client.routines() }
                // On a busy Mac the server can hear of a call only after the client has given up on it.
                #expect(await soon { await calls.count >= trouble.tries })
                await hevy.triggerGracefulShutdown()
            }
            try await tasks.waitForAll()
        }

        #expect(await calls.count == trouble.tries)
    }
}
