import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("The record pill, moment by moment")
struct RecordPopUpTimelineTests {
    private func near(_ one: Double, _ other: Double, _ within: Double = 0.001) -> Bool { abs(one - other) <= within }

    @Test("It drops in, stays, and goes the way it came")
    func drops() {
        let times: [TimeInterval] = [-0.5, 0, 0.32, 1.65, 2, 2.74, 3, 5], places = times.map(RecordPopUpTimeline.drop)
        #expect(zip(places, [0, 0, 1, 1, 1, 1, 0, 0]).allSatisfy { near($0, $1) })
    }

    @Test("The light goes once round, meets its tail in a spark, and fades")
    func light() {
        #expect(RecordPopUpTimeline.edge(at: 0.3) == 0 && RecordPopUpTimeline.edge(at: 1.65) == 1 && RecordPopUpTimeline.edge(at: 3) == 1)
        #expect(near(RecordPopUpTimeline.edge(at: 0.9), 0.52, 0.01))
        #expect(RecordPopUpTimeline.line(at: 2.15) == 1 && near(RecordPopUpTimeline.line(at: 2.7), 0))
        #expect([1.58, 1.76, 2.18].map { RecordPopUpTimeline.spark(at: $0).opacity }.elementsEqual([0, 1, 0]) { near($0, $1) })
        #expect([1.6, 1.7875, 2.06875, 2.35].map(RecordPopUpTimeline.glow).elementsEqual([0, 1, 0.25, 0]) { near($0, $1) })
    }

    @Test("Which record and its figure, and nothing else")
    func words() {
        let said = [RecordLine.record(.oneRepMax, figure: 104), .record(.heaviestWeight, figure: 81.25), .record(.mostReps, figure: 6),
                    .record(.biggestSet, figure: 1_237.5), .moreThanYouWeigh(kilograms: 82.5)]
            .map { "\(WorkoutLogCopy.recordName($0)) \(WorkoutLogCopy.recordFigure($0))" }
        #expect(said == ["Best one-rep max 104 kg", "Best weight 81.25 kg", "Most reps 6", "Biggest set 1,237.5 kg", "More than you weigh 82.5 kg"])
    }
}
