import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

struct RandomEventHealthProofTests {
    let arrival = Date(timeIntervalSince1970: 1_800_000_000)

    func workout(metres: Double?, startOffset: Double = 60, minutes: Double = 30) -> RecordedCardioWorkout {
        RecordedCardioWorkout(
            id: "11111111-1111-1111-1111-111111111111", activity: .walking,
            start: arrival.addingTimeInterval(startOffset),
            end: arrival.addingTimeInterval(startOffset + minutes * 60),
            heartRateSamples: [], activeEnergyKilocalories: nil, distanceMetres: metres
        )
    }

    @Test func bestSingleOutingDoesNotAccumulate() {
        let first = RandomEventHealthProof.evaluate(
            templateID: .distanceOuting, params: .init(skill: .endurance, target: 5_000),
            arrivedAt: arrival, departsAt: nil, workout: workout(metres: 3_000),
            awardedSkill: .endurance, now: arrival.addingTimeInterval(10_000), previousBestMetres: 2_500
        )
        #expect(first?.bestMetres == 3_000)
        #expect(first?.satisfied == false)
    }

    @Test func judgeUsesPaceAndUncappedBest() {
        let slow = RandomEventHealthProof.evaluate(
            templateID: .pacedDistance, params: .init(skill: .endurance, target: 5_000, limitMinutes: 25),
            arrivedAt: arrival, departsAt: nil, workout: workout(metres: 5_600),
            awardedSkill: .endurance, now: arrival.addingTimeInterval(10_000), previousBestMetres: 0
        )
        #expect(slow?.bestMetres == 5_600)
        #expect(slow?.satisfied == false)
    }

    @Test func rejectsOldWrongSkillMissingAndInvalidDistance() {
        for candidate in [workout(metres: 6_000, startOffset: -60), workout(metres: nil), workout(metres: .infinity), workout(metres: -1)] {
            #expect(RandomEventHealthProof.evaluate(
                templateID: .distanceOuting, params: .init(skill: .endurance, target: 5_000),
                arrivedAt: arrival, departsAt: nil, workout: candidate,
                awardedSkill: .endurance, now: arrival.addingTimeInterval(10_000), previousBestMetres: 0
            ) == nil)
        }
        #expect(RandomEventHealthProof.evaluate(
            templateID: .distanceOuting, params: .init(skill: .endurance, target: 5_000),
            arrivedAt: arrival, departsAt: nil, workout: workout(metres: 6_000),
            awardedSkill: .conditioning, now: arrival.addingTimeInterval(10_000), previousBestMetres: 0
        ) == nil)
    }

    @Test func qualifyingProofUsesStableDerivedAwardIdentity() {
        let result = RandomEventHealthProof.evaluate(
            templateID: .distanceOuting, params: .init(skill: .endurance, target: 5_000),
            arrivedAt: arrival, departsAt: nil, workout: workout(metres: 5_100),
            awardedSkill: .endurance, now: arrival.addingTimeInterval(10_000), previousBestMetres: 0
        )
        #expect(result?.satisfied == true)
        #expect(result?.awardID == "derived-11111111-1111-1111-1111-111111111111")
    }
}

extension RandomEventHealthProofTests {
    @Test func rejectsUnfinishedAndDepartedWorkouts() {
        let candidate = workout(metres: 6_000)
        #expect(RandomEventHealthProof.evaluate(
            templateID: .distanceOuting, params: .init(skill: .endurance, target: 5_000),
            arrivedAt: arrival, departsAt: nil, workout: candidate,
            awardedSkill: .endurance, now: arrival.addingTimeInterval(600), previousBestMetres: 0
        ) == nil)
        #expect(RandomEventHealthProof.evaluate(
            templateID: .distanceOuting, params: .init(skill: .endurance, target: 5_000),
            arrivedAt: arrival, departsAt: arrival.addingTimeInterval(600), workout: candidate,
            awardedSkill: .endurance, now: arrival.addingTimeInterval(10_000), previousBestMetres: 0
        ) == nil)
    }
}
