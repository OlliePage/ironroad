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
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        #expect(try encoder.encode(retry.request) == encoder.encode(first.request))
        #expect(first.request.measuredAt.timeIntervalSince1970 == 1_800_000_000)
        #expect(first.request.source == .manual)
    }

    @Test("Explicit timestamps and IDs are frozen without reminting")
    func explicitInput() throws {
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        let id = "mass-00000000-0000-0000-0000-000000000002"
        let plan = try QAWeighInPlan(kilograms: 75, measuredAt: at, readingID: id,
            now: at.addingTimeInterval(86_400), makeID: { preconditionFailure("Must retain the supplied ID") })
        #expect(plan.request.readingID == id)
        #expect(plan.request.measuredAt == at)
    }
}
