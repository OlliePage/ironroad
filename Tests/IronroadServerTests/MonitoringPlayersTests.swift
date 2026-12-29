import Foundation
import IronroadCore
import Testing

@testable import IronroadServer

/// The health report once there is more than one player.
@Suite("The health report for every player")
struct MonitoringPlayersTests {
    private static let now = Date(timeIntervalSince1970: 1_798_000_000)
    private static let friend = try! UserID("friend-1")
    private static let other = try! UserID("friend-2")

    private struct Store: MonitoringStore {
        struct Fault: Error {}
        var measured: [UserID: MonitoringMeasurements]

        func measure(at now: Date, for user: UserID) async throws -> MonitoringMeasurements {
            guard let measurements = measured[user] else { throw Fault() }
            return measurements
        }
    }

    private func report(
        _ measured: [UserID: MonitoringMeasurements], players: (@Sendable () async throws -> [UserID])? = nil
    ) async -> MonitoringReportPayload {
        let all = Array(measured.keys)
        return await MonitoringReportBuilder(store: Store(measured: measured), players: players ?? { all })
            .report(at: Self.now, for: .owner)
    }

    private func signal(_ id: MonitoringSignalID, in report: MonitoringReportPayload) throws -> MonitoringSignalPayload {
        try #require(report.signals.first { $0.id == id })
    }

    @Test("Each signal is the worst anybody has, and says whose it is")
    func worstOfEach() async throws {
        let report = await report([
            .owner: MonitoringMeasurements(failedIngests: 1, unscoredWorkouts: 1),
            Self.friend: MonitoringMeasurements(failedIngests: 999),
            Self.other: MonitoringMeasurements(overdueEnergy: 999, unscoredWorkouts: 1)
        ])
        #expect(report.status == .critical)
        #expect(report.signals.count == MonitoringSignalID.allCases.count)
        let failed = try signal(.failedIngests, in: report)
        #expect(failed.value == 999 && failed.status == .critical && failed.note == "For player friend-1.")
        #expect(try signal(.overdueEnergy, in: report).note == "For player friend-2.")
        // No worse than the owner's, so the owner's stays.
        #expect(try signal(.unscoredWorkouts, in: report).note == nil)
    }

    @Test("Nobody else's Hevy is read, so nobody else can be late or silent")
    func onlyTheOwnersHevy() async {
        let longAgo = Self.now.addingTimeInterval(-90 * 86_400)
        let report = await report([
            .owner: MonitoringMeasurements(
                lastIngestClaimAt: Self.now, reconciliationLastPassAt: Self.now, reconciliationIntervalSeconds: 3_600),
            Self.friend: MonitoringMeasurements(
                lastIngestClaimAt: longAgo, reconciliationIntervalSeconds: 3_600, reconciliationReferenceAt: longAgo)
        ])
        #expect(report.status == .ok)
    }

    @Test("A player's own Hevy that has stopped being read is a warning at most, and says whose and why")
    func playersOwnHevy() async throws {
        let longAgo = Self.now.addingTimeInterval(-90 * 86_400)
        func friends(_ state: HevyConnection.State, failed: Int = 0) async -> MonitoringReportPayload {
            await report([
                .owner: MonitoringMeasurements(
                    lastIngestClaimAt: Self.now, reconciliationLastPassAt: Self.now, reconciliationIntervalSeconds: 3_600),
                Self.friend: MonitoringMeasurements(
                    failedIngests: failed, reconciliationLastPassAt: longAgo, reconciliationIntervalSeconds: 3_600, ownHevy: state)
            ])
        }
        let late = await friends(.connected)
        #expect(late.status == .warn)
        #expect(try signal(.reconciliationStale, in: late).note?.hasPrefix("For player friend-1.") == true)

        // Lifts that failed with a good key are this server's fault. With a
        // refused one they wait for the player.
        #expect(await friends(.connected, failed: 999).status == .critical)
        let refused = await friends(.refused, failed: 999)
        #expect(refused.status == .warn)
        #expect(try signal(.failedIngests, in: refused).note?.contains("Hevy does not take their key.") == true)
        #expect(!(late.signals + refused.signals).contains { $0.id == .webhookSilence && $0.status != .ok })
    }

    @Test("A friend's iPhone that sends no Energy is a warning, and the owner's is still critical")
    func quietPhones() async throws {
        let quiet = MonitoringMeasurements(energyRecentScoredWorkouts: 1, energyProvisionalScores: 999)
        let friends = await report([.owner: MonitoringMeasurements(), Self.friend: quiet])
        #expect(friends.status == .warn)
        #expect(try signal(.energySnapshotStale, in: friends).note?.hasPrefix("For player friend-1. Missing") == true)
        #expect(await report([.owner: quiet, Self.friend: MonitoringMeasurements()]).status == .critical)
    }

    @Test("What belongs to the whole server is counted once")
    func wholeServer() async throws {
        let report = await report([
            .owner: MonitoringMeasurements(deadLetterPushes: 1), Self.friend: MonitoringMeasurements(deadLetterPushes: 1)
        ])
        #expect(try signal(.deadLetterPushes, in: report) == signal(.deadLetterPushes, in: await self.report(
            [.owner: MonitoringMeasurements(deadLetterPushes: 1)])))
    }

    @Test("One player who cannot be measured, or a list that cannot be read, is never well")
    func faults() async {
        let everyone = [UserID.owner, Self.friend]
        #expect(await report([.owner: MonitoringMeasurements()], players: { everyone }).status == .critical)
        #expect(await report([.owner: MonitoringMeasurements()], players: { throw Store.Fault() }).status == .critical)
    }
}
