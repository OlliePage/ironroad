import Foundation
import GRDB
import IronroadCore
import Testing

@testable import IronroadPersistence

@Suite("Body mass writer cancellation")
struct BodyMassCancellationTests {
    private enum Checkpoint: Sendable, Equatable {
        case inserted
    }

    private final class Gate: @unchecked Sendable {
        let release = DispatchSemaphore(value: 0)
    }

    // The limit only catches a hang. One minute failed the 12 Oct 2026 release
    // gate while other projects compiled alongside; the test takes seconds.
    @Test("Cancelling after insertion cannot commit a late reading or replay audit", .timeLimit(.minutes(5)))
    func cancellationInsideWriter() async throws {
        let database = try IronroadDatabase.inMemory()
        let provider = SQLiteBodyMassProvider(database: database, configured: { _, _, _ in 100 })
        let gate = Gate()
        let checkpoints = AsyncStream<Checkpoint>.makeStream()
        let store = SQLiteBodyMassStore(database: database, provider: provider) { stage, _ in
            if stage == .inserted {
                checkpoints.continuation.yield(.inserted)
                // Hold the real writer until the test has cancelled its task.
                // A busy executor must not turn a timer into fake cancellation.
                gate.release.wait()
            }
        }
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let request = BodyMassReadingRequest(readingID: "mass-00000000-0000-0000-0000-000000000001",
            kilograms: 80, measuredAt: date, source: .manual)
        let task = Task {
            // An early validation/write failure must also wake the observer.
            defer { checkpoints.continuation.finish() }
            return try await store.record(request, receivedAt: date, for: .owner)
        }
        defer {
            task.cancel()
            gate.release.signal()
            checkpoints.continuation.finish()
        }
        var iterator = checkpoints.stream.makeAsyncIterator()
        let entered = await iterator.next()
        try #require(entered == .inserted)
        task.cancel()
        gate.release.signal()
        do {
            _ = try await task.value
            Issue.record("A cancelled writer committed a reading")
        } catch {
            #expect(error is CancellationError || (error as? DatabaseError)?.resultCode == .SQLITE_INTERRUPT)
        }
        let counts = try await database.writer.read { db in
            (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM body_mass_reading"),
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM projection_run"))
        }
        #expect(counts.0 == 0)
        #expect(counts.1 == 0)
    }
}
