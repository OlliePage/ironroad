import Foundation
import GRDB
import IronroadCore
import Testing

@testable import IronroadPersistence

@Suite("Body mass writer cancellation")
struct BodyMassCancellationTests {
    private final class Gate: @unchecked Sendable {
        let entered = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
    }

    @Test("Cancelling after insertion cannot commit a late reading or replay audit")
    func cancellationInsideWriter() async throws {
        let database = try IronroadDatabase.inMemory()
        let provider = SQLiteBodyMassProvider(database: database, configured: { _, _, _ in 100 })
        let gate = Gate()
        let store = SQLiteBodyMassStore(database: database, provider: provider) { stage, _ in
            if stage == .inserted {
                gate.entered.signal()
                guard gate.release.wait(timeout: .now() + 10) == .success else { throw CancellationError() }
            }
        }
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let request = BodyMassReadingRequest(readingID: "mass-00000000-0000-0000-0000-000000000001",
            kilograms: 80, measuredAt: date, source: .manual)
        let task = Task { try await store.record(request, receivedAt: date, for: .owner) }
        defer { gate.release.signal() }
        let entered = await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                continuation.resume(returning: gate.entered.wait(timeout: .now() + 10) == .success)
            }
        }
        try #require(entered)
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
