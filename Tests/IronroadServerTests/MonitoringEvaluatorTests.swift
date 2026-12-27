import Foundation
import Testing

@testable import IronroadServer

@Suite("Monitoring evaluator")
struct MonitoringEvaluatorTests {
    private static let now = Date(timeIntervalSince1970: 2_000_000_000)
    /// Every measurement at its most innocuous value — used as the base for
    /// every test that flips exactly one signal.
    private static let allOK = MonitoringMeasurements(
        lastIngestClaimAt: now,
        failedIngests: 0,
        staleInFlight: 0,
        overdueEnergy: 0,
        reconciliationLastPassAt: now,
        reconciliationIntervalSeconds: 21_600,
        unscoredWorkouts: 0,
        deadLetterPushes: 0,
        filesystemUsePercent: 10,
        archiveCount: 0
    )

    private func signal(
        _ report: MonitoringReportPayload, _ id: MonitoringSignalID
    ) throws -> MonitoringSignalPayload {
        try #require(report.signals.first { $0.id == id })
    }

    // MARK: - Every signal at ok

    @Test("Energy monitoring is present even before any workout or reading")
    func energySignalsPresent() throws {
        let report = MonitoringEvaluator.evaluate(measurements: Self.allOK, thresholds: .default, now: Self.now)
        let snapshot = try #require(report.signals.first { $0.id.rawValue == "energySnapshotStale" })
        let provisional = try #require(report.signals.first { $0.id.rawValue == "energyProvisionalScores" })
        #expect(snapshot.status == .ok)
        #expect(snapshot.value == nil)
        #expect(provisional.status == .ok)
        #expect(provisional.value == 0)
    }

    @Test("Energy snapshot ages and originally provisional counts determine the worst report status")
    func energyThresholdsAndWorstSignal() throws {
        for (hours, expected): (Double, MonitoringSignalStatus) in [
            (71.999, .ok), (72, .warn), (73, .warn), (13 * 24, .warn), (335.999, .warn), (336, .critical)
        ] {
            var measurements = Self.allOK
            measurements.energyRecentScoredWorkouts = 1
            measurements.energySnapshotAsOf = Self.now.addingTimeInterval(-hours * 3_600)
            let report = MonitoringEvaluator.evaluate(measurements: measurements, thresholds: .default, now: Self.now)
            let snapshot = try signal(report, .energySnapshotStale)
            #expect(snapshot.status == expected)
            #expect(snapshot.warnAt == 72)
            #expect(snapshot.criticalAt == 336)
            #expect(snapshot.unit == .hours)
            #expect(report.status == expected)
        }
        for (count, expected): (Int, MonitoringSignalStatus) in [(0, .ok), (1, .warn), (4, .warn), (5, .critical)] {
            var measurements = Self.allOK
            measurements.energyProvisionalScores = count
            let report = MonitoringEvaluator.evaluate(measurements: measurements, thresholds: .default, now: Self.now)
            #expect(try signal(report, .energyProvisionalScores).status == expected)
            #expect(report.status == expected)
        }
    }

    /// A critical report sends an email, and a week away from the iPhone is not
    /// a fault. Two weeks without a reading may be.
    @Test("Provisional scores are critical only when the iPhone's readings have stopped")
    func provisionalScoresNeedTheReadingsToHaveStopped() throws {
        for (hours, expected): (Double?, MonitoringSignalStatus) in [
            (1, .warn), (5 * 24, .warn), (335.999, .warn), (336, .critical), (nil, .critical)
        ] {
            var measurements = Self.allOK
            measurements.energyProvisionalScores = 5
            measurements.energySnapshotAsOf = hours.map { Self.now.addingTimeInterval(-$0 * 3_600) }
            let report = MonitoringEvaluator.evaluate(measurements: measurements, thresholds: .default, now: Self.now)
            let provisional = try signal(report, .energyProvisionalScores)
            #expect(provisional.status == expected)
            #expect(report.status == expected)
            #expect(provisional.value == 5 && provisional.warnAt == 1 && provisional.criticalAt == 5)
            #expect((provisional.note != nil) == (expected == .warn), "A held-back alarm says why.")
        }
    }

    @Test("A few provisional scores never need a note")
    func aFewProvisionalScoresWarnAsBefore() throws {
        for (count, expected): (Int, MonitoringSignalStatus) in [(0, .ok), (1, .warn), (4, .warn)] {
            var measurements = Self.allOK
            measurements.energyProvisionalScores = count
            measurements.energySnapshotAsOf = Self.now
            let report = MonitoringEvaluator.evaluate(measurements: measurements, thresholds: .default, now: Self.now)
            let provisional = try signal(report, .energyProvisionalScores)
            #expect(provisional.status == expected && provisional.note == nil)
        }
    }

    @Test("No recent scores suppress stale snapshot alerts; a recent score with no snapshot is critical")
    func energyMissingSnapshot() throws {
        var measurements = Self.allOK
        measurements.energySnapshotAsOf = Self.now.addingTimeInterval(-20 * 86_400)
        let quiet = MonitoringEvaluator.evaluate(measurements: measurements, thresholds: .default, now: Self.now)
        #expect(try signal(quiet, .energySnapshotStale).status == .ok)
        #expect(try signal(quiet, .energySnapshotStale).value == nil)
        measurements.energyRecentScoredWorkouts = 1
        measurements.energySnapshotAsOf = nil
        let missing = MonitoringEvaluator.evaluate(measurements: measurements, thresholds: .default, now: Self.now)
        #expect(missing.status == .critical)
        #expect(try signal(missing, .energySnapshotStale).note?.lowercased().contains("missing") == true)
    }

    @Test("Invalid Energy monitoring bounds and windows are refused")
    func energyThresholdsValidate() {
        #expect(throws: MonitoringThresholds.ValidationError.warnNotBelowCritical(.energySnapshotStale)) {
            try MonitoringThresholds(energySnapshotStaleWarnHours: 168, energySnapshotStaleCriticalHours: 168).validate()
        }
        #expect(throws: MonitoringThresholds.ValidationError.warnNotBelowCritical(.energyProvisionalScores)) {
            try MonitoringThresholds(energyProvisionalScoresWarnCount: 5, energyProvisionalScoresCriticalCount: 5).validate()
        }
        #expect(throws: MonitoringThresholds.ValidationError.nonPositiveWindow("energyRecentScoreWindowHours")) {
            try MonitoringThresholds(energyRecentScoreWindowHours: 0).validate()
        }
        #expect(throws: MonitoringThresholds.ValidationError.nonPositiveWindow("energyProvisionalScoreWindowDays")) {
            try MonitoringThresholds(energyProvisionalScoreWindowDays: 0).validate()
        }
    }

    @Test("Every signal is ok, and so is the report, when every measurement is innocuous")
    func allOKReportsOK() throws {
        let report = MonitoringEvaluator.evaluate(
            measurements: Self.allOK, thresholds: .default, now: Self.now
        )

        #expect(report.status == .ok)
        #expect(report.signals.count == MonitoringSignalID.allCases.count)
        for id in MonitoringSignalID.allCases {
            #expect(try signal(report, id).status == .ok, "\(id) was not ok")
        }
    }

    // MARK: - webhookSilence

    @Test("webhookSilence is ok just under the warn boundary, warn at it, critical at its own boundary")
    func webhookSilenceBoundaries() throws {
        let thresholds = MonitoringThresholds(webhookSilenceWarnDays: 5, webhookSilenceCriticalDays: 10)

        func withSilence(days: Double) -> MonitoringReportPayload {
            var measurements = Self.allOK
            // With nothing else asking Hevy, silence is all there is to go on.
            measurements.reconciliationIntervalSeconds = nil
            measurements.lastIngestClaimAt = Self.now.addingTimeInterval(-days * 86_400)
            return MonitoringEvaluator.evaluate(measurements: measurements, thresholds: thresholds, now: Self.now)
        }

        #expect(try signal(withSilence(days: 4.999), .webhookSilence).status == .ok)
        #expect(try signal(withSilence(days: 5), .webhookSilence).status == .warn)
        #expect(try signal(withSilence(days: 9.999), .webhookSilence).status == .warn)
        #expect(try signal(withSilence(days: 10), .webhookSilence).status == .critical)

        let atWarn = withSilence(days: 5)
        #expect(try signal(atWarn, .webhookSilence).value == 5)
        #expect(try signal(atWarn, .webhookSilence).unit == .days)
        #expect(try signal(atWarn, .webhookSilence).warnAt == 5)
        #expect(try signal(atWarn, .webhookSilence).criticalAt == 10)
    }

    /// Ten quiet days, a pass that has just finished, and nothing missed.
    private static var quietButAnswered: MonitoringMeasurements {
        var measurements = allOK
        measurements.lastIngestClaimAt = now.addingTimeInterval(-10 * 86_400)
        return measurements
    }

    private func silence(_ measurements: MonitoringMeasurements) throws -> MonitoringSignalPayload {
        try signal(
            MonitoringEvaluator.evaluate(measurements: measurements, thresholds: .default, now: Self.now),
            .webhookSilence
        )
    }

    @Test("Ten quiet days stop at warn, however long they last, while Hevy answers and holds nothing we missed")
    func quietWeeksAreAWarningWhileHevyAnswers() throws {
        for days in [10.0, 45] {
            var measurements = Self.quietButAnswered
            measurements.lastIngestClaimAt = Self.now.addingTimeInterval(-days * 86_400)
            let quiet = try silence(measurements)
            #expect(quiet.status == .warn)
            #expect(quiet.value == days)
            #expect(quiet.warnAt == 5)
            #expect(quiet.criticalAt == 10)
            #expect(quiet.note == "Hevy answered and holds nothing we missed.")
        }
        #expect(MonitoringEvaluator.evaluate(
            measurements: Self.quietButAnswered, thresholds: .default, now: Self.now
        ).status == .warn)

        // The note is only for a silence it explains.
        var shorter = Self.quietButAnswered
        shorter.lastIngestClaimAt = Self.now.addingTimeInterval(-9 * 86_400)
        #expect(try silence(shorter).note == nil)
    }

    @Test("Ten quiet days stay critical unless a pass has completed and is still fresh")
    func quietWeeksAreCriticalWithoutAFreshPass() throws {
        var stale = Self.quietButAnswered
        stale.reconciliationLastPassAt = Self.now.addingTimeInterval(-12 * 3_600) // twice the interval: warn
        var staleForLong = Self.quietButAnswered
        staleForLong.reconciliationLastPassAt = Self.now.addingTimeInterval(-24 * 3_600)
        var neverPassed = Self.quietButAnswered
        neverPassed.reconciliationLastPassAt = nil
        // Just restarted: `reconciliationStale` itself still reads ok.
        var restarted = neverPassed
        restarted.reconciliationReferenceAt = Self.now
        var notConfigured = Self.quietButAnswered
        notConfigured.reconciliationIntervalSeconds = nil
        var switchedOff = Self.quietButAnswered
        switchedOff.reconciliationIntervalSeconds = 0
        // The clock ran ahead, a pass finished, and the clock was put right.
        var fromTheFuture = Self.quietButAnswered
        fromTheFuture.reconciliationLastPassAt = Self.now.addingTimeInterval(45 * 86_400)

        for measurements in [
            stale, staleForLong, neverPassed, restarted, notConfigured, switchedOff, fromTheFuture
        ] {
            let quiet = try silence(measurements)
            #expect(quiet.status == .critical, "\(measurements)")
            #expect(quiet.note == nil)
        }
    }

    @Test("Ten quiet days stay critical when a workout was missed, whether undelivered, failing or stuck")
    func quietWeeksAreCriticalWhenAWorkoutWasMissed() throws {
        var undelivered = Self.quietButAnswered
        undelivered.unscoredWorkouts = 1
        // Reconciliation leaves these two to the retry, so it never calls them unscored.
        var failing = Self.quietButAnswered
        failing.failedIngests = 1
        var stuck = Self.quietButAnswered
        stuck.staleInFlight = 1

        for measurements in [undelivered, failing, stuck] {
            let quiet = try silence(measurements)
            #expect(quiet.status == .critical, "\(measurements)")
            #expect(quiet.note == nil)
        }
    }

    @Test("webhookSilence is ok with a null value when no workout has ever been claimed")
    func webhookSilenceNullWhenNeverClaimed() throws {
        var measurements = Self.allOK
        measurements.lastIngestClaimAt = nil
        let report = MonitoringEvaluator.evaluate(measurements: measurements, thresholds: .default, now: Self.now)

        let webhookSilence = try signal(report, .webhookSilence)
        #expect(webhookSilence.status == .ok)
        #expect(webhookSilence.value == nil)
    }

    // MARK: - Simple count signals (failedIngests, staleInFlight, overdueEnergy,
    // unscoredWorkouts, deadLetterPushes, archiveCount)

    @Test("failedIngests is ok below warn, warn at the boundary, critical at the boundary")
    func failedIngestsBoundaries() throws {
        let thresholds = MonitoringThresholds(failedIngestsWarnCount: 1, failedIngestsCriticalCount: 5)

        func withCount(_ count: Int) -> MonitoringReportPayload {
            var measurements = Self.allOK
            measurements.failedIngests = count
            return MonitoringEvaluator.evaluate(measurements: measurements, thresholds: thresholds, now: Self.now)
        }

        #expect(try signal(withCount(0), .failedIngests).status == .ok)
        #expect(try signal(withCount(1), .failedIngests).status == .warn)
        #expect(try signal(withCount(4), .failedIngests).status == .warn)
        #expect(try signal(withCount(5), .failedIngests).status == .critical)
        #expect(try signal(withCount(5), .failedIngests).value == 5)
        #expect(try signal(withCount(5), .failedIngests).unit == .count)
    }

    @Test("staleInFlight is ok below warn, warn at the boundary, critical at the boundary")
    func staleInFlightBoundaries() throws {
        let thresholds = MonitoringThresholds(staleInFlightWarnCount: 1, staleInFlightCriticalCount: 5)

        func withCount(_ count: Int) -> MonitoringSignalStatus {
            var measurements = Self.allOK
            measurements.staleInFlight = count
            return try! signal(
                MonitoringEvaluator.evaluate(measurements: measurements, thresholds: thresholds, now: Self.now),
                .staleInFlight
            ).status
        }

        #expect(withCount(0) == .ok)
        #expect(withCount(1) == .warn)
        #expect(withCount(5) == .critical)
    }

    @Test("overdueEnergy is ok below warn, warn at the boundary, critical at the boundary")
    func overdueEnergyBoundaries() throws {
        let thresholds = MonitoringThresholds(overdueEnergyWarnCount: 1, overdueEnergyCriticalCount: 10)

        func withCount(_ count: Int) -> MonitoringSignalStatus {
            var measurements = Self.allOK
            measurements.overdueEnergy = count
            return try! signal(
                MonitoringEvaluator.evaluate(measurements: measurements, thresholds: thresholds, now: Self.now),
                .overdueEnergy
            ).status
        }

        #expect(withCount(0) == .ok)
        #expect(withCount(1) == .warn)
        #expect(withCount(9) == .warn)
        #expect(withCount(10) == .critical)
    }

    @Test("unscoredWorkouts is ok below warn, warn at the boundary, critical at the boundary")
    func unscoredWorkoutsBoundaries() throws {
        let thresholds = MonitoringThresholds(unscoredWorkoutsWarnCount: 1, unscoredWorkoutsCriticalCount: 3)

        func withCount(_ count: Int) -> MonitoringSignalStatus {
            var measurements = Self.allOK
            measurements.unscoredWorkouts = count
            return try! signal(
                MonitoringEvaluator.evaluate(measurements: measurements, thresholds: thresholds, now: Self.now),
                .unscoredWorkouts
            ).status
        }

        #expect(withCount(0) == .ok)
        #expect(withCount(1) == .warn)
        #expect(withCount(2) == .warn)
        #expect(withCount(3) == .critical)
    }

    @Test("deadLetterPushes is ok below warn, warn at the boundary, critical at the boundary")
    func deadLetterPushesBoundaries() throws {
        let thresholds = MonitoringThresholds(deadLetterPushesWarnCount: 1, deadLetterPushesCriticalCount: 5)

        func withCount(_ count: Int) -> MonitoringSignalStatus {
            var measurements = Self.allOK
            measurements.deadLetterPushes = count
            return try! signal(
                MonitoringEvaluator.evaluate(measurements: measurements, thresholds: thresholds, now: Self.now),
                .deadLetterPushes
            ).status
        }

        #expect(withCount(0) == .ok)
        #expect(withCount(1) == .warn)
        #expect(withCount(5) == .critical)
    }

    @Test("archiveCount is ok below warn, warn at the boundary, critical at the boundary")
    func archiveCountBoundaries() throws {
        let thresholds = MonitoringThresholds(archiveCountWarnCount: 1_000, archiveCountCriticalCount: 5_000)

        func withCount(_ count: Int) -> MonitoringSignalStatus {
            var measurements = Self.allOK
            measurements.archiveCount = count
            return try! signal(
                MonitoringEvaluator.evaluate(measurements: measurements, thresholds: thresholds, now: Self.now),
                .archiveCount
            ).status
        }

        #expect(withCount(999) == .ok)
        #expect(withCount(1_000) == .warn)
        #expect(withCount(4_999) == .warn)
        #expect(withCount(5_000) == .critical)
    }

    // MARK: - filesystemUse (the runbook's own numbers)

    @Test("filesystemUse is ok below 70%, warn at 70%, critical at 85%")
    func filesystemUseBoundaries() throws {
        let thresholds = MonitoringThresholds(filesystemUseWarnPercent: 70, filesystemUseCriticalPercent: 85)

        func withPercent(_ percent: Double) -> MonitoringSignalStatus {
            var measurements = Self.allOK
            measurements.filesystemUsePercent = percent
            return try! signal(
                MonitoringEvaluator.evaluate(measurements: measurements, thresholds: thresholds, now: Self.now),
                .filesystemUse
            ).status
        }

        #expect(withPercent(69.99) == .ok)
        #expect(withPercent(70) == .warn)
        #expect(withPercent(84.99) == .warn)
        #expect(withPercent(85) == .critical)
    }

    // MARK: - filesystemUse and archiveCount can be unmeasured or erroring (fixer pass L5/L8)

    @Test("filesystemUse and archiveCount report ok with a null value and a note when this deployment measures neither")
    func unmeasuredFilesystemAndArchiveReportOK() throws {
        var measurements = Self.allOK
        measurements.filesystemUsePercent = nil
        measurements.archiveCount = nil
        let report = MonitoringEvaluator.evaluate(measurements: measurements, thresholds: .default, now: Self.now)

        let filesystemUse = try signal(report, .filesystemUse)
        #expect(filesystemUse.status == .ok)
        #expect(filesystemUse.value == nil)
        #expect(filesystemUse.warnAt == 70)
        #expect(filesystemUse.criticalAt == 85)
        #expect(filesystemUse.note == "Not measured in this deployment.")

        let archiveCount = try signal(report, .archiveCount)
        #expect(archiveCount.status == .ok)
        #expect(archiveCount.value == nil)
        #expect(archiveCount.note == "Not measured in this deployment.")
    }

    @Test("A filesystem or archive measurement error marks only its own signal critical, never the whole report")
    func filesystemOrArchiveErrorMarksOnlyItsOwnSignalCritical() throws {
        var measurements = Self.allOK
        measurements.filesystemUsePercent = nil
        measurements.filesystemUseError = "Boom"
        let report = MonitoringEvaluator.evaluate(measurements: measurements, thresholds: .default, now: Self.now)

        let filesystemUse = try signal(report, .filesystemUse)
        #expect(filesystemUse.status == .critical)
        #expect(filesystemUse.value == nil)
        #expect(filesystemUse.note?.contains("Boom") == true)

        // Every other signal, archiveCount included, keeps its own ok status.
        #expect(try signal(report, .archiveCount).status == .ok)
        for id in MonitoringSignalID.allCases where id != .filesystemUse {
            #expect(try signal(report, id).status == .ok, "\(id) should be unaffected by filesystemUse's error")
        }
        #expect(report.status == .critical)
    }

    // MARK: - reconciliationStale (dynamic bounds)

    @Test("reconciliationStale's bounds scale with the configured interval, at 2x warn and 4x critical")
    func reconciliationStaleBoundariesScaleWithInterval() throws {
        let thresholds = MonitoringThresholds(
            reconciliationStaleWarnMultiplier: 2, reconciliationStaleCriticalMultiplier: 4
        )
        let intervalSeconds: TimeInterval = 6 * 3_600 // 6-hour interval → warn 12h, critical 24h

        func withStaleness(hours: Double) -> MonitoringSignalPayload {
            var measurements = Self.allOK
            measurements.reconciliationIntervalSeconds = intervalSeconds
            measurements.reconciliationLastPassAt = Self.now.addingTimeInterval(-hours * 3_600)
            return try! signal(
                MonitoringEvaluator.evaluate(measurements: measurements, thresholds: thresholds, now: Self.now),
                .reconciliationStale
            )
        }

        #expect(withStaleness(hours: 11.99).status == .ok)
        #expect(withStaleness(hours: 12).status == .warn)
        #expect(withStaleness(hours: 23.99).status == .warn)
        #expect(withStaleness(hours: 24).status == .critical)

        let atWarn = withStaleness(hours: 12)
        #expect(atWarn.warnAt == 12)
        #expect(atWarn.criticalAt == 24)
        #expect(atWarn.unit == .hours)
    }

    @Test("reconciliationStale is ok with a null value and null bounds when not configured")
    func reconciliationStaleNullWhenNotConfigured() throws {
        var measurements = Self.allOK
        measurements.reconciliationIntervalSeconds = nil
        let report = MonitoringEvaluator.evaluate(measurements: measurements, thresholds: .default, now: Self.now)

        let reconciliationStale = try signal(report, .reconciliationStale)
        #expect(reconciliationStale.status == .ok)
        #expect(reconciliationStale.value == nil)
        #expect(reconciliationStale.warnAt == nil)
        #expect(reconciliationStale.criticalAt == nil)
        #expect(reconciliationStale.note != nil)
    }

    @Test("A zero configured interval is treated as not configured")
    func reconciliationStaleZeroIntervalIsNotConfigured() throws {
        var measurements = Self.allOK
        measurements.reconciliationIntervalSeconds = 0
        let report = MonitoringEvaluator.evaluate(measurements: measurements, thresholds: .default, now: Self.now)

        #expect(try signal(report, .reconciliationStale).status == .ok)
        #expect(try signal(report, .reconciliationStale).value == nil)
    }

    @Test("reconciliationStale is ok when configured but no pass has completed yet, and no reference is known either")
    func reconciliationStaleOKWhenNoPassYet() throws {
        var measurements = Self.allOK
        measurements.reconciliationIntervalSeconds = 21_600
        measurements.reconciliationLastPassAt = nil
        measurements.reconciliationReferenceAt = nil
        let report = MonitoringEvaluator.evaluate(measurements: measurements, thresholds: .default, now: Self.now)

        let reconciliationStale = try signal(report, .reconciliationStale)
        #expect(reconciliationStale.status == .ok)
        #expect(reconciliationStale.value == nil)
        // The bounds are still reported, since the interval is known.
        #expect(reconciliationStale.warnAt != nil)
    }

    // MARK: - reconciliationStale falls back to the process reference (fixer pass M3)

    @Test("""
    reconciliationStale measures from reconciliationReferenceAt when no pass has ever completed, \
    so a reconciliation subsystem that has never once succeeded does not read ok forever
    """)
    func reconciliationStaleUsesReferenceWhenNeverPassed() throws {
        var measurements = Self.allOK
        measurements.reconciliationIntervalSeconds = 21_600 // 6-hour interval → warn 12h, critical 24h
        measurements.reconciliationLastPassAt = nil
        measurements.reconciliationReferenceAt = Self.now.addingTimeInterval(-30 * 3_600) // 30h ago
        let report = MonitoringEvaluator.evaluate(measurements: measurements, thresholds: .default, now: Self.now)

        let reconciliationStale = try signal(report, .reconciliationStale)
        #expect(reconciliationStale.status == .critical)
        #expect(reconciliationStale.value == 30)
    }

    @Test("reconciliationStale prefers an actual last pass over the process reference when both are known")
    func reconciliationStalePrefersLastPassOverReference() throws {
        var measurements = Self.allOK
        measurements.reconciliationIntervalSeconds = 21_600 // warn 12h, critical 24h
        measurements.reconciliationLastPassAt = Self.now.addingTimeInterval(-1 * 3_600) // 1h ago: fresh
        measurements.reconciliationReferenceAt = Self.now.addingTimeInterval(-30 * 3_600) // would be critical
        let report = MonitoringEvaluator.evaluate(measurements: measurements, thresholds: .default, now: Self.now)

        let reconciliationStale = try signal(report, .reconciliationStale)
        #expect(reconciliationStale.status == .ok)
        #expect(reconciliationStale.value == 1)
    }

    // MARK: - The worst signal wins

    @Test("The report's overall status is the worst of its signals' own statuses")
    func overallStatusIsWorstSignal() throws {
        var oneCritical = Self.allOK
        oneCritical.failedIngests = 999
        let critical = MonitoringEvaluator.evaluate(measurements: oneCritical, thresholds: .default, now: Self.now)
        #expect(critical.status == .critical)

        var oneWarn = Self.allOK
        oneWarn.deadLetterPushes = 1
        let warn = MonitoringEvaluator.evaluate(measurements: oneWarn, thresholds: .default, now: Self.now)
        #expect(warn.status == .warn)

        var warnAndCritical = Self.allOK
        warnAndCritical.deadLetterPushes = 1
        warnAndCritical.failedIngests = 999
        let mixed = MonitoringEvaluator.evaluate(measurements: warnAndCritical, thresholds: .default, now: Self.now)
        #expect(mixed.status == .critical)
    }

    // MARK: - Null measurements generally

    @Test("Every nullable measurement can be nil at once without crashing, and reports ok")
    func everyNullableMeasurementAtOnce() throws {
        let measurements = MonitoringMeasurements(
            lastIngestClaimAt: nil,
            failedIngests: 0,
            staleInFlight: 0,
            overdueEnergy: 0,
            reconciliationLastPassAt: nil,
            reconciliationIntervalSeconds: nil,
            unscoredWorkouts: 0,
            deadLetterPushes: 0,
            filesystemUsePercent: 0,
            archiveCount: 0
        )

        let report = MonitoringEvaluator.evaluate(measurements: measurements, thresholds: .default, now: Self.now)

        #expect(report.status == .ok)
        #expect(try signal(report, .webhookSilence).value == nil)
        #expect(try signal(report, .reconciliationStale).value == nil)
    }

    // MARK: - checkedAt

    @Test("checkedAt is the evaluator's own injected now, not any measurement's date")
    func checkedAtIsInjectedNow() {
        let report = MonitoringEvaluator.evaluate(measurements: Self.allOK, thresholds: .default, now: Self.now)
        #expect(report.checkedAt == Self.now)
    }

    // MARK: - The store-error path (Decision 2)

    @Test("unavailable() reports every signal critical with the error's kind in note")
    func unavailableReportsEveryCriticalSignal() {
        let report = MonitoringEvaluator.unavailable(
            thresholds: .default, now: Self.now, errorKind: "SomeStoreError"
        )

        #expect(report.status == .critical)
        #expect(report.checkedAt == Self.now)
        #expect(report.signals.count == MonitoringSignalID.allCases.count)
        for signal in report.signals {
            #expect(signal.status == .critical)
            #expect(signal.value == nil)
            #expect(signal.note?.contains("SomeStoreError") == true)
        }
    }

    // MARK: - MonitoringThresholds.validate()

    @Test("validate() refuses warn >= critical for every signal")
    func validateRefusesWarnAtOrAboveCritical() {
        #expect(throws: MonitoringThresholds.ValidationError.warnNotBelowCritical(.webhookSilence)) {
            try MonitoringThresholds(webhookSilenceWarnDays: 10, webhookSilenceCriticalDays: 10).validate()
        }
        #expect(throws: MonitoringThresholds.ValidationError.warnNotBelowCritical(.failedIngests)) {
            try MonitoringThresholds(failedIngestsWarnCount: 5, failedIngestsCriticalCount: 5).validate()
        }
        #expect(throws: MonitoringThresholds.ValidationError.warnNotBelowCritical(.staleInFlight)) {
            try MonitoringThresholds(staleInFlightWarnCount: 6, staleInFlightCriticalCount: 5).validate()
        }
        #expect(throws: MonitoringThresholds.ValidationError.warnNotBelowCritical(.overdueEnergy)) {
            try MonitoringThresholds(overdueEnergyWarnCount: 10, overdueEnergyCriticalCount: 10).validate()
        }
        #expect(throws: MonitoringThresholds.ValidationError.warnNotBelowCritical(.reconciliationStale)) {
            try MonitoringThresholds(
                reconciliationStaleWarnMultiplier: 4, reconciliationStaleCriticalMultiplier: 4
            ).validate()
        }
        #expect(throws: MonitoringThresholds.ValidationError.warnNotBelowCritical(.unscoredWorkouts)) {
            try MonitoringThresholds(unscoredWorkoutsWarnCount: 3, unscoredWorkoutsCriticalCount: 3).validate()
        }
        #expect(throws: MonitoringThresholds.ValidationError.warnNotBelowCritical(.deadLetterPushes)) {
            try MonitoringThresholds(deadLetterPushesWarnCount: 5, deadLetterPushesCriticalCount: 5).validate()
        }
        #expect(throws: MonitoringThresholds.ValidationError.warnNotBelowCritical(.filesystemUse)) {
            try MonitoringThresholds(filesystemUseWarnPercent: 85, filesystemUseCriticalPercent: 85).validate()
        }
        #expect(throws: MonitoringThresholds.ValidationError.warnNotBelowCritical(.archiveCount)) {
            try MonitoringThresholds(archiveCountWarnCount: 5_000, archiveCountCriticalCount: 5_000).validate()
        }
    }

    @Test("validate() refuses a non-positive window or log interval")
    func validateRefusesNonPositiveWindows() {
        #expect(throws: MonitoringThresholds.ValidationError.nonPositiveWindow("staleInFlightSeconds")) {
            try MonitoringThresholds(staleInFlightSeconds: 0).validate()
        }
        #expect(throws: MonitoringThresholds.ValidationError.nonPositiveWindow("overdueGraceSeconds")) {
            try MonitoringThresholds(overdueGraceSeconds: -1).validate()
        }
        #expect(throws: MonitoringThresholds.ValidationError.nonPositiveWindow("deadLetterWindowDays")) {
            try MonitoringThresholds(deadLetterWindowDays: 0).validate()
        }
        #expect(throws: MonitoringThresholds.ValidationError.nonPositiveWindow("warnLogIntervalSeconds")) {
            try MonitoringThresholds(warnLogIntervalSeconds: 0).validate()
        }
    }

    @Test(".default validates cleanly")
    func defaultValidates() throws {
        try MonitoringThresholds.default.validate()
    }

    // MARK: - MonitoringWarnLogGate

    @Test("A warn signal is eligible immediately, then not again until the interval has elapsed")
    func warnLogGateThrottlesPerSignal() async {
        let gate = MonitoringWarnLogGate()
        let start = Self.now

        let first = await gate.eligibleForLogging([.failedIngests], at: start, interval: 21_600)
        #expect(first == [.failedIngests])

        let tooSoon = await gate.eligibleForLogging(
            [.failedIngests], at: start.addingTimeInterval(21_599), interval: 21_600
        )
        #expect(tooSoon.isEmpty)

        let afterInterval = await gate.eligibleForLogging(
            [.failedIngests], at: start.addingTimeInterval(21_600), interval: 21_600
        )
        #expect(afterInterval == [.failedIngests])
    }

    @Test("Each signal's cooldown is tracked independently")
    func warnLogGateTracksSignalsIndependently() async {
        let gate = MonitoringWarnLogGate()
        let start = Self.now

        _ = await gate.eligibleForLogging([.failedIngests], at: start, interval: 21_600)
        let mixed = await gate.eligibleForLogging(
            [.failedIngests, .deadLetterPushes], at: start.addingTimeInterval(60), interval: 21_600
        )

        #expect(mixed == [.deadLetterPushes])
    }
}
