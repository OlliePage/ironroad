import Foundation
import Testing
@testable import IronroadCore

private let t0 = Date(timeIntervalSince1970: 1_758_274_200) // 19 Sep 2026 09:30 UTC

private func hevy(_ id: String = "hevy-w-4", _ activity: ActivityType = .rowing, start: Double = 0, end: Double = 5400,
                  active: Double? = 300, metres: Double? = 1000) -> ActivityRecord {
    ActivityRecord(recordID: id, source: .hevy, sourceWorkoutID: "w", activity: activity,
                   windowStart: t0.addingTimeInterval(start), windowEnd: t0.addingTimeInterval(end), windowIsExact: false,
                   occurredAt: t0.addingTimeInterval(end), activeSeconds: active, elapsedSeconds: nil,
                   distanceMetres: metres, averageWatts: nil)
}

private func health(_ id: String = "health-a", _ activity: ActivityType = .rowing, start: Double = 3000, end: Double = 3320,
                    active: Double? = 305, metres: Double? = 990, watts: Double? = nil, heartRate: Double? = nil) -> ActivityRecord {
    ActivityRecord(recordID: id, source: .health, sourceWorkoutID: id, activity: activity,
                   windowStart: t0.addingTimeInterval(start), windowEnd: t0.addingTimeInterval(end), windowIsExact: true,
                   occurredAt: t0.addingTimeInterval(end), activeSeconds: active, elapsedSeconds: end - start,
                   distanceMetres: metres, averageWatts: watts, heartRateBaseXP: heartRate)
}

private func candidate(_ record: ActivityRecord, open: Bool = true) -> ActivityMatching.Candidate {
    .init(record: record, activityID: "activity-" + record.recordID, isOpenToNewcomerSource: open)
}

@Suite("Activity matching (D4)")
struct ActivityMatchingTests {

    @Test func sureMatchNeedsSameTypeTimingAndFiguresWithinFivePercent() {
        #expect(ActivityMatching.decide(newcomer: health(), candidates: [candidate(hevy())]) == .sure(candidate(hevy())))
    }

    @Test func fivePercentIsMeasuredAgainstTheLargerFigure() {
        let agrees = health(active: 300, metres: 950)
        let disagrees = health(active: 300, metres: 949)
        #expect(ActivityMatching.decide(newcomer: agrees, candidates: [candidate(hevy())]) == .sure(candidate(hevy())))
        #expect(ActivityMatching.decide(newcomer: disagrees, candidates: [candidate(hevy())]) == .doubtful(candidate(hevy())))
    }

    @Test func missingFiguresMakeADoubtfulCandidateNotASureOne() {
        let bare = health(active: nil, metres: nil)
        #expect(ActivityMatching.decide(newcomer: bare, candidates: [candidate(hevy())]) == .doubtful(candidate(hevy())))
    }

    @Test func overlapAloneDoesNotMerge() {
        let walk = health("health-a", .walking)
        #expect(ActivityMatching.decide(newcomer: walk, candidates: [candidate(hevy())]) == .found)
    }

    @Test func timingGraceIsFiveMinutesEachSide() {
        let justInside = health(start: -300, end: 0)
        let justOutside = health(start: -301, end: -1)
        #expect(ActivityMatching.decide(newcomer: justInside, candidates: [candidate(hevy())]) != .found)
        #expect(ActivityMatching.decide(newcomer: justOutside, candidates: [candidate(hevy())]) == .found)
        let lateEnd = health(start: 5400, end: 5701)
        #expect(ActivityMatching.decide(newcomer: lateEnd, candidates: [candidate(hevy())]) == .found)
    }

    @Test func twoRecordsFromOneSourceNeverMatch() {
        #expect(ActivityMatching.decide(newcomer: hevy("hevy-w-5"), candidates: [candidate(hevy())]) == .found)
        #expect(ActivityMatching.decide(newcomer: health("health-b"), candidates: [candidate(health())]) == .found)
    }

    /// Two half hours, 90 seconds apart, share exactly 95 per cent.
    @Test("Two Health recordings that share 95 per cent of the shorter are asked about", arguments: [
        (0.0, 1_800.0, 45.0, 1_755.0, true), (0, 1_800, 90, 1_890, true), (0, 1_800, 91, 1_891, false),
        (0, 1_800, 1_800, 3_600, false), (0, 1_800, 0, 0, false)
    ])
    func twoHealthRecordings(start: Double, end: Double, otherStart: Double, otherEnd: Double, asks: Bool) {
        let standing = [candidate(health(start: start, end: end))]
        let newcomer = health("health-b", start: otherStart, end: otherEnd)
        #expect((ActivityMatching.sameSourceDouble(newcomer: newcomer, standing: standing) != nil) == asks)
        #expect(ActivityMatching.sameSourceDouble(
            newcomer: health("health-b", .running, start: otherStart, end: otherEnd), standing: standing) == nil)
    }

    @Test func theRecordingSharingMostIsTheOneAskedAboutThenTheSmallerID() {
        let standing = [("health-d", 40.0), ("health-c", 10), ("health-b", 10)].map {
            candidate(health($0.0, start: $0.1, end: 1_800 + $0.1))
        }
        for order in [standing, standing.reversed()] {
            #expect(ActivityMatching.sameSourceDouble(newcomer: health(start: 0, end: 1_800), standing: order)?.record.recordID == "health-b")
        }
    }

    @Test func twoRowsInOneSessionStayDistinct() {
        // Both rows surely match the one Health workout: never link to both,
        // never guess silently. The closer one is asked about.
        let rowA = hevy("hevy-w-3", active: 300, metres: 1000)
        let rowB = hevy("hevy-w-4", active: 304, metres: 995)
        let decision = ActivityMatching.decide(newcomer: health(active: 305, metres: 995),
                                               candidates: [candidate(rowA), candidate(rowB)])
        #expect(decision == .doubtful(candidate(rowB)))
    }

    @Test func anActivityAlreadyHoldingTheNewcomersSourceIsClosed() {
        #expect(ActivityMatching.decide(newcomer: health(), candidates: [candidate(hevy(), open: false)]) == .found)
    }

    @Test func decisionIgnoresCandidateOrder() {
        let rows = [hevy("hevy-w-1", active: 290, metres: 1040), hevy("hevy-w-2", active: 330, metres: 1000),
                    hevy("hevy-w-3", active: nil, metres: nil)].map { candidate($0) }
        let newcomer = health(active: 305, metres: 990)
        let expected = ActivityMatching.decide(newcomer: newcomer, candidates: rows)
        for permutation in [rows.reversed(), [rows[1], rows[2], rows[0]], [rows[2], rows[0], rows[1]]] {
            #expect(ActivityMatching.decide(newcomer: newcomer, candidates: Array(permutation)) == expected)
        }
    }

    @Test func sureIsSymmetricInArrivalOrder() {
        let pairs: [(ActivityRecord, ActivityRecord)] = [(hevy(), health()), (hevy(), health(metres: 800)),
                                                         (hevy("hevy-w-4", .running), health()), (hevy(), health(start: -120))]
        for (h, k) in pairs {
            let healthFirst = ActivityMatching.decide(newcomer: h, candidates: [candidate(k)])
            let hevyFirst = ActivityMatching.decide(newcomer: k, candidates: [candidate(h)])
            switch (healthFirst, hevyFirst) {
            case (.found, .found), (.sure, .sure), (.doubtful, .doubtful): break
            default: Issue.record("asymmetric for \(h.recordID) / \(k.recordID)")
            }
        }
    }

    @Test func richerEvidencePays() {
        let rules = ActivityScoring.Rules.v6
        #expect(ActivityMatching.rank(health(watts: 110), rules: rules) == .power)
        #expect(ActivityMatching.rank(hevy(), rules: rules) == .distance)
        #expect(ActivityMatching.rank(health(active: 305, metres: nil, heartRate: 500), rules: rules) == .heartRate)
        #expect(ActivityMatching.rank(hevy(active: 300, metres: nil), rules: rules) == .duration)
        #expect(ActivityMatching.rank(hevy(active: 300, metres: .nan), rules: rules) == .duration)
        #expect(ActivityMatching.payingRecord(hevy(), health(watts: 110), rules: rules).recordID == "health-a")
        #expect(ActivityMatching.payingRecord(hevy(), health(active: 305, metres: nil, heartRate: 500), rules: rules).recordID == "hevy-w-4")
    }

    @Test func tiesGoToHealthWhicheverArrivedFirst() {
        let rules = ActivityScoring.Rules.v6
        #expect(ActivityMatching.payingRecord(hevy(), health(), rules: rules).recordID == "health-a")
        #expect(ActivityMatching.payingRecord(health(), hevy(), rules: rules).recordID == "health-a")
    }
}
