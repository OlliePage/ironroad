import Foundation
import Testing
@testable import IronroadCalibration

@Suite("Calibration report arithmetic")
struct CalibrationReportTests {
    @Test func unreachedMedianStaysCensored() throws {
        let result = try CalibrationDistribution.summarize([2, 4, nil, nil, nil])
        #expect(result.p10 == 2)
        #expect(result.p50 == nil)
        #expect(result.p90 == nil)
        #expect(result.unreachedFraction == 0.6)
        #expect(result.population == 5)
    }

    @Test func rankedPercentilesIncludeEverySeed() throws {
        let result = try CalibrationDistribution.summarize([4, 1, 3, 2])
        #expect(result.p10 == 1)
        #expect(result.p50 == 2)
        #expect(result.p90 == 4)
        #expect(result.p99 == 4)
        #expect(throws: (any Error).self) { try CalibrationDistribution.summarize([]) }
        #expect(throws: (any Error).self) { try CalibrationDistribution.summarize([Double.nan]) }
    }

    @Test func renderedReportMatchesData() throws {
        let result = try CalibrationDistribution.summarize([1.23456789, nil, nil])
        #expect(result.markdown == "1.235 / > horizon / > horizon / > horizon; 66.7% unreached")
        let encoded = try CalibrationEncoding.json(result)
        #expect(String(decoding: encoded, as: UTF8.self).contains("1.23456789"))
        let milestone = CalibrationMilestone(skill: "chest", level: 99, day: nil, workouts: nil)
        let censored = try String(decoding: CalibrationEncoding.json(milestone), as: UTF8.self)
        #expect(censored == "{\"day\":null,\"level\":99,\"skill\":\"chest\",\"workouts\":null}")
    }
}
