import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
@Suite("Phone strength standards")
struct PhoneStrengthStandardsTests {
    @Test("The report reads the existing endpoint and preserves server dates, thresholds and all five identities")
    func readsServerReport() async throws {
        let payload = strengthStandardsFixture()
        let data = try JSONEncoder().encode(payload)
        let client = SkillsAPIClient(baseURL: URL(string: "https://example.test/api")!, readKey: "read-key",
            transport: { request in
                #expect(request.url?.path == "/api/strength-standards")
                #expect(request.value(forHTTPHeaderField: "Authorization") == "read-key")
                #expect(request.httpMethod == "GET")
                return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            })
        let report = try await client.strengthStandards()
        #expect(report == payload)
        #expect(report.standards.map(\.id) == ["bench-press", "overhead-press", "squat", "deadlift", "pull-up"])
        #expect(report.standards[0].qualifyingLift?.occurredAt == Date(timeIntervalSince1970: 1_700_000_000))
    }

    @Test("An incomplete report is an error, never a fabricated five-standard achievement list")
    func rejectsMissingAndDuplicateRows() async throws {
        let rows = strengthStandardsFixture().standards
        for invalid in [Array(rows.dropLast()), Array(rows.dropLast()) + [rows[0]]] {
            let data = try JSONEncoder().encode(StrengthStandardsPayload(standards: invalid))
            let client = SkillsAPIClient(baseURL: URL(string: "https://example.test")!, readKey: "read",
                transport: { request in
                    (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
                })
            await #expect(throws: SkillsAPIError.malformedResponse) { try await client.strengthStandards() }
        }
    }

    @Test("Malformed progress, evidence, dates and award claims never become visible attainment")
    func rejectsMalformedReportFields() async throws {
        // Each mutation is independent: a missing check for that field would
        // accept an otherwise valid report and fabricate its displayed state.
        let invalidFields: [(String, String)] = [
            ("progress", "-0.1"), ("progress", "1e400"),
            ("ratio", "-1"), ("ratio", "1e400"),
            ("weightKilograms", "-1"), ("weightKilograms", "1e400"),
            ("repetitions", "-1"), ("repetitions", "1e400"),
            ("estimatedOneRepMaxKilograms", "-1"), ("estimatedOneRepMaxKilograms", "1e400"),
            ("bodyMassKilograms", "-1"), ("bodyMassKilograms", "1e400"),
            ("occurredAt", "1e200"), ("occurredAt", "1e400"),
            ("achievedAt", "1e200"), ("achievedAt", "1e400"),
            ("skill", "\"quads\""), ("id", "\"unknown-lift\""),
            ("awarded", "false"), ("verified", "false")
        ]
        for (field, value) in invalidFields {
            let data = try reportDataChangingFirstRow(field: field, jsonValue: value)
            let client = responseClient(data)
            await #expect(throws: SkillsAPIError.malformedResponse,
                          "Accepted malformed \(field): \(value)") {
                try await client.strengthStandards()
            }
        }
    }

    @Test("Both aggregate counts must agree with the server rows")
    func rejectsContradictoryTotals() async throws {
        for (field, value) in [("achieved", 5), ("awarded", 5), ("achieved", -1), ("awarded", -1)] {
            var object = try #require(JSONSerialization.jsonObject(
                with: JSONEncoder().encode(strengthStandardsFixture())) as? [String: Any])
            object[field] = value
            let data = try JSONSerialization.data(withJSONObject: object)
            let client = responseClient(data)
            await #expect(throws: SkillsAPIError.malformedResponse) { try await client.strengthStandards() }
        }
    }

    @Test("Unverified attainment requires a measured body-mass ratio, never configured mass or pull-ups")
    func rejectsImpossibleUnverifiedAttainment() async throws {
        let original = strengthStandardsFixture().standards
        let bench = original[0]
        let configured = StrengthStandardPayload(id: bench.id, title: bench.title, skill: bench.skill,
            requirement: bench.requirement, ratio: bench.ratio, repetitions: nil,
            achieved: true, verified: false, awarded: false, achievedAt: bench.achievedAt,
            qualifyingLift: bench.qualifyingLift, bestLift: bench.bestLift, progress: bench.progress,
            bodyMassSource: "configured", matchedTemplateIDs: bench.matchedTemplateIDs)
        let pullUp = original[4]
        let lift = StrengthStandardLiftPayload(workoutID: "pull-up-workout", occurredAt: Date(timeIntervalSince1970: 1_700_000_000),
            templateID: "fixture-pull-up", title: "Pull Up", weightKilograms: nil, repetitions: 10,
            estimatedOneRepMaxKilograms: nil, bodyMassKilograms: nil)
        let unverifiedPullUp = StrengthStandardPayload(id: pullUp.id, title: pullUp.title, skill: pullUp.skill,
            requirement: pullUp.requirement, ratio: nil, repetitions: 10,
            achieved: true, verified: false, awarded: false, achievedAt: lift.occurredAt,
            qualifyingLift: lift, bestLift: lift, progress: 1,
            bodyMassSource: nil, matchedTemplateIDs: pullUp.matchedTemplateIDs)
        for rows in [[configured] + Array(original.dropFirst()), Array(original.dropLast()) + [unverifiedPullUp]] {
            let client = responseClient(try JSONEncoder().encode(StrengthStandardsPayload(standards: rows)))
            await #expect(throws: SkillsAPIError.malformedResponse) { try await client.strengthStandards() }
        }
    }

    @Test("No evidence is legitimately verified but unachieved and unawarded")
    func acceptsServerEmptyReport() async throws {
        let empty = strengthStandardsFixture(empty: true)
        // StrengthStandards.evaluate deliberately sets verified=true whenever
        // achieved=false. It does not mean an absent lift was awarded.
        let client = responseClient(try JSONEncoder().encode(empty))
        let report = try await client.strengthStandards()
        #expect(report.achieved == 0)
        #expect(report.awarded == 0)
        #expect(report.standards.allSatisfy { !$0.achieved && $0.verified && !$0.awarded && $0.bestLift == nil })
    }

    private func responseClient(_ data: Data) -> SkillsAPIClient {
        SkillsAPIClient(baseURL: URL(string: "https://example.test")!, readKey: "read",
            transport: { request in
                (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            })
    }

    private func reportDataChangingFirstRow(field: String, jsonValue: String) throws -> Data {
        let payload = strengthStandardsFixture()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var row = String(decoding: try encoder.encode(payload.standards[0]), as: UTF8.self)
        let pattern = "\"" + field + "\":(?:\"[^\"]*\"|true|false|-?[0-9]+(?:\\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)"
        let expression = try NSRegularExpression(pattern: pattern)
        let match = try #require(expression.firstMatch(in: row, range: NSRange(row.startIndex..., in: row)))
        let range = try #require(Range(match.range, in: row))
        row.replaceSubrange(range, with: "\"" + field + "\":" + jsonValue)
        let rest = try payload.standards.dropFirst().map { String(decoding: try encoder.encode($0), as: UTF8.self) }
        return Data(("{\"achieved\":2,\"awarded\":1,\"standards\":[" + ([row] + rest).joined(separator: ",") + "]}").utf8)
    }

    @Test("Unverified attainment stays distinct from confirmed attainment and absent evidence")
    func presentsServerAttainmentWithoutInventingAwards() {
        let report = strengthStandardsFixture()
        #expect(PhoneStrengthStandardPresentation(report.standards[0]).status == .confirmed)
        #expect(PhoneStrengthStandardPresentation(report.standards[1]).status == .needsVerification)
        #expect(PhoneStrengthStandardPresentation(report.standards[2]).status == .inProgress)
        #expect(PhoneStrengthStandardPresentation(report.standards[3]).status == .noEvidence)
        #expect(PhoneStrengthStandardPresentation(report.standards[4]).status == .noEvidence)
        #expect(PhoneStrengthStandardPresentation(report.standards[3]).requiresBodyMass)
        #expect(!PhoneStrengthStandardPresentation(report.standards[4]).requiresBodyMass)
        #expect(PhoneStrengthStandardPresentation(report.standards[0]).progressFraction == 1)
        #expect(PhoneStrengthStandardPresentation(report.standards[2]).progressFraction == 0.75)
    }

    @Test("A failed refresh keeps a dated read and retry replaces it")
    func failedRefreshAndRetry() async {
        let settings = connectedSettings()
        let replies = StrengthReplies([.success(strengthStandardsFixture()), .failure(.transport),
                                      .success(strengthStandardsFixture(empty: true))])
        let readDate = Date(timeIntervalSince1970: 1_800_000_000)
        let store = PhoneStrengthStandardsStore(settings: settings,
            fetch: { _, _ in try await replies.next() }, now: { readDate })
        await store.refresh()
        #expect(store.report?.awarded == 1)
        #expect(store.refreshedAt == readDate)
        await store.refresh()
        #expect(store.report?.awarded == 1)
        #expect(store.errorMessage != nil)
        #expect(store.refreshedAt == readDate)
        await store.refresh()
        #expect(store.report?.awarded == 0)
        #expect(store.errorMessage == nil)
    }

    @Test("Switching account hides the previous report immediately and ignores its late reply")
    func ignoresPreviousAccount() async {
        let settings = connectedSettings()
        let gate = StrengthReplyGate()
        let store = PhoneStrengthStandardsStore(settings: settings, fetch: { _, _ in await gate.read() })
        let pending = Task { await store.refresh() }
        await gate.waitUntilReading()
        #expect(store.isLoading)
        settings.readKey = "another-account"
        #expect(store.report == nil)
        #expect(store.refreshedAt == nil)
        await gate.finish(strengthStandardsFixture())
        await pending.value
        #expect(store.report == nil)
        #expect(store.refreshedAt == nil)
        #expect(!store.isLoading)
    }

    @Test("An account change also hides an already loaded report before a new request")
    func hidesLoadedReportAfterAccountChange() async {
        let settings = connectedSettings()
        let store = PhoneStrengthStandardsStore(settings: settings, fetch: { _, _ in strengthStandardsFixture() })
        await store.refresh()
        #expect(store.report != nil)
        settings.serverURLString = "https://other.example.test"
        #expect(store.report == nil)
        #expect(store.refreshedAt == nil)
    }

    private func connectedSettings() -> ConnectionSettings {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://standards.example.test"
        settings.readKey = "read"
        return settings
    }
}

private actor StrengthReplies {
    var replies: [Result<StrengthStandardsPayload, SkillsAPIError>]
    init(_ replies: [Result<StrengthStandardsPayload, SkillsAPIError>]) { self.replies = replies }
    func next() throws -> StrengthStandardsPayload { try replies.removeFirst().get() }
}

private actor StrengthReplyGate {
    var continuation: CheckedContinuation<StrengthStandardsPayload, Never>?
    func read() async -> StrengthStandardsPayload {
        await withCheckedContinuation { continuation = $0 }
    }
    func waitUntilReading() async { while continuation == nil { await Task.yield() } }
    func finish(_ payload: StrengthStandardsPayload) { continuation?.resume(returning: payload); continuation = nil }
}

func strengthStandardsFixture(empty: Bool = false) -> StrengthStandardsPayload {
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let ids = ["bench-press", "overhead-press", "squat", "deadlift", "pull-up"]
    let titles = ["Bodyweight bench", "Bodyweight overhead press", "1.5× squat", "2× deadlift", "Ten strict pull-ups"]
    let skills = ["chest", "shoulders", "quads", "back", "back"]
    let requirements = ["1.0 × body mass", "1.0 × body mass", "1.5 × body mass", "2 × body mass", "10 repetitions"]
    return StrengthStandardsPayload(standards: ids.indices.map { index in
        let hasLift = !empty && index < 3
        let achieved = !empty && index < 2
        let lift: StrengthStandardLiftPayload? = hasLift ? StrengthStandardLiftPayload(
            workoutID: "fixture-workout-\(index)", occurredAt: date,
            templateID: "fixture-\(ids[index])",
            title: ["Bench Press (Barbell)", "Overhead Press (Barbell)", "Squat (Barbell)"][index],
            weightKilograms: [75.0, 66.0, 67.5][index], repetitions: 10,
            estimatedOneRepMaxKilograms: [100.0, 88.0, 90.0][index], bodyMassKilograms: 80) : nil
        return StrengthStandardPayload(id: ids[index], title: titles[index], skill: skills[index],
            requirement: requirements[index], ratio: index < 4 ? [1.0, 1.0, 1.5, 2.0][index] : nil,
            repetitions: index == 4 ? 10 : nil, achieved: achieved, verified: !achieved || index != 1,
            awarded: achieved && index == 0, achievedAt: achieved ? date : nil,
            qualifyingLift: achieved ? lift : nil, bestLift: hasLift ? lift : nil,
            progress: hasLift ? [1.25, 1.1, 0.75][index] : 0,
            bodyMassSource: hasLift ? "measured" : nil, matchedTemplateIDs: ["fixture-\(ids[index])"])
    })
}
