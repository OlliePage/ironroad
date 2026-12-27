import Foundation
import IronroadCore
import Testing

@Suite("The app each workout came from")
struct LogBadgeTests {
    /// What a server from after the badge sends. An app from before it reads
    /// the same words and passes over the one it does not know.
    static func list(badge: String?) -> Data {
        Data("""
            {"workouts":[{"id":"w","title":"Push A","endedAt":0,"totalXP":0,"exerciseCount":1,"attributions":[],
              "detailsAvailable":true\(badge.map { ",\"badge\":\"\($0)\"" } ?? "")}]}
            """.utf8)
    }

    static func page(badge: String?) -> Data {
        Data("""
            {"id":"w","title":"Push A","endedAt":0,"totalXP":0,"attributions":[],"exercises":[],
              "detailsAvailable":true\(badge.map { ",\"badge\":\"\($0)\"" } ?? "")}
            """.utf8)
    }

    @Test(arguments: [nil, "hevy", "lantern"])
    func payloadsOpenWithOrWithoutABadge(_ badge: String?) throws {
        let row = try #require(try JSONDecoder().decode(WorkoutListPayload.self, from: Self.list(badge: badge)).workouts.first)
        let page = try JSONDecoder().decode(WorkoutDetailPayload.self, from: Self.page(badge: badge))
        #expect(row.title == "Push A")
        #expect(page.title == "Push A")
        #expect(row.badge == badge)
        #expect(page.badge == badge)
    }

    /// A badge from a later server draws nothing, rather than another app's.
    @Test func aBadgeThisAppDoesNotKnowIsNone() throws {
        let known = ["ironroad", "hevy", "health", "lantern", nil].map { badge -> LogBadge? in
            let row = WorkoutSummaryPayload(id: "w", title: "Push A", startedAt: nil, endedAt: .distantPast, exerciseCount: 1,
                                            attributions: [], detailsAvailable: true, badge: badge)
            return row.logBadge
        }
        #expect(known == [.ironroad, .hevy, .health, nil, nil])
        let page = try JSONDecoder().decode(WorkoutDetailPayload.self, from: Self.page(badge: "lantern"))
        #expect(page.logBadge == nil)
    }

    /// A row without one is sent, and kept on the device, as it always was.
    @Test func noBadgeIsNotWritten() throws {
        let row = try #require(try JSONDecoder().decode(WorkoutListPayload.self, from: Self.list(badge: nil)).workouts.first)
        #expect(!String(decoding: try JSONEncoder().encode(row), as: UTF8.self).contains("badge"))
    }

    @Test(arguments: [
        ("ironroad-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", LogBadge.ironroad),
        ("8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", .hevy),
        ("activity-hevy-w-4", .hevy),
        ("activity-hevy-ironroad-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2-4", .ironroad),
        ("activity-health-ride", .health),
        ("derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", .health),
    ])
    func eachEntryHasItsApp(_ entryID: String, _ app: LogBadge) {
        #expect(LogBadge(entryID: entryID) == app)
    }
}
