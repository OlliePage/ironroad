import Foundation
import IronroadCore
import Testing
@testable import IronroadQA

@Suite("QA weigh-in write identity")
struct QAWeighInPlanTests {
    @Test("Printed retry after a lost acknowledgement reproduces the exact original body")
    func lostAcknowledgement() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000.987654)
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let first = try QAWeighInPlan(kilograms: 80.125, measuredAt: nil, readingID: nil,
            now: now, makeID: { id })
        guard case let .weighIn(kilograms, measuredAt, readingID) = try QACommandLine.parse(first.retryArguments) else {
            Issue.record("Printed retry did not parse as a weigh-in")
            return
        }
        let retry = try QAWeighInPlan(kilograms: kilograms, measuredAt: measuredAt, readingID: readingID,
            now: now.addingTimeInterval(86_400))
        #expect(retry.request == first.request)
        let body = try APIJSONCoding.encode(first.request)
        #expect(try APIJSONCoding.encode(retry.request) == body)
        #expect(try APIJSONCoding.decode(BodyMassReadingRequest.self, from: body) == first.request)
        #expect(first.request.source == .manual)
    }

    @Test("Explicit timestamps and IDs are frozen without reminting")
    func explicitInput() throws {
        let at = try APIJSONCoding.decode(Date.self, from: Data(#""2026-09-09T08:00:00.123Z""#.utf8))
        let id = "mass-00000000-0000-0000-0000-000000000002"
        let plan = try QAWeighInPlan(kilograms: 75, measuredAt: at, readingID: id,
            now: at.addingTimeInterval(86_400), makeID: { preconditionFailure("Must retain the supplied ID") })
        #expect(plan.request.readingID == id)
        #expect(plan.request.measuredAt == at)
        #expect(plan.retryArguments.contains("2026-09-09T08:00:00.123Z"))
    }

    @Test("Explicit finer-than-wire timestamps are refused rather than silently shifted")
    func unrepresentableExplicitTime() throws {
        let at = Date(timeIntervalSince1970: 1_800_000_000.123456)
        #expect(throws: BodyMassValidationError.invalidMeasuredAt) {
            try QAWeighInPlan(kilograms: 80, measuredAt: at, readingID: nil, now: at)
        }
    }
}
