import Foundation
import Testing
@testable import IronroadCore

@Suite("Who keeps a player's Energy")
struct RecoveryEnergyKeepingTests {
    typealias Source = RecoveryEnergySnapshotUploadPayload.SleepSource

    @Test("How long another device waits depends on what each knows about sleep", arguments: [
        (.measured, .assumed, 0), (.measured, .measured, 8), (.assumed, .assumed, 8), (.assumed, .measured, 36),
        (nil, .measured, 36), (nil, .assumed, 36), (.measured, nil, 36), (.assumed, nil, 36), (nil, nil, 36)
    ] as [(Source?, Source?, Double)])
    func silence(claimant: Source?, keeper: Source?, hours: Double) {
        let needed = hours * 3_600
        #expect(RecoveryEnergyKeeping.requiredSilence(claimant: claimant, keeper: keeper) == needed)
        #expect(RecoveryEnergyKeeping.mayTakeOver(claimant: claimant, keeper: keeper, keeperSilentFor: needed))
        #expect(!RecoveryEnergyKeeping.mayTakeOver(claimant: claimant, keeper: keeper, keeperSilentFor: needed - 1))
    }

    private let at = Date(timeIntervalSince1970: 1_791_158_400)

    private func answer(anchor: Date? = nil) -> RecoveryEnergyReadingPayload {
        .init(keeper: .init(storeInstanceID: "phone", sleepSource: .measured, heardFromAt: at),
              reading: .init(snapshotID: "6d70a9e5-3f73-4d55-bb55-8f904873c36c", storeInstanceID: "phone", energyRulesVersion: 3,
                             balance: 41, asOf: at, workoutCursor: 12, passiveAnchor: anchor ?? at.addingTimeInterval(-9_000),
                             sleepSource: .measured, timeZoneIdentifier: "Europe/London", costRevisionCursor: 2, receivedAt: at))
    }

    @Test("A reading survives the journey, and a player with none is told so in words")
    func payload() throws {
        let full = try answer().validated()
        #expect(try APIJSONCoding.decode(RecoveryEnergyReadingPayload.self, from: APIJSONCoding.encode(full)) == full)
        let none = try RecoveryEnergyReadingPayload(keeper: nil, reading: nil).validated()
        let data = try APIJSONCoding.encode(none)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["schemaVersion", "keeper", "reading"])
        #expect(object["keeper"] is NSNull && object["reading"] is NSNull)
        #expect(try APIJSONCoding.decode(RecoveryEnergyReadingPayload.self, from: data) == none)
    }

    @Test("A keeper without a reading, or a reading that makes no sense, is refused")
    func invalid() {
        #expect(throws: (any Error).self) {
            try RecoveryEnergyReadingPayload(keeper: answer().keeper, reading: nil).validated()
        }
        #expect(throws: (any Error).self) { try answer(anchor: at.addingTimeInterval(1)).validated() }
    }

    @Test("A device that does not keep the Energy is told the question is still open")
    func waiting() throws {
        let settled = RecoveryEnergyXPOutcomePayload(
            status: .applied, preWorkoutBalance: 80, tier: .freshLegs, multiplier: .init(numerator: 11, denominator: 10),
            formulaVersion: 1, baseXP: 340, awardedXP: 374, finalizationPolicy: .energyEvidence, evidenceSource: "cachedSnapshot")
        let waiting = try settled.waitingForTheKeeper().validated()
        #expect(waiting.status == .pending && waiting.preWorkoutBalance == nil && waiting.tier == nil)
        #expect(waiting.baseXP == 340 && waiting.awardedXP == 340)
        // The app that players already have reads this answer with a plain decoder.
        #expect(try JSONDecoder().decode(RecoveryEnergyXPOutcomePayload.self, from: JSONEncoder().encode(waiting)) == waiting)
    }

    @Test("Only a device taking over names the reading it carries on from")
    func upload() throws {
        func payload(continues: String?) -> RecoveryEnergySnapshotUploadPayload {
            .init(snapshotID: "6d70a9e5-3f73-4d55-bb55-8f904873c36c", storeInstanceID: "tablet", ledgerRevision: 1, balance: 41,
                  asOf: at, workoutCursor: 0, passiveAnchor: at, continuesSnapshotID: continues)
        }
        let plain = try #require(try JSONSerialization.jsonObject(with: APIJSONCoding.encode(payload(continues: nil))) as? [String: Any])
        #expect(plain.count == 9 && plain["continuesSnapshotID"] == nil)
        #expect(throws: Never.self) { try payload(continues: "0f0f0f0f-3f73-4d55-bb55-8f904873c36c").validated() }
        for wrong in ["", "not-an-id", "0F0F0F0F-3F73-4D55-BB55-8F904873C36C"] {
            #expect(throws: (any Error).self) { try payload(continues: wrong).validated() }
        }
    }
}
