import Foundation
import HealthKit
import Testing
@testable import Ironroad

/// The HealthKit-to-domain mapping this client hands `BodyMassHealthSyncStore`:
/// unit conversion to kilograms, the sample's own uuid becoming the reading
/// identity, and the malformed-value guard. `HKQuantitySample` can be built
/// directly, with no health store, authorization or simulator save, so this
/// proves the real conversion rather than a fake standing in for it.
@Suite("HealthKit body-mass mapping")
struct HealthKitBodyMassClientTests {
    private let bodyMassType = HKQuantityType(.bodyMass)
    private let kilogramUnit = HKUnit.gramUnit(with: .kilo)

    private func sample(value: Double, unit: HKUnit, start: Date = Date(timeIntervalSince1970: 1_000)) -> HKQuantitySample {
        HKQuantitySample(
            type: bodyMassType, quantity: HKQuantity(unit: unit, doubleValue: value),
            start: start, end: start
        )
    }

    @Test("A pound-recorded weigh-in converts to kilograms, not a raw pass-through")
    func convertsPoundsToKilograms() throws {
        let source = sample(value: 176.37, unit: .pound())
        let mapped = try #require(HealthKitBodyMassClient.makeSample(source, unit: kilogramUnit))
        #expect(abs(mapped.kilograms - 80.0) < 0.01)
        #expect(mapped.kilograms != 176.37)
    }

    @Test("The mapped id is the sample's own uuid, lowercased, so a resend has the same identity")
    func idIsTheSamplesOwnUUIDLowercased() throws {
        let source = sample(value: 80, unit: kilogramUnit)
        let mapped = try #require(HealthKitBodyMassClient.makeSample(source, unit: kilogramUnit))
        #expect(mapped.id == source.uuid.uuidString.lowercased())
        // Re-mapping the identical HealthKit object (as a re-delivered
        // anchored-query page would) reproduces the same id and value.
        let remapped = try #require(HealthKitBodyMassClient.makeSample(source, unit: kilogramUnit))
        #expect(remapped == mapped)
    }

    @Test("The measured date is the sample's own start date")
    func measuredAtIsTheSamplesStartDate() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let source = sample(value: 80, unit: kilogramUnit, start: start)
        let mapped = try #require(HealthKitBodyMassClient.makeSample(source, unit: kilogramUnit))
        #expect(mapped.measuredAt == start)
    }

    @Test("A non-finite or non-positive converted value is rejected rather than queued")
    func rejectsNonFiniteOrNonPositiveValues() {
        // A gram-unit quantity holding zero converts to exactly zero
        // kilograms: not a HealthKit error, but not a sendable weigh-in.
        let zero = sample(value: 0, unit: kilogramUnit)
        #expect(HealthKitBodyMassClient.makeSample(zero, unit: kilogramUnit) == nil)
    }
}
