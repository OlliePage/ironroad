import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Workout source status client")
struct WorkoutSyncClientTests {
    @Test("Only skills requests advertise the forecast capability and decode coherent numeric-date forecasts")
    func skillsForecastCapabilityAndValidation() async throws {
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        let payload = liveSkillForecastFixture(at: at)
        let recorder = SyncHTTPRecorder(status: 200, body: try JSONEncoder().encode(payload))
        let client = SkillsAPIClient(baseURL: URL(string: "https://example.invalid/api")!, readKey: "read",
            transport: { try await recorder.send($0) })
        let decoded = try await client.skills()
        #expect(decoded == payload)
        let request = try #require(await recorder.requests.first)
        #expect(request.value(forHTTPHeaderField: "X-Ironroad-Decay-Forecast") == "1")
        #expect(request.value(forHTTPHeaderField: "X-Ironroad-Bests-Held") == "1")
        #expect(request.url?.path == "/api/skills")
        let syncRecorder = SyncHTTPRecorder(status: 200, body: try JSONEncoder().encode(workoutSyncFixture()))
        _ = try await SkillsAPIClient(baseURL: URL(string: "https://example.invalid/api")!, readKey: "read",
            transport: { try await syncRecorder.send($0) }).workoutSync()
        #expect(await syncRecorder.requests.first?.value(forHTTPHeaderField: "X-Ironroad-Decay-Forecast") == nil)
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(payload)) as? [String: Any])
        var rows = try #require(object["skills"] as? [[String: Any]])
        rows[0]["totalXP"] = 175
        object["skills"] = rows
        let bad = SyncHTTPRecorder(status: 200, body: try JSONSerialization.data(withJSONObject: object))
        let badClient = SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read",
            transport: { try await bad.send($0) })
        do { _ = try await badClient.skills(); Issue.record("Accepted incoherent skill forecast") }
        catch let error as SkillsAPIError { #expect(error == .malformedResponse) }
    }

    @Test("Status uses the real route's numeric dates and only the raw read credential")
    func numericDatesAndReadCredential() async throws {
        let payload = workoutSyncFixture()
        let recorder = SyncHTTPRecorder(status: 200, body: try JSONEncoder().encode(payload))
        let client = SkillsAPIClient(baseURL: URL(string: "https://example.invalid/api")!,
            readKey: "synthetic-read", appWriteKey: "synthetic-write",
            transport: { try await recorder.send($0) })
        #expect(try await client.workoutSync() == payload)
        let request = try #require(await recorder.requests.first)
        #expect(request.url?.path == "/api/sync")
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "synthetic-read")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(request.timeoutInterval == 15)
        #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
        #expect(request.httpBody == nil)
    }

    @Test("Missing routes, rejected credentials and malformed data remain named errors")
    func namedHTTPAndDecodeFailures() async throws {
        var unknownFailure = try #require(JSONSerialization.jsonObject(
            with: JSONEncoder().encode(workoutSyncFixture())) as? [String: Any])
        unknownFailure["failureCode"] = "future-provider-failure"
        let cases: [(Int, Data, SkillsAPIError)] = [
            (404, Data("provider-private-response".utf8), .server(status: 404)),
            (410, Data(), .server(status: 410)),
            (401, Data(), .unauthorised), (403, Data(), .unauthorised),
            (503, Data("provider-private-response".utf8), .server(status: 503)),
            (200, Data("not-json".utf8), .malformedResponse),
            (200, try JSONSerialization.data(withJSONObject: unknownFailure), .malformedResponse)
        ]
        for (status, body, expected) in cases {
            let recorder = SyncHTTPRecorder(status: status, body: body)
            let client = SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read",
                transport: { try await recorder.send($0) })
            do { _ = try await client.workoutSync(); Issue.record("Expected a status read failure") }
            catch let error as SkillsAPIError { #expect(error == expected) }
        }
    }

    @Test("The skill ledger request opts in to Atrophy rows (nt-decay-warning-ux, blocker fix)")
    func ledgerAdvertisesDecayCapability() async throws {
        let payload = SkillLedgerPayload(
            skill: Skill.biceps.rawValue,
            displayName: Skill.biceps.displayName,
            activeEffects: [],
            entries: [],
            hasMore: false
        )
        let recorder = SyncHTTPRecorder(status: 200, body: try JSONEncoder().encode(payload))
        let client = SkillsAPIClient(baseURL: URL(string: "https://example.invalid/api")!, readKey: "read",
            transport: { try await recorder.send($0) })
        #expect(try await client.ledger(for: .biceps) == payload)
        let request = try #require(await recorder.requests.first)
        #expect(request.value(forHTTPHeaderField: "X-Ironroad-Decay-Ledger") == "1")
        #expect(request.url?.path == "/api/skills/biceps/ledger")
        #expect(request.url?.query?.contains("limit=100") == true)
    }

    @Test("A caller that only needs the totals can ask for a short page; everyone else still gets a full one")
    func ledgerPageSize() async throws {
        let payload = SkillLedgerPayload(skill: "biceps", displayName: "Biceps", activeEffects: [], entries: [], hasMore: false)
        let recorder = SyncHTTPRecorder(status: 200, body: try JSONEncoder().encode(payload))
        let client = SkillsAPIClient(baseURL: URL(string: "https://example.invalid/api")!, readKey: "read",
            transport: { try await recorder.send($0) })
        _ = try await client.ledger(for: .biceps, limit: 1, includesDecay: false)
        _ = try await client.ledger(for: .biceps)
        #expect(await recorder.requests.map { $0.url?.query } == ["limit=1", "limit=100"])
        #expect(await recorder.requests.map { $0.value(forHTTPHeaderField: "X-Ironroad-Decay-Ledger") } == [nil, "1"])
    }

    @Test func ledgerContinuationIsEscapedAndReturned() async throws {
        let payload = SkillLedgerPayload(skill: "biceps", displayName: "Biceps", activeEffects: [], entries: [],
            hasMore: true, nextCursor: "next")
        let recorder = SyncHTTPRecorder(status: 200, body: try JSONEncoder().encode(payload))
        let client = SkillsAPIClient(baseURL: URL(string: "https://example.invalid/api")!, readKey: "read",
            transport: { try await recorder.send($0) })
        let response = try await client.ledger(for: .biceps, after: "a+/=cursor")
        #expect(response.nextCursor == "next")
        let request = try #require(await recorder.requests.first)
        let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
        #expect(items.first { $0.name == "after" }?.value == "a+/=cursor")
    }

    @Test func originalWorkoutModeIsExplicit() async throws {
        let detail = WorkoutDetailPayload(id: "removed", title: "Original", startedAt: nil, endedAt: Date(),
            attributions: [], exercises: [], detailsAvailable: false, detailMessage: nil,
            frozenOriginal: true, sourceRemoved: true)
        let recorder = SyncHTTPRecorder(status: 200, body: try JSONEncoder().encode(detail))
        let client = SkillsAPIClient(baseURL: URL(string: "https://example.invalid/api")!, readKey: "read",
            transport: { try await recorder.send($0) })
        #expect(try await client.workout(id: "removed", frozenOriginal: true).sourceRemoved == true)
        #expect(try #require(await recorder.requests.first).url?.query == "history=original")
    }

    @Test("Arbitrary transport text cannot reach the status presentation")
    func transportTextIsDiscarded() async throws {
        let client = SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read",
            transport: { _ in throw SyncPrivateTransportError() })
        do { _ = try await client.workoutSync(); Issue.record("Expected transport failure") }
        catch let error as SkillsAPIError {
            #expect(error == .transport)
            #expect(!error.localizedDescription.contains("private-provider-token"))
        }
    }
}

private actor SyncHTTPRecorder {
    let status: Int
    let body: Data
    private(set) var requests: [URLRequest] = []
    init(status: Int, body: Data) { self.status = status; self.body = body }
    func send(_ request: URLRequest) throws -> (Data, URLResponse) {
        requests.append(request)
        let response = try #require(HTTPURLResponse(url: request.url!, statusCode: status,
            httpVersion: "HTTP/2", headerFields: ["Content-Type": "application/json"]))
        return (body, response)
    }
}

struct SyncPrivateTransportError: Error, CustomStringConvertible {
    var description: String { "private-provider-token in arbitrary transport details" }
}
