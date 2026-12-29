import Foundation
import IronroadCore
import IronroadPersistence
import Testing

@testable import IronroadServer

@Suite("The daily pass over accounts")
struct AccountUpkeepServiceTests {
    private struct Finished: Error {}
    private struct Fault: Error, CustomStringConvertible { let description = "disk I/O error" }

    /// Runs the service, moving the clock on by each step where it would sleep.
    /// Answers with the hours, from midnight on 22 December, at which it ran.
    private func hours(
        steps: [TimeInterval], log: SignInLog = SignInLog(),
        upkeep: @escaping @Sendable (_ run: Int) throws -> AccountUpkeep = { _ in AccountUpkeep(signInsEnded: 0, requestsForgotten: 0) }
    ) async -> [Double] {
        let clock = SignInClock()
        let midnight = clock.now.addingTimeInterval(-9 * 3_600)
        let runs = Runs()
        let left = Steps(steps)
        let service = AccountUpkeepService(
            upkeep: { date in
                let run = runs.add(date.timeIntervalSince(midnight) / 3_600)
                return try upkeep(run)
            },
            now: { clock.now },
            sleep: { duration in
                #expect(duration == .seconds(3_600))
                guard let step = left.next() else { throw Finished() }
                clock.advance(by: step)
            },
            logger: log.logger)
        await #expect(throws: Finished.self) { try await service.run() }
        return runs.hours
    }

    private final class Runs: @unchecked Sendable {
        private let lock = NSLock()
        private var made: [Double] = []
        var hours: [Double] { lock.withLock { made } }
        func add(_ hour: Double) -> Int { lock.withLock { made.append(hour); return made.count } }
    }

    private final class Steps: @unchecked Sendable {
        private let lock = NSLock()
        private var left: [TimeInterval]
        init(_ steps: [TimeInterval]) { left = steps }
        func next() -> TimeInterval? { lock.withLock { left.isEmpty ? nil : left.removeFirst() } }
    }

    @Test("It runs when the server starts, then once a day, from 3:00 UTC")
    func onceADay() async {
        #expect(await hours(steps: Array(repeating: 3_600, count: 48)) == [9, 27, 51])
    }

    @Test("One that failed is tried again an hour later, and its error is logged")
    func triedAgain() async {
        let log = SignInLog()
        let hours = await hours(steps: Array(repeating: 3_600, count: 20), log: log) { run in
            if run == 1 { throw Fault() }
            return AccountUpkeep(signInsEnded: 0, requestsForgotten: 0)
        }
        #expect(hours == [9, 10, 27])
        #expect(log.lines.count == 1)
        #expect(log.lines.first?.contains("disk I/O error") == true)
    }

    @Test("It says what it did, and nothing when there was nothing to do")
    func says() async {
        let log = SignInLog()
        _ = await hours(steps: [86_400, 86_400], log: log) { run in
            run == 2 ? AccountUpkeep(signInsEnded: 2, requestsForgotten: 1) : AccountUpkeep(signInsEnded: 0, requestsForgotten: 0)
        }
        #expect(log.lines.count == 1)
        #expect(log.lines.first?.contains("signInsEnded") == true)
        #expect(log.lines.first?.contains("requestsForgotten") == true)
    }

    @Test("It also finishes erasing the accounts whose players asked, and an erase that fails fails the whole pass")
    func erases() async throws {
        struct Deletions: AccountDeletionStore {
            let runs: Runs
            func close(_ user: UserID, askedBy subject: AppleSubject, at date: Date) async throws -> AccountClosing { .closedAlready }
            func eraseRequested(at date: Date) async throws -> Int {
                if runs.add(0) == 1 { throw Fault() }
                return 1
            }
        }
        let store = SQLiteSignInStore(database: try IronroadDatabase.inMemory())
        let pass = AccountUpkeepService.upkeep(of: store, deletions: Deletions(runs: Runs()))
        await #expect(throws: Fault.self) { try await pass(SignInClock().now) }
        #expect(try await pass(SignInClock().now).accountsErased == 1)
        #expect(try await AccountUpkeepService.upkeep(of: store, deletions: nil)(SignInClock().now).accountsErased == 0)
    }

    @Test("A clock that goes backwards does no more than run it again")
    func clockPutBack() async {
        #expect(await hours(steps: [-86_400, 3_600]) == [9, -15])
    }
}
