import Foundation
import Testing

@testable import IronroadQA

/// `QADatabaseLock` is `ironroad-qa reset`'s authoritative decision (Task 24
/// review, Critical 1, round 3; refined round 4). `assess` and `decide` are
/// pure — the actual filesystem inspection and SQLite probe are
/// `ResetCommand`'s own I/O, injected here as plain `Evidence`/`ProbeResult`
/// values — so every outcome, including "could not determine" and "evidence
/// alone already answers it", is directly testable without a real database
/// file.
@Suite("QA database lock")
struct QADatabaseLockTests {

    private func evidence(
        mainFileExists: Bool = false,
        mainFileIsDirectory: Bool = false,
        mainFileIsWritable: Bool = false,
        writeAheadOrSharedMemoryExists: Bool = false
    ) -> QADatabaseLock.Evidence {
        QADatabaseLock.Evidence(
            mainFileExists: mainFileExists,
            mainFileIsDirectory: mainFileIsDirectory,
            mainFileIsWritable: mainFileIsWritable,
            writeAheadOrSharedMemoryExists: writeAheadOrSharedMemoryExists
        )
    }

    // MARK: - assess(_:) — evidence alone

    @Test("Nothing at all exists — known safe, no probe needed")
    func nothingExistsIsKnownSafe() {
        #expect(QADatabaseLock.assess(evidence()) == .knownSafe)
    }

    // Task 24 review, round 4, Critical 2's exact reproduction: a live
    // server serving qa.sqlite, removed by hand, still answering — the
    // main file is gone but its WAL siblings survive it.
    @Test("Main file absent but a WAL sibling survives — known busy, never safe")
    func absentMainFileWithSurvivingSiblingIsKnownBusy() {
        let decision = QADatabaseLock.assess(evidence(writeAheadOrSharedMemoryExists: true))
        guard case .knownBusy(let reason) = decision else {
            Issue.record("expected knownBusy, got \(decision)")
            return
        }
        #expect(reason.contains("-wal") || reason.contains("removed"))
    }

    @Test("A regular, writable, existing main file is ambiguous — needs the probe")
    func regularWritableFileNeedsProbe() {
        let result = QADatabaseLock.assess(evidence(mainFileExists: true, mainFileIsWritable: true))
        #expect(result == .needsProbe)
    }

    // Task 24 review, round 4, Important 1: a directory at the path is not
    // a database anyone can hold open as one.
    @Test("A directory at the path, no WAL siblings — known safe")
    func directoryWithNoSiblingsIsKnownSafe() {
        let result = QADatabaseLock.assess(evidence(mainFileExists: true, mainFileIsDirectory: true))
        #expect(result == .knownSafe)
    }

    @Test("A directory at the path, but a WAL sibling exists — needs the probe, not assumed safe")
    func directoryWithSiblingsNeedsProbe() {
        let result = QADatabaseLock.assess(
            evidence(mainFileExists: true, mainFileIsDirectory: true, writeAheadOrSharedMemoryExists: true)
        )
        #expect(result == .needsProbe)
    }

    // Task 24 review, round 4, Important 1: unlinking needs write access to
    // the directory, not the file — a read-only file `reset` cannot even
    // attempt to lock-check is still one it can delete.
    @Test("An existing, unwritable (read-only) file, no WAL siblings — known safe")
    func unwritableFileWithNoSiblingsIsKnownSafe() {
        let result = QADatabaseLock.assess(evidence(mainFileExists: true, mainFileIsWritable: false))
        #expect(result == .knownSafe)
    }

    // Unlike the directory and absent-main-file cases, an unwritable
    // *existing* file is safe even alongside WAL siblings: those are the
    // routine, expected state of any working WAL-mode database (held open
    // or not), not special evidence the way their presence *instead of* a
    // main file is.
    @Test("An existing, unwritable file is safe even with WAL siblings present")
    func unwritableFileWithSiblingsIsStillKnownSafe() {
        let result = QADatabaseLock.assess(
            evidence(mainFileExists: true, mainFileIsWritable: false, writeAheadOrSharedMemoryExists: true)
        )
        #expect(result == .knownSafe)
    }

    // MARK: - decide(preliminary:probe:) — combining both stages

    @Test("knownSafe never consults the probe result")
    func knownSafeIgnoresProbe() {
        #expect(QADatabaseLock.decide(preliminary: .knownSafe, probe: nil) == .safeToProceed)
        #expect(QADatabaseLock.decide(preliminary: .knownSafe, probe: .busy) == .safeToProceed)
    }

    @Test("knownBusy refuses regardless of any probe result")
    func knownBusyRefusesRegardlessOfProbe() {
        let decision = QADatabaseLock.decide(preliminary: .knownBusy(reason: "reason-x"), probe: nil)
        #expect(decision == .refuseBusy(reason: "reason-x"))
    }

    @Test("needsProbe with no probe attempted refuses as indeterminate")
    func needsProbeWithNoAttemptRefuses() {
        let decision = QADatabaseLock.decide(preliminary: .needsProbe, probe: nil)
        guard case .refuseIndeterminate = decision else {
            Issue.record("expected refuseIndeterminate, got \(decision)")
            return
        }
    }

    @Test("needsProbe + acquired is safe")
    func needsProbeAcquiredIsSafe() {
        #expect(QADatabaseLock.decide(preliminary: .needsProbe, probe: .acquired) == .safeToProceed)
    }

    @Test("needsProbe + busy refuses as busy")
    func needsProbeBusyRefusesAsBusy() {
        let decision = QADatabaseLock.decide(preliminary: .needsProbe, probe: .busy)
        guard case .refuseBusy(let reason) = decision else {
            Issue.record("expected refuseBusy, got \(decision)")
            return
        }
        #expect(reason.contains("open by another connection"))
    }

    // Task 24 review, round 4, Important 1: SQLITE_NOTADB with no WAL
    // sibling means deleting the garbage is the recovery, not a refusal.
    @Test("needsProbe + notADatabase is safe (the recovery case)")
    func needsProbeNotADatabaseIsSafe() {
        #expect(QADatabaseLock.decide(preliminary: .needsProbe, probe: .notADatabase) == .safeToProceed)
    }

    @Test("needsProbe + failed refuses as indeterminate, naming the reason")
    func needsProbeFailedRefusesAsIndeterminate() {
        let decision = QADatabaseLock.decide(preliminary: .needsProbe, probe: .failed(reason: "disk I/O error"))
        guard case .refuseIndeterminate(let reason) = decision else {
            Issue.record("expected refuseIndeterminate, got \(decision)")
            return
        }
        #expect(reason.contains("disk I/O error"))
    }

    @Test("A failed probe's reason is surfaced verbatim, not replaced by a generic message")
    func failedProbeReasonIsPreserved() {
        let decision = QADatabaseLock.decide(preliminary: .needsProbe, probe: .failed(reason: "unique-marker-xyz"))
        #expect(decision.description.contains("unique-marker-xyz"))
    }

    @Test("refuseBusy and refuseIndeterminate remain distinguishable, for the caller's exit-code mapping")
    func theTwoRefusalCasesAreDistinguishable() {
        let busy = QADatabaseLock.decide(preliminary: .needsProbe, probe: .busy)
        let indeterminate = QADatabaseLock.decide(preliminary: .needsProbe, probe: .failed(reason: "x"))
        #expect(busy != indeterminate)
    }

    @Test("description surfaces safeToProceed and both refusal reasons distinctly")
    func descriptionDistinguishesOutcomes() {
        #expect(QADatabaseLock.Decision.safeToProceed.description == "safe to proceed")
        #expect(QADatabaseLock.Decision.refuseBusy(reason: "locked").description == "locked")
        #expect(QADatabaseLock.Decision.refuseIndeterminate(reason: "unknown").description == "unknown")
    }

    // The property this round most needed, expressed the one way a pure
    // function can express it: every path that reaches `.knownSafe` or
    // `.knownBusy` does so from `assess(_:)` alone, with `probe` never
    // consulted (verified above) — meaning a caller wired the way
    // `ResetCommand` is wired never needs to run the mutating probe at all
    // for these cases, so it cannot mutate anything on a refusal reached
    // this way. The remaining case, `.needsProbe` + a refusing probe
    // outcome, is what `ResetCommand`'s own ordering (the probe runs last,
    // immediately before deletion, never before an earlier refusal can
    // still be reached) keeps from ever running early enough to matter —
    // that ordering property itself is verified live, in the fix report,
    // since it is about I/O sequencing this pure type has no access to.
    @Test("Every evidence-only combination that is safe or busy needs no probe result to reach that answer")
    func evidenceOnlyDecisionsNeverNeedAProbeResult() {
        let evidenceOnlyCases: [QADatabaseLock.Evidence] = [
            evidence(),
            evidence(writeAheadOrSharedMemoryExists: true),
            evidence(mainFileExists: true, mainFileIsDirectory: true),
            evidence(mainFileExists: true, mainFileIsWritable: false),
            evidence(mainFileExists: true, mainFileIsWritable: false, writeAheadOrSharedMemoryExists: true)
        ]
        for evidence in evidenceOnlyCases {
            let preliminary = QADatabaseLock.assess(evidence)
            #expect(preliminary != .needsProbe, "expected \(evidence) to be decided from evidence alone")
            // Deciding with `probe: nil` must match deciding with any probe
            // result at all — proving the probe truly is not consulted.
            #expect(
                QADatabaseLock.decide(preliminary: preliminary, probe: nil)
                    == QADatabaseLock.decide(preliminary: preliminary, probe: .busy)
            )
        }
    }
}
