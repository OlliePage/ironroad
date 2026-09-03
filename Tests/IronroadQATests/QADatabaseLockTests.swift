import Foundation
import Testing

@testable import IronroadQA

/// `QADatabaseLock` is `ironroad-qa reset`'s authoritative decision (Task 24
/// review, Critical 1, round 3): whether it is safe to delete `qa.sqlite`,
/// answered by attempting to take the database itself rather than inferring
/// liveness from a written artefact. `decide` is pure — the actual SQLite
/// probe is `ResetCommand`'s own I/O, injected here as a plain
/// `ProbeResult` — so every outcome, including "could not determine", is
/// directly testable without a real database file.
@Suite("QA database lock")
struct QADatabaseLockTests {

    @Test("A nonexistent database is always safe to proceed past")
    func absentDatabaseIsSafe() {
        #expect(QADatabaseLock.decide(.databaseAbsent) == .safeToProceed)
    }

    @Test("An acquired lock (nothing else holds the database open) is safe")
    func acquiredIsSafe() {
        #expect(QADatabaseLock.decide(.acquired) == .safeToProceed)
    }

    @Test("A busy database refuses as refuseBusy, naming the reason")
    func busyRefusesAsBusy() {
        let decision = QADatabaseLock.decide(.busy)
        guard case .refuseBusy(let reason) = decision else {
            Issue.record("expected refuseBusy, got \(decision)")
            return
        }
        #expect(reason.contains("open by another connection"))
    }

    @Test("A failed probe refuses as refuseIndeterminate, distinct from refuseBusy")
    func failedProbeRefusesAsIndeterminate() {
        let decision = QADatabaseLock.decide(.failed(reason: "disk I/O error"))
        guard case .refuseIndeterminate(let reason) = decision else {
            Issue.record("expected refuseIndeterminate, got \(decision)")
            return
        }
        #expect(reason.contains("disk I/O error"))
        // The two refusal cases must stay distinguishable — a caller maps
        // them to different exit codes (stop-and-retry vs investigate).
        #expect(decision != QADatabaseLock.decide(.busy))
    }

    @Test("A failed probe's reason is surfaced verbatim, not replaced by a generic message")
    func failedProbeReasonIsPreserved() {
        let decision = QADatabaseLock.decide(.failed(reason: "unique-marker-xyz"))
        #expect(decision.description.contains("unique-marker-xyz"))
    }

    @Test("Only databaseAbsent and acquired are safe — busy and failed are not, by exhaustive check")
    func onlyTwoOutcomesAreSafe() {
        let allOutcomes: [QADatabaseLock.ProbeResult] = [
            .databaseAbsent, .acquired, .busy, .failed(reason: "x")
        ]
        let safeOutcomes = allOutcomes.filter { QADatabaseLock.decide($0) == .safeToProceed }
        #expect(safeOutcomes == [.databaseAbsent, .acquired])
    }

    @Test("description surfaces safeToProceed and both refusal reasons distinctly")
    func descriptionDistinguishesOutcomes() {
        #expect(QADatabaseLock.Decision.safeToProceed.description == "safe to proceed")
        #expect(QADatabaseLock.Decision.refuseBusy(reason: "locked").description == "locked")
        #expect(QADatabaseLock.Decision.refuseIndeterminate(reason: "unknown").description == "unknown")
    }
}
