import Foundation
import Testing

@testable import IronroadCore

@Suite("Recovery Energy device snapshot")
struct RecoveryEnergyDeviceSnapshotTests {
    private let now = Date(timeIntervalSince1970: 1_788_270_000)

    @Test("Same-store snapshots accept only a greater revision")
    func monotonicRevision() {
        let current = snapshot(instance: "phone-a", revision: 4)
        #expect(!snapshot(instance: "phone-a", revision: 3).canReplace(current))
        #expect(!snapshot(instance: "phone-a", revision: 4).canReplace(current))
        #expect(snapshot(instance: "phone-a", revision: 5).canReplace(current))
        #expect(snapshot(instance: "phone-b", revision: 0).canReplace(current))
    }

    @Test("Malformed or unsupported snapshots cannot replace Watch state")
    func rejectsInvalidSnapshots() {
        let current = snapshot(instance: "phone-a", revision: 4)
        #expect(!snapshot(
            schemaVersion: 2,
            instance: "phone-a",
            revision: 5
        ).canReplace(current))
        #expect(!snapshot(
            instance: "phone-a",
            revision: 5,
            balance: 79,
            band: .energized
        ).canReplace(current))
        #expect(!snapshot(
            instance: "phone-a",
            revision: -1
        ).canReplace(current))
    }

    @Test("The encoded Watch contract contains only bounded derived keys")
    func privacyBoundedWireShape() throws {
        let payload = snapshot(instance: "phone-a", revision: 5)
        let data = try JSONEncoder().encode(payload)
        let object = try #require(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )

        #expect(Set(object.keys) == [
            "schemaVersion", "storeInstanceID", "revision", "balance", "band",
            "entries", "sleepState", "refreshedAt"
        ])
        for forbidden in [
            "sample", "uuid", "source", "stage", "anchor", "duration"
        ] {
            #expect(!String(decoding: data, as: UTF8.self)
                .lowercased().contains(forbidden))
        }
    }

    @Test("A usual night travels to the Watch as its points, and an older copy has none")
    func usualNight() throws {
        let sent = RecoveryEnergyDeviceSnapshot(storeInstanceID: "phone-a", revision: 1, balance: 80, band: .energized,
                                                entries: [], sleepState: .active, refreshedAt: now, usualNight: 26)
        let read = try JSONDecoder().decode(RecoveryEnergyDeviceSnapshot.self, from: JSONEncoder().encode(sent))
        #expect(read == sent && read.usualNight == 26)
        let old = try JSONEncoder().encode(snapshot(instance: "phone-a", revision: 5))
        #expect(try JSONDecoder().decode(RecoveryEnergyDeviceSnapshot.self, from: old).usualNight == nil)
    }

    @Test("Watch replica removes exact sleep and Deep-stage detail")
    func redactsHealthDerivedEntryDetail() throws {
        let base = RecoveryEnergyLedgerEntry(
            event: RecoveryEnergyEvent(
                id: "sleep:v1:123",
                kind: .sleep,
                effectiveAt: now,
                requestedDelta: 27,
                title: "Sleep recovery",
                detail: "7h 42m asleep",
                sleepDurationSeconds: 27_720
            ),
            balanceBefore: 50,
            appliedDelta: 27,
            balanceAfter: 77
        )
        let bonus = RecoveryEnergyLedgerEntry(
            event: RecoveryEnergyEvent(
                id: "sleep:v1:123:deep-bonus",
                kind: .sleep,
                effectiveAt: now,
                requestedDelta: 3,
                title: "Deep sleep bonus",
                detail: "1h 35m Deep sleep",
                sleepDurationSeconds: nil
            ),
            balanceBefore: 77,
            appliedDelta: 3,
            balanceAfter: 80
        )
        let payload = RecoveryEnergyDeviceSnapshot(
            storeInstanceID: "phone-a",
            revision: 6,
            balance: 80,
            band: .energized,
            entries: [base, bonus],
            sleepState: .active,
            refreshedAt: now
        )

        #expect(payload.entries.map(\.title) == [
            "Sleep recovery", "Sleep bonus"
        ])
        #expect(payload.entries.allSatisfy { $0.detail == nil })
        #expect(payload.entries.allSatisfy { $0.sleepDurationSeconds == nil })
        let wire = String(
            decoding: try JSONEncoder().encode(payload),
            as: UTF8.self
        ).lowercased()
        for forbidden in ["deep", "stage", "duration", "7h 42m", "1h 35m"] {
            #expect(!wire.contains(forbidden))
        }
    }

    @Test("A standard night keeps its name on the replica, since it holds no measured sleep")
    func standardNightKeepsItsName() throws {
        let night = RecoveryEnergyLedgerEntry(
            event: RecoveryEnergyEvent(
                id: "sleep:assumed:2026-10-15", kind: .sleep, effectiveAt: now, requestedDelta: 24,
                title: "Standard night", detail: nil, sleepDurationSeconds: nil
            ),
            balanceBefore: 76, appliedDelta: 24, balanceAfter: 100
        )
        let payload = RecoveryEnergyDeviceSnapshot(
            storeInstanceID: "phone-a", revision: 6, balance: 100, band: .energized,
            entries: [night], sleepState: .notEnabled, refreshedAt: now
        )
        #expect(payload.entries.map(\.title) == ["Standard night"])
        #expect(payload.entries.first?.isAssumedNight == true)
        #expect(try payload.validated() == payload)
        let decoded = try JSONDecoder().decode(
            RecoveryEnergyDeviceSnapshot.self, from: JSONEncoder().encode(payload))
        #expect(decoded.entries.map(\.title) == ["Standard night"])
    }

    @Test("Decoding cannot reintroduce private sleep detail")
    func decodingSanitizesHealthDerivedEntryDetail() throws {
        let privateEntry = RecoveryEnergyLedgerEntry(
            event: RecoveryEnergyEvent(
                id: "sleep:v1:123:deep-bonus",
                kind: .sleep,
                effectiveAt: now,
                requestedDelta: 3,
                title: "Deep sleep bonus",
                detail: "1h 35m Deep sleep from Private Tracker",
                sleepDurationSeconds: 5_700
            ),
            balanceBefore: 77,
            appliedDelta: 3,
            balanceAfter: 80
        )
        let unsafeWire = try JSONEncoder().encode(UnsafeSnapshotWire(
            schemaVersion: RecoveryEnergyDeviceSnapshot.schemaVersion,
            storeInstanceID: "phone-a",
            revision: 7,
            balance: 80,
            band: .energized,
            entries: [privateEntry],
            sleepState: .active,
            refreshedAt: now
        ))

        let decoded = try JSONDecoder().decode(
            RecoveryEnergyDeviceSnapshot.self,
            from: unsafeWire
        )
        let entry = try #require(decoded.entries.first)
        #expect(entry.id == "sleep:v1:123:bonus")
        #expect(entry.title == "Sleep bonus")
        #expect(entry.detail == nil)
        #expect(entry.sleepDurationSeconds == nil)
        #expect(try decoded.validated() == decoded)

        let safeWire = String(
            decoding: try JSONEncoder().encode(decoded),
            as: UTF8.self
        ).lowercased()
        for forbidden in ["deep", "private tracker", "duration", "5700"] {
            #expect(!safeWire.contains(forbidden))
        }
    }

    @Test("The Watch hears when real nights are counted on another device, and only then is this iPhone's own switch no answer",
          arguments: [(.notEnabled, true, true), (.enabledNoData, true, true), (.active, true, false),
                      (.notEnabled, false, false), (.notEnabled, nil, false)] as [(SleepRecoveryConnectionState, Bool?, Bool)])
    func sleepCountedElsewhere(state: SleepRecoveryConnectionState, elsewhere: Bool?, isInReading: Bool) throws {
        let payload = RecoveryEnergyDeviceSnapshot(
            storeInstanceID: "phone-a", revision: 6, balance: 80, band: .energized,
            entries: [], sleepState: state, refreshedAt: now, sleepCountsElsewhere: elsewhere
        )
        let wire = try JSONEncoder().encode(payload)
        #expect(String(decoding: wire, as: UTF8.self).contains("sleepCountsElsewhere") == (elsewhere != nil))
        let decoded = try JSONDecoder().decode(RecoveryEnergyDeviceSnapshot.self, from: wire).validated()
        #expect(decoded == payload && decoded.sleepIsInLatestReading == isInReading)
    }

    @Test("Initial snapshot is a valid neutral full balance")
    func initialSnapshot() throws {
        let initial = RecoveryEnergyDeviceSnapshot.initial(now: now)
        #expect(try initial.validated() == initial)
        #expect(initial.balance == 100)
        #expect(initial.band == .energized)
        #expect(initial.sleepState == .notEnabled)
    }

    private func snapshot(
        schemaVersion: Int = RecoveryEnergyDeviceSnapshot.schemaVersion,
        instance: String,
        revision: Int64,
        balance: Int = 80,
        band: RecoveryEnergyBand = .energized
    ) -> RecoveryEnergyDeviceSnapshot {
        RecoveryEnergyDeviceSnapshot(
            schemaVersion: schemaVersion,
            storeInstanceID: instance,
            revision: revision,
            balance: balance,
            band: band,
            entries: [],
            sleepState: .active,
            refreshedAt: now
        )
    }

    /// Deliberately mirrors the v1 wire shape without using the sanitizing
    /// RecoveryEnergyDeviceSnapshot initializer.
    private struct UnsafeSnapshotWire: Encodable {
        let schemaVersion: Int
        let storeInstanceID: String
        let revision: Int64
        let balance: Int
        let band: RecoveryEnergyBand
        let entries: [RecoveryEnergyLedgerEntry]
        let sleepState: SleepRecoveryConnectionState
        let refreshedAt: Date
    }
}
