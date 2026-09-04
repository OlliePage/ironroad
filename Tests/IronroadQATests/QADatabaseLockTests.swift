import Foundation
import Testing

@testable import IronroadQA

/// `QADatabaseLock` is `ironroad-qa reset`'s authoritative decision (Task 24
/// review, Critical 1, round 3; refined rounds 4 and 5). `assess` and
/// `decide` are pure — the actual filesystem inspection, the exclusive
/// `qa.sqlite-shm` lock attempt, and the mutating SQLite probe are
/// `ResetCommand`'s own I/O, injected here as plain `Evidence`/`ProbeResult`
/// values (and, for the combined `decide(evidence:probe:)`, an injected
/// closure) — so every outcome, including "could not determine" and
/// "evidence alone already answers it", is directly testable without a real
/// database file.
@Suite("QA database lock")
struct QADatabaseLockTests {

    private func evidence(
        mainFileExists: Bool = false,
        mainFileIsDirectory: Bool = false,
        mainFileIsWritable: Bool = false,
        writeAheadOrSharedMemoryExists: Bool = false,
        sharedMemoryLockHeld: Bool? = nil,
        sharedMemoryLockOpenFailed: String? = nil
    ) -> QADatabaseLock.Evidence {
        QADatabaseLock.Evidence(
            mainFileExists: mainFileExists,
            mainFileIsDirectory: mainFileIsDirectory,
            mainFileIsWritable: mainFileIsWritable,
            writeAheadOrSharedMemoryExists: writeAheadOrSharedMemoryExists,
            sharedMemoryLockHeld: sharedMemoryLockHeld,
            sharedMemoryLockOpenFailed: sharedMemoryLockOpenFailed
        )
    }

    // MARK: - An unopenable qa.sqlite-shm is indeterminate, not busy (H3)

    // Task 24 fix round, H3: an open failure on qa.sqlite-shm (a permissions
    // fault, most often) previously collapsed into `sharedMemoryLockHeld ==
    // true`, which reset reported as "the QA server is still running; stop
    // it first" (exit 75) — a message a normal-user reset could never make
    // true by retrying. It must route to `.refuseIndeterminate` (exit 78)
    // instead.

    @Test("An unopenable qa.sqlite-shm is known-indeterminate, not known-busy")
    func openFailureIsKnownIndeterminate() {
        let decision = QADatabaseLock.assess(
            evidence(mainFileExists: true, mainFileIsWritable: true, sharedMemoryLockOpenFailed: "permission denied")
        )
        guard case .knownIndeterminate(let reason) = decision else {
            Issue.record("expected knownIndeterminate, got \(decision)")
            return
        }
        #expect(reason == "permission denied")
    }

    @Test("An open failure overrides every other fact, including a corroborating lock-held reading")
    func openFailureOverridesEvenAHeldReading() {
        // Contrived — a real probe never reports both — but the point is
        // that `sharedMemoryLockOpenFailed` must be checked first, exactly
        // as `assess(_:)`'s own documentation states.
        let decision = QADatabaseLock.assess(
            evidence(sharedMemoryLockHeld: true, sharedMemoryLockOpenFailed: "permission denied")
        )
        guard case .knownIndeterminate = decision else {
            Issue.record("expected knownIndeterminate, got \(decision)")
            return
        }
    }

    @Test("knownIndeterminate refuses as indeterminate, naming the reason, regardless of any probe result")
    func knownIndeterminatePreliminaryRefusesAsIndeterminate() {
        let decision = QADatabaseLock.decide(preliminary: .knownIndeterminate(reason: "unique-marker-abc"), probe: nil)
        guard case .refuseIndeterminate(let reason) = decision else {
            Issue.record("expected refuseIndeterminate, got \(decision)")
            return
        }
        #expect(reason == "unique-marker-abc")
    }

    // MARK: - The shared-memory lock is authoritative whenever it is available

    // Task 24 review, round 5, the five states the reviewer measured live
    // against a real `qa.sqlite-shm`. These five are named exactly that way
    // so the connection to the live re-verification in the fix report is
    // unambiguous.

    @Test("Live server, writable db: shm lock held — known busy")
    func liveServerWritableDatabaseIsKnownBusy() {
        let decision = QADatabaseLock.assess(
            evidence(mainFileExists: true, mainFileIsWritable: true, sharedMemoryLockHeld: true)
        )
        guard case .knownBusy = decision else {
            Issue.record("expected knownBusy, got \(decision)")
            return
        }
    }

    // The round-4 Critical this round exists to close: a read-only main
    // file no longer gets an unconditional pass. Reproduced live before
    // fixing: a live server survived `chmod 444 qa.sqlite` and `reset`
    // still deleted the database out from under it.
    @Test("Live server, qa.sqlite chmod 444: shm lock held — known busy, not known safe")
    func liveServerReadOnlyDatabaseIsKnownBusy() {
        let decision = QADatabaseLock.assess(
            evidence(mainFileExists: true, mainFileIsWritable: false, sharedMemoryLockHeld: true)
        )
        guard case .knownBusy = decision else {
            Issue.record("expected knownBusy — a read-only file must not be an automatic pass, got \(decision)")
            return
        }
    }

    @Test("Live server, qa.sqlite removed by hand: shm lock held — known busy")
    func liveServerRemovedMainFileIsKnownBusy() {
        let decision = QADatabaseLock.assess(
            evidence(mainFileExists: false, writeAheadOrSharedMemoryExists: true, sharedMemoryLockHeld: true)
        )
        guard case .knownBusy = decision else {
            Issue.record("expected knownBusy, got \(decision)")
            return
        }
    }

    // The round-4 Important this round exists to close: an orphaned
    // sibling used to refuse *forever*, asserting a server that no longer
    // existed. Now that the lock can confirm no holder directly, it is
    // recognised as safe.
    @Test("Server stopped, orphan -wal/-shm, main file removed: shm lock free — known safe, not known busy")
    func stoppedServerOrphanSiblingsIsKnownSafe() {
        let decision = QADatabaseLock.assess(
            evidence(mainFileExists: false, writeAheadOrSharedMemoryExists: true, sharedMemoryLockHeld: false)
        )
        #expect(decision == .knownSafe)
    }

    @Test("Server stopped, read-only db, siblings present: shm lock free — known safe")
    func stoppedServerReadOnlyDatabaseWithSiblingsIsKnownSafe() {
        let decision = QADatabaseLock.assess(
            evidence(
                mainFileExists: true,
                mainFileIsWritable: false,
                writeAheadOrSharedMemoryExists: true,
                sharedMemoryLockHeld: false
            )
        )
        #expect(decision == .knownSafe)
    }

    @Test("A held shm lock overrides every other fact, including a directory shape")
    func heldLockOverridesEvenADirectory() {
        // A contrived combination, but the point is exactly that: whatever
        // else Evidence says, a confirmed holder always refuses.
        let decision = QADatabaseLock.assess(
            evidence(mainFileExists: true, mainFileIsDirectory: true, sharedMemoryLockHeld: true)
        )
        guard case .knownBusy = decision else {
            Issue.record("expected knownBusy, got \(decision)")
            return
        }
    }

    @Test("A free shm lock overrides every other fact, including a directory shape")
    func freeLockOverridesEvenADirectory() {
        let decision = QADatabaseLock.assess(
            evidence(mainFileExists: true, mainFileIsDirectory: true, sharedMemoryLockHeld: false)
        )
        #expect(decision == .knownSafe)
    }

    // MARK: - Fallback reasoning when qa.sqlite-shm does not exist at all

    @Test("Nothing at all exists, no shm to check — known safe")
    func nothingExistsIsKnownSafe() {
        #expect(QADatabaseLock.assess(evidence()) == .knownSafe)
    }

    @Test("Main file absent, only -wal survives (no -shm to lock-check) — known busy, cautious fallback")
    func absentMainFileWithOnlyWalSurvivingIsKnownBusy() {
        let decision = QADatabaseLock.assess(evidence(writeAheadOrSharedMemoryExists: true))
        guard case .knownBusy = decision else {
            Issue.record("expected knownBusy, got \(decision)")
            return
        }
    }

    @Test("A directory at the path, no shm to check, no other siblings — known safe")
    func directoryWithNoSiblingsIsKnownSafe() {
        let result = QADatabaseLock.assess(evidence(mainFileExists: true, mainFileIsDirectory: true))
        #expect(result == .knownSafe)
    }

    @Test("A directory at the path, no shm to check, but a -wal sibling — needs the probe")
    func directoryWithWalOnlyNeedsProbe() {
        let result = QADatabaseLock.assess(
            evidence(mainFileExists: true, mainFileIsDirectory: true, writeAheadOrSharedMemoryExists: true)
        )
        #expect(result == .needsProbe)
    }

    @Test("An existing, unwritable file, no shm to check — known safe unconditionally")
    func unwritableFileWithNoShmIsKnownSafe() {
        let result = QADatabaseLock.assess(evidence(mainFileExists: true, mainFileIsWritable: false))
        #expect(result == .knownSafe)
    }

    @Test("A regular, writable, existing main file, no shm to check — needs the probe")
    func regularWritableFileWithNoShmNeedsProbe() {
        let result = QADatabaseLock.assess(evidence(mainFileExists: true, mainFileIsWritable: true))
        #expect(result == .needsProbe)
    }

    // MARK: - decide(preliminary:probe:)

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

    // MARK: - decide(evidence:probe:) — the injected, combined entry point

    /// A tiny reference-type counter so the injected closure can record how
    /// many times it was actually invoked, the way a real caller
    /// (`ResetCommand`) would need to prove its own mutating probe never
    /// ran for a decision `assess(_:)` could already reach alone.
    private final class CallCounter {
        var count = 0
    }

    @Test("A decision reached from evidence alone never invokes the probe closure")
    func evidenceOnlyDecisionsNeverInvokeTheProbe() {
        let evidenceOnlyCases: [QADatabaseLock.Evidence] = [
            evidence(),
            evidence(sharedMemoryLockHeld: true),
            evidence(sharedMemoryLockHeld: false),
            evidence(mainFileExists: true, mainFileIsWritable: true, sharedMemoryLockHeld: true),
            evidence(mainFileExists: true, mainFileIsDirectory: true, sharedMemoryLockHeld: false),
            evidence(writeAheadOrSharedMemoryExists: true),
            evidence(mainFileExists: true, mainFileIsDirectory: true),
            evidence(mainFileExists: true, mainFileIsWritable: false),
            evidence(mainFileExists: true, mainFileIsWritable: true, sharedMemoryLockOpenFailed: "permission denied")
        ]
        for evidence in evidenceOnlyCases {
            let counter = CallCounter()
            _ = QADatabaseLock.decide(evidence: evidence) {
                counter.count += 1
                Issue.record("the probe must not run for \(evidence), which assess(_:) can answer alone")
                return .failed(reason: "should never be reached")
            }
            #expect(counter.count == 0, "expected the probe never to run for \(evidence)")
        }
    }

    @Test("A needsProbe decision invokes the probe closure exactly once, and its result decides the outcome")
    func needsProbeDecisionInvokesTheProbeExactlyOnce() {
        let needsProbeCases: [QADatabaseLock.Evidence] = [
            evidence(mainFileExists: true, mainFileIsWritable: true),
            evidence(mainFileExists: true, mainFileIsDirectory: true, writeAheadOrSharedMemoryExists: true)
        ]
        for evidence in needsProbeCases {
            let counter = CallCounter()
            let decision = QADatabaseLock.decide(evidence: evidence) {
                counter.count += 1
                return .busy
            }
            #expect(counter.count == 1, "expected the probe to run exactly once for \(evidence)")
            guard case .refuseBusy = decision else {
                Issue.record("expected the injected .busy outcome to propagate, got \(decision)")
                continue
            }
        }
    }

    @Test("decide(evidence:probe:) matches decide(preliminary:probe:) exactly")
    func combinedEntryPointMatchesTheTwoStageOne() {
        let e = evidence(mainFileExists: true, mainFileIsWritable: true)
        let combined = QADatabaseLock.decide(evidence: e) { .acquired }
        let twoStage = QADatabaseLock.decide(preliminary: QADatabaseLock.assess(e), probe: .acquired)
        #expect(combined == twoStage)
    }
}
