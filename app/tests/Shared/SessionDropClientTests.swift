import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Session drop client")
struct SessionDropClientTests {
    private let baseURL = URL(string: "https://example.invalid/api")!

    @Test("GET /drops uses the read key and decodes the server's RFC 3339 listing")
    func listingWireContract() async throws {
        // Byte-for-byte what `APIJSONCoding.makeEncoder()` writes for the
        // route: sorted keys and a millisecond UTC date. A bare
        // `JSONDecoder` rejects the date, which is why the route needs
        // `sendAPI` rather than `get`.
        let body = Data("""
            {"bundles":[{"items":[{"itemID":"fragment_iron_frame","quantity":1},{"itemID":"lamp_lesser","quantity":2}],\
            "occurredAt":"2027-01-15T08:00:00.000Z","state":"unopened","workoutID":"w1"},\
            {"items":[],"occurredAt":"2027-01-14T08:00:00.000Z","state":"pending","workoutID":"w0"}],\
            "fragmentSets":[{"collected":1,"name":"Iron Frame","needed":5,"setID":"iron_frame","unlocked":false}]}
            """.utf8)
        let recorder = DropHTTPRecorder(status: 200, body: body)
        let client = SkillsAPIClient(baseURL: baseURL, readKey: "synthetic-read", appWriteKey: "synthetic-write",
            transport: { try await recorder.send($0) })

        let payload = try await client.drops()
        #expect(payload.bundles.map(\.workoutID) == ["w1", "w0"])
        #expect(payload.bundles[0].state == .unopened)
        #expect(payload.bundles[0].items == [.init(itemID: "fragment_iron_frame", quantity: 1),
                                             .init(itemID: "lamp_lesser", quantity: 2)])
        #expect(payload.bundles[0].occurredAt == Date(timeIntervalSince1970: 1_800_000_000))
        #expect(payload.bundles[1].state == .pending && payload.bundles[1].items.isEmpty)

        let request = try #require(await recorder.requests.first)
        #expect(request.url?.path == "/api/drops")
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "synthetic-read")
        #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
        #expect(request.httpBody == nil)
    }

    @Test("POST /drops/<id>/open uses the write key, sends no body and decodes the credit")
    func openWireContract() async throws {
        let response = OpenDropsResponse(workoutID: "w1", items: [.init(itemID: "lamp_lesser", quantity: 1)],
                                         opened: true, duplicate: false)
        let recorder = DropHTTPRecorder(status: 200, body: try APIJSONCoding.encode(response))
        let client = SkillsAPIClient(baseURL: baseURL, readKey: "synthetic-read", appWriteKey: "synthetic-write",
            transport: { try await recorder.send($0) })

        #expect(try await client.openDrop(workoutID: "w1") == response)
        let request = try #require(await recorder.requests.first)
        #expect(request.url?.path == "/api/drops/w1/open")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "synthetic-write")
        #expect(request.httpBody == nil)
    }

    @Test("Opening without the write key never reaches the server")
    func openNeedsTheWriteKey() async throws {
        let recorder = DropHTTPRecorder(status: 200, body: Data())
        for key in [nil, "", "  "] as [String?] {
            let client = SkillsAPIClient(baseURL: baseURL, readKey: "synthetic-read", appWriteKey: key,
                transport: { try await recorder.send($0) })
            await #expect(throws: SkillsAPIError.writeNotConfigured) { try await client.openDrop(workoutID: "w1") }
        }
        #expect(await recorder.requests.isEmpty)
    }

    @Test("A not-yet-final workout, a missing workout and a bad body stay distinguishable")
    func namedOpenFailures() async throws {
        let cases: [(Int, Data, SkillsAPIError)] = [
            (409, Data(#"{"error":{"code":"drops_pending"}}"#.utf8), .conflict),
            (404, Data(#"{"error":{"code":"unknown_workout"}}"#.utf8), .server(status: 404)),
            (401, Data(), .unauthorised),
            (503, Data(), .server(status: 503)),
            (200, Data("not-json".utf8), .malformedResponse)
        ]
        for (status, body, expected) in cases {
            let recorder = DropHTTPRecorder(status: status, body: body)
            let client = SkillsAPIClient(baseURL: baseURL, readKey: "synthetic-read", appWriteKey: "synthetic-write",
                transport: { try await recorder.send($0) })
            await #expect(throws: expected) { try await client.openDrop(workoutID: "w1") }
        }
    }
}

private actor DropHTTPRecorder {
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
