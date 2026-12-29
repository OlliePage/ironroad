import Foundation
import Testing

@testable import IronroadAppOrchestration

/// A skill's training history showed "couldn't be updated" over rows it had
/// just loaded (Biceps, September 2026). The server logged no failure, so the
/// phone was blaming something that cannot be told apart from a cancelled or
/// momentarily dropped request.
@Suite("Server read refresh")
struct ServerReadRefreshTests {
    private enum Stub: Error { case transport, unauthorised, server, unreadable }

    private static func classify(_ error: Error) -> ServerReadFailure {
        switch error as? Stub {
        case .transport, nil: .unreachable
        case .unauthorised: .unauthorised
        case .server: .serverError
        case .unreadable: .unreadable
        }
    }

    private actor Calls {
        private(set) var reads = 0
        private(set) var sleeps = 0
        func read() -> Int { reads += 1; return reads }
        func slept() { sleeps += 1 }
    }

    private static func run(
        _ calls: Calls,
        _ attempt: @escaping @Sendable (Int) throws -> String
    ) async -> ServerReadRefresh.Outcome<String> {
        await ServerReadRefresh.perform(
            sleep: { _ in await calls.slept() },
            classify: classify,
            read: { try attempt(await calls.read()) }
        )
    }

    @Test("a cancelled read is not reported as a failure, and is not retried")
    func cancellationIsSilent() async {
        let calls = Calls()
        let outcome = await Task {
            await Self.run(calls) { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                throw Stub.transport
            }
        }.value
        #expect(outcome == .cancelled)
        #expect(await calls.reads == 1)
        #expect(await calls.sleeps == 0)
    }

    @Test("a dropped connection is retried once before it is reported")
    func unreachableRetriesOnce() async {
        let calls = Calls()
        let recovered = await Self.run(calls) { attempt in
            if attempt == 1 { throw Stub.transport }
            return "history"
        }
        #expect(recovered == .loaded("history"))
        #expect(await calls.reads == 2)
        #expect(await calls.sleeps == 1)

        let still = Calls()
        let failed = await Self.run(still) { _ in throw Stub.transport }
        #expect(failed == .failed(.unreachable))
        #expect(await still.reads == 2)
    }

    @Test("a server error is retried once")
    func serverErrorRetriesOnce() async {
        let calls = Calls()
        let outcome = await Self.run(calls) { attempt in
            if attempt == 1 { throw Stub.server }
            return "history"
        }
        #expect(outcome == .loaded("history"))
        #expect(await calls.reads == 2)
    }

    @Test("a refused key or an unreadable reply is reported at once")
    func permanentFailuresAreNotRetried() async {
        for (stub, failure) in [(Stub.unauthorised, ServerReadFailure.unauthorised),
                                (Stub.unreadable, ServerReadFailure.unreadable)] {
            let calls = Calls()
            let outcome = await Self.run(calls) { _ in throw stub }
            #expect(outcome == .failed(failure))
            #expect(await calls.reads == 1)
            #expect(await calls.sleeps == 0)
        }
    }

    @Test("cancellation during the pause before the retry is not a failure")
    func cancellationDuringRetryPause() async {
        let outcome = await ServerReadRefresh.perform(
            sleep: { _ in throw CancellationError() },
            classify: Self.classify,
            read: { () async throws -> String in throw Stub.transport }
        )
        #expect(outcome == .cancelled)
    }

    @Test("each failure says what went wrong in its own words")
    func messagesNameTheCause() {
        let messages = ServerReadFailure.allCases.map(\.trainingHistoryMessage)
        #expect(Set(messages).count == ServerReadFailure.allCases.count)
        #expect(ServerReadFailure.unreachable.trainingHistoryMessage.contains("Couldn't reach the server"))
        #expect(ServerReadFailure.unauthorised.trainingHistoryMessage.contains("Settings"))
    }
}
