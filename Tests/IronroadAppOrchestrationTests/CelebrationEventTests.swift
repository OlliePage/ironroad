import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("Celebration event foundations")
struct CelebrationEventTests {
    @Test("Each existing reward maps to its approved size")
    func sizes() {
        for kind: CelebrationEvent.Kind in [.xp, .equipped, .commonDrop] {
            #expect(CelebrationEvent(sourceID: "reward", kind: kind).size == .small)
        }
        for kind: CelebrationEvent.Kind in [.levelUp(.chest), .casket, .diaryTier, .equipmentFound, .fightWon] {
            #expect(CelebrationEvent(sourceID: "reward", kind: kind).size == .medium)
        }
        for kind: CelebrationEvent.Kind in [.level99(.chest), .petWon(.back), .wholeDiary, .returnAfterGap] {
            #expect(CelebrationEvent(sourceID: "reward", kind: kind).size == .large)
        }
        for grade in LampGrade.allCases {
            #expect(CelebrationEvent(sourceID: "lamp", kind: .lamp(grade)).size == CelebrationSize.forLamp(grade))
        }
    }

    @Test("Causal identities survive repeated reads without collapsing distinct moments")
    func identity() {
        let a = CelebrationEvent(sourceID: "a:level:chest", kind: .levelUp(.back))
        #expect(a.id == CelebrationEvent(sourceID: "a:level:chest", kind: .levelUp(.back)).id)
        #expect(a.id != CelebrationEvent(sourceID: "a", kind: .levelUp(.back)).id)
        #expect(a.id != CelebrationEvent(sourceID: "a:level:chest", kind: .levelUp(.chest)).id)
        #expect(a.id != CelebrationEvent(sourceID: "a:level:chest", kind: .level99(.back)).id)
    }

    private func workout(_ id: String, start: Double?, end: Double) -> WorkoutSummaryPayload {
        .init(id: id, title: id, startedAt: start.map(Date.init(timeIntervalSince1970:)),
            endedAt: Date(timeIntervalSince1970: end), exerciseCount: 0, attributions: [], detailsAvailable: true)
    }

    @Test("Return requires the open game and authoritative exact predecessor, at seven elapsed days")
    func returnBoundary() {
        let first = workout("old", start: 1, end: 10)
        let current = workout("current", start: 604_810, end: 605_000)
        #expect(ReturnCelebrationEligibility.candidate(workout: current, earlierWorkouts: [first],
            predecessorIsAuthoritative: true, gameIsOpen: true) == "current")
        #expect(ReturnCelebrationEligibility.candidate(workout: current, earlierWorkouts: [first],
            predecessorIsAuthoritative: true, gameIsOpen: false) == nil)
        #expect(ReturnCelebrationEligibility.candidate(workout: current, earlierWorkouts: [first],
            predecessorIsAuthoritative: false, gameIsOpen: true) == nil)
        #expect(ReturnCelebrationEligibility.candidate(workout: workout("current", start: 604_809, end: 605_000),
            earlierWorkouts: [first], predecessorIsAuthoritative: true, gameIsOpen: true) == nil)
        let closer = workout("closer", start: 11, end: 12)
        for rows in [[first, closer], [closer, first]] {
            #expect(ReturnCelebrationEligibility.candidate(workout: current, earlierWorkouts: rows,
                predecessorIsAuthoritative: true, gameIsOpen: true) == nil)
        }
    }

    @Test("Absent, incomplete, overlapping, duplicated and non-finite history never creates a return")
    func returnRefusals() {
        let current = workout("current", start: 700_000, end: 700_100)
        let old = workout("old", start: 1, end: 10)
        for rows in [[], [old, old], [current], [workout("bad", start: 20, end: 10)],
                     [old, workout("overlap", start: 699_900, end: 700_001)],
                     [old, workout("future", start: 800_000, end: 800_100)],
                     [workout("bad", start: nil, end: .infinity)]] {
            #expect(ReturnCelebrationEligibility.candidate(workout: current, earlierWorkouts: rows,
                predecessorIsAuthoritative: true, gameIsOpen: true) == nil)
        }
        for item in [workout("none", start: nil, end: 700_100), workout("backwards", start: 700_200, end: 700_100),
                     workout("nan", start: .nan, end: 700_100)] {
            #expect(ReturnCelebrationEligibility.candidate(workout: item, earlierWorkouts: [old],
                predecessorIsAuthoritative: true, gameIsOpen: true) == nil)
        }
    }
}
