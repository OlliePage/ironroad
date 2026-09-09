import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Workout source status client")
struct WorkoutSyncClientTests {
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
