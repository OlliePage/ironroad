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

// What the phone may claim for a saved outing.
extension RandomEventHealthProofTests {
    private var id: String { "11111111-1111-1111-1111-111111111111" }
    private var anotherID: String { "22222222-2222-2222-2222-222222222222" }

    private func receipt(
        _ linkState: ActivityLinkState = .founding, for uuid: String? = nil,
        paying baseXP: [WorkoutXPAttributionPayload] = [.init(skill: .calves, xp: 300), .init(skill: .endurance, xp: 900)]
    ) -> HealthActivityReceiptPayload {
        HealthActivityReceiptPayload(
            submissionID: "health-\(uuid ?? id)", activityID: "activity-health-\(id)", linkState: linkState,
            method: .performanceDistance, explanation: "", baseXP: baseXP, duplicate: false)
    }

    @Test func onlyAnAnswerThatPaysThisOutingsEnduranceIsAccepted() {
        func accepted(_ receipt: HealthActivityReceiptPayload) -> Bool {
            RandomEventHealthProof.isAccepted(receipt, submissionID: "health-\(id)")
        }
        for state in [ActivityLinkState.founding, .linked, .separated] { #expect(accepted(receipt(state))) }
        #expect(!accepted(receipt(.pending)))
        #expect(!accepted(receipt(for: anotherID)))
        #expect(!accepted(receipt(paying: [])))
        #expect(!accepted(receipt(paying: [.init(skill: .conditioning, xp: 900)])))
        #expect(!accepted(receipt(paying: [.init(skill: .endurance, xp: 0)])))
    }

    @Test func eitherSavedIDClaimsUnderTheWorkoutsOwnAward() {
        for saved in ["derived-\(id)", "health-\(id)"] {
            #expect(RandomEventHealthProof.claimID(savedAwardID: saved, workoutID: id) == "derived-\(id)")
        }
        for saved in [nil, "", id, "health-", "derived-\(anotherID)", "health-\(anotherID)", "health-\(id)-1",
                      "activity-health-\(id)"] {
            #expect(RandomEventHealthProof.claimID(savedAwardID: saved, workoutID: id) == nil)
        }
        #expect(RandomEventHealthProof.claimID(savedAwardID: "health-walk", workoutID: "walk") == nil)
    }

    @Test func aSavedOutingCountsOnlyOnceTheServerHasPaidIt() {
        func claim(_ saved: String, recorded: Bool = true, accepted: Bool?, note: String? = nil) -> String? {
            RandomEventHealthProof.acceptedClaimID(
                savedAwardID: saved, workoutID: id, isRecorded: recorded, accepted: accepted, note: note)
        }
        for saved in ["derived-\(id)", "health-\(id)"] {
            #expect(claim(saved, accepted: true) == "derived-\(id)")
            // A conflict, a pending answer, or one that pays no Endurance.
            #expect(claim(saved, accepted: false) == nil)
            #expect(claim(saved, accepted: false, note: "Already recorded.") == nil)
            // Queued, waiting or skipped.
            #expect(claim(saved, recorded: false, accepted: nil) == nil)
            #expect(claim(saved, recorded: false, accepted: true) == nil)
        }
        #expect(claim("health-\(anotherID)", accepted: true) == nil)
    }

    /// The app that first sent activities saved no mark with them.
    @Test func anUnmarkedOutingCountsWhenTheServerRecordedItWithoutComment() {
        func claim(_ saved: String, note: String?) -> String? {
            RandomEventHealthProof.acceptedClaimID(
                savedAwardID: saved, workoutID: id, isRecorded: true, accepted: nil, note: note)
        }
        #expect(claim("health-\(id)", note: nil) == "derived-\(id)")
        #expect(claim("health-\(id)", note: "Already recorded by the server with a different figure.") == nil)
        #expect(claim("health-\(anotherID)", note: nil) == nil)
        // The older award has always carried its mark, and still needs it.
        #expect(claim("derived-\(id)", note: nil) == nil)
    }
}

// The visitors who ask for minutes.
extension RandomEventHealthProofTests {
    private func sitting(_ skill: Skill = .conditioning, startOffset: Double = 60, lasting: Double = 1_200,
                         counting seconds: Double? = nil) -> RandomEventHealthProof.Sitting {
        let start = arrival.addingTimeInterval(startOffset)
        return .init(awardID: "derived-\(id)", skill: skill, start: start, end: start.addingTimeInterval(lasting),
                     seconds: seconds ?? lasting)
    }

    private func judge(_ sitting: RandomEventHealthProof.Sitting, for skill: Skill = .conditioning,
                       template: RandomEventTemplateID = .conditioningOuting, best: Int = 0) -> RandomEventHealthProof.MinutesResult? {
        RandomEventHealthProof.evaluate(
            templateID: template, params: .init(skill: skill, target: 20), arrivedAt: arrival,
            departsAt: arrival.addingTimeInterval(7_200), sitting: sitting, now: arrival.addingTimeInterval(10_000),
            previousBestMinutes: best)
    }

    @Test func minutesAreJudgedOnOneSittingInsideTheVisit() {
        let enough = judge(sitting())
        #expect(enough?.satisfied == true && enough?.bestMinutes == 20 && enough?.awardID == "derived-\(id)")
        // A minute short twice over is still a minute short, and keeps the better of the two.
        let short = judge(sitting(lasting: 1_140), best: 19)
        #expect(short?.satisfied == false && short?.bestMinutes == 19)
        // An hour with twenty minutes asleep in it is what was awake.
        #expect(judge(sitting(.prayer, lasting: 3_600, counting: 1_100), for: .prayer, template: .mindfulSitting)?.satisfied == false)
        for outside in [sitting(startOffset: -1), sitting(startOffset: 6_000), sitting(.endurance), sitting(counting: 0),
                        sitting(counting: 1_300), sitting(counting: .infinity)] {
            #expect(judge(outside) == nil)
        }
        #expect(judge(sitting(.endurance), for: .endurance, template: .distanceOuting) == nil)
    }

    @Test func anOutingCountsForTheSkillTheServerPaidMost() {
        func skill(_ receipt: HealthActivityReceiptPayload) -> Skill? {
            RandomEventHealthProof.paidSkill(receipt, submissionID: "health-\(id)")
        }
        #expect(skill(receipt()) == .endurance)
        #expect(skill(receipt(paying: [.init(skill: .endurance, xp: 100), .init(skill: .conditioning, xp: 900)])) == .conditioning)
        #expect(skill(receipt(.pending)) == nil)
        #expect(skill(receipt(for: anotherID)) == nil)
        #expect(skill(receipt(paying: [])) == nil)
    }
}
