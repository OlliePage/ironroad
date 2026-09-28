import Foundation
import HealthKit
import IronroadCore
import Testing
@testable import Ironroad

/// Review of PR #125, finding 2: the phone never uploaded the Health
/// activities Hills, Water and Mobility need. These test the static mapping
/// `HealthKitDiaryOutingClient.kind(for:)`/`.payload(...)` reads and builds
/// — no live HealthKit store or simulator needed, since both are pure
/// functions over an `HKWorkoutActivityType` value.
@Suite("HealthKit diary outing mapping")
struct HealthKitDiaryOutingClientTests {
    @Test("Every diary-relevant workout type maps to its outing kind; everything else maps to nil",
          arguments: [
            (HKWorkoutActivityType.running, DiaryOutingKind.running),
            (.trackAndField, .running),
            (.walking, .walking),
            (.hiking, .hiking),
            (.swimming, .swimming),
            (.waterFitness, .swimming),
            (.rowing, .rowing),
            (.paddleSports, .paddling),
            (.yoga, .yoga),
            (.pilates, .pilates),
            (.flexibility, .stretching),
            (.cooldown, .stretching),
            (.mindAndBody, .mindAndBody),
            (.taiChi, .mindAndBody),
          ] as [(HKWorkoutActivityType, DiaryOutingKind)])
    func mapsEveryListedType(type: HKWorkoutActivityType, expected: DiaryOutingKind) {
        #expect(HealthKitDiaryOutingClient.kind(for: type) == expected)
    }

    @Test("A workout type diaries have no use for maps to nil, not a guess",
          arguments: [
            HKWorkoutActivityType.traditionalStrengthTraining, .functionalStrengthTraining,
            .cycling, .highIntensityIntervalTraining, .cardioDance,
          ])
    func unmappedTypesAreNil(type: HKWorkoutActivityType) {
        #expect(HealthKitDiaryOutingClient.kind(for: type) == nil)
    }

    @Test("A payload carries distance and ascent through unchanged, and its id is the lowercased UUID")
    func payloadCarriesAscentAndDistance() throws {
        let uuid = UUID()
        let start = Date(timeIntervalSince1970: 1_788_000_000)
        let end = start.addingTimeInterval(3_600)
        let payload = try #require(HealthKitDiaryOutingClient.payload(
            uuid: uuid, type: .hiking, start: start, end: end,
            duration: 3_600, distanceMetres: 8_200, ascentMetres: 452
        ))
        #expect(payload.id == uuid.uuidString.lowercased())
        #expect(payload.kind == .hiking)
        #expect(payload.startedAt == start)
        #expect(payload.endedAt == end)
        #expect(payload.durationSeconds == 3_600)
        #expect(payload.distanceMetres == 8_200)
        #expect(payload.ascentMetres == 452)
    }

    @Test("A hike with no recorded ascent carries nil through, rather than 0")
    func payloadWithNoAscentStaysNil() throws {
        let payload = try #require(HealthKitDiaryOutingClient.payload(
            uuid: UUID(), type: .hiking, start: Date(), end: Date().addingTimeInterval(1_800),
            duration: 1_800, distanceMetres: nil, ascentMetres: nil
        ))
        #expect(payload.ascentMetres == nil)
        #expect(payload.distanceMetres == nil)
    }

    @Test("An unmapped type and a non-positive duration both build nothing")
    func payloadIsNilForUnmappedTypeOrBadDuration() {
        #expect(HealthKitDiaryOutingClient.payload(
            uuid: UUID(), type: .traditionalStrengthTraining, start: Date(), end: Date(),
            duration: 1_800, distanceMetres: nil, ascentMetres: nil
        ) == nil)
        #expect(HealthKitDiaryOutingClient.payload(
            uuid: UUID(), type: .running, start: Date(), end: Date(),
            duration: 0, distanceMetres: nil, ascentMetres: nil
        ) == nil)
    }
}
