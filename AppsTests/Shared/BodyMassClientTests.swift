import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Manual body-mass client")
struct BodyMassClientTests {
    @Test("State and original receipt use RFC3339 dates and separate raw credentials")
    func readsAndRecordsExactCanonicalBytes() async throws {
        let reading = try massPreparedFixture()
        let state = massStateFixture()
        let read = MassHTTPRecorder(data: try APIJSONCoding.encode(state))
        #expect(try await massClient(read).state() == state)
        #expect(await read.requests.first?.value(forHTTPHeaderField: "Authorization") == "mass-read")
        let receipt = massReceiptFixture(reading: reading)
        let write = MassHTTPRecorder(data: try APIJSONCoding.encode(receipt))
        #expect(try await massClient(write).record(reading) == receipt)
        #expect(await write.requests.first?.value(forHTTPHeaderField: "Authorization") == "mass-app-write")
        #expect(await write.requests.first?.httpBody == reading.body)
        #expect(await write.requests.first?.url?.path == "/body-mass")
        let object = try #require(JSONSerialization.jsonObject(with: reading.body) as? [String: Any])
        #expect(Set(object.keys) == ["readingID", "kilograms", "measuredAt", "source"])
        #expect(object["measuredAt"] is String)
        #expect(object["source"] as? String == "manual")
        #expect(reading.request.measuredAt != Date(timeIntervalSince1970: 1_000.123456))
        #expect(try PreparedBodyMassReading.restore(body: reading.body) == reading)
    }

    @Test("Duplicate receipts preserve the original reading but may return another current mean")
    func duplicateAndStaleLatestAreValid() async throws {
        let reading = try massPreparedFixture()
        let state = massStateFixture(asOf: Date(timeIntervalSince1970: 900_000), average: 80, latestKg: 90)
        let receipt = massReceiptFixture(reading: reading, state: state, duplicate: true)
        #expect(try await massClient(MassHTTPRecorder(data: APIJSONCoding.encode(receipt))).record(reading) == receipt)
        let configured = BodyMassStatePayload(asOf: state.asOf, averageKilograms: 30, latest: nil, source: .configured)
        #expect(try await massClient(MassHTTPRecorder(data: APIJSONCoding.encode(configured))).state() == configured)
    }

    @Test("Invalid input and missing scoped keys never reach transport")
    func validatesInputAndKeyBoundariesBeforeTransport() async throws {
        for value in [39.9, 250.1, .infinity, .nan] {
            #expect(throws: BodyMassClientError.invalidInput) {
                try PreparedBodyMassReading.prepare(kilograms: value, measuredAt: Date(timeIntervalSince1970: 1_000),
                    readingID: massReadingID, now: Date(timeIntervalSince1970: 2_000))
            }
        }
        for value in [40.0, 250.0] { _ = try massPreparedFixture(kilograms: value) }
        let recorder = MassHTTPRecorder(data: Data())
        let read = BodyMassClient(baseURL: URL(string: "https://mass.invalid")!, readKey: "",
                                  appWriteKey: "mass-app-write", transport: .init(send: { try await recorder.send($0) }))
        await #expect(throws: BodyMassClientError.readNotConfigured) { _ = try await read.state() }
        let write = BodyMassClient(baseURL: URL(string: "https://mass.invalid")!, readKey: "mass-read",
                                   transport: .init(send: { try await recorder.send($0) }))
        let reading = try massPreparedFixture()
        await #expect(throws: BodyMassClientError.writeNotConfigured) { _ = try await write.record(reading) }
        #expect(await recorder.requests.isEmpty)
    }

    @Test("Invalid state and mismatched receipt data cannot confirm a write")
    func rejectsInvalidStateAndReceipt() async throws {
        let reading = try massPreparedFixture()
        let state = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(massStateFixture())) as? [String: Any])
        let edits: [(inout [String: Any]) -> Void] = [
            { $0["unknown"] = true }, { $0["schemaVersion"] = 2 },
            { $0["asOf"] = 1_000 }, { $0["averageKilograms"] = -1 },
            { $0["averageKilograms"] = 300 }, { $0["windowDays"] = 8 },
            { $0["latest"] = NSNull() }, { $0["source"] = "configured" },
            { value in var latest = value["latest"] as! [String: Any]; latest["unknown"] = true; value["latest"] = latest },
            { value in var latest = value["latest"] as! [String: Any]; latest["kilograms"] = 30; value["latest"] = latest }
        ]
        for (variant, edit) in edits.enumerated() {
            var object = state; edit(&object)
            let recorder = MassHTTPRecorder(data: try JSONSerialization.data(withJSONObject: object))
            do { _ = try await massClient(recorder).state(); Issue.record("Accepted state mutation \(variant)") }
            catch let error as BodyMassClientError { #expect(error == .malformedResponse) }
        }
        let receipt = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(massReceiptFixture(reading: reading))) as? [String: Any])
        let receiptEdits: [(inout [String: Any]) -> Void] = [
            { $0["readingID"] = "mass-11111111-1111-1111-1111-111111111111" },
            { $0["kilograms"] = 81 }, { $0["measuredAt"] = "1970-01-01T00:00:00Z" },
            { $0["source"] = "healthkit" }, { $0["projectionRunID"] = 0 },
            { $0["schemaVersion"] = 2 }, { $0["unexpected"] = true }
        ]
        for (variant, edit) in receiptEdits.enumerated() {
            var object = receipt; edit(&object)
            let recorder = MassHTTPRecorder(data: try JSONSerialization.data(withJSONObject: object))
            do { _ = try await massClient(recorder).record(reading); Issue.record("Accepted receipt mutation \(variant)") }
            catch let error as BodyMassClientError { #expect(error == .malformedResponse) }
        }
    }

    @Test("HTTP errors are bounded and contain no arbitrary server body")
    func sanitizesHTTPErrors() async throws {
        let statuses: [(Int, BodyMassClientError)] = [(400, .rejected), (401, .unauthorised),
            (409, .conflict), (413, .payloadTooLarge), (404, .unavailable), (503, .unavailable)]
        let reading = try massPreparedFixture()
        for (status, expected) in statuses {
            let client = massClient(MassHTTPRecorder(data: Data("private measurement provider diagnostics".utf8), status: status))
            await #expect(throws: expected) { _ = try await client.record(reading) }
            #expect(!expected.localizedDescription.contains("private measurement"))
        }
    }

    @Test("A player who has never recorded a weight is told apart from a server that cannot say")
    func neverGiven() async {
        for (status, expected) in [(404, BodyMassClientError.neverGiven), (503, .unavailable)] {
            let client = massClient(MassHTTPRecorder(data: Data(), status: status))
            await #expect(throws: expected) { _ = try await client.state() }
        }
    }

    @Test("Malformed IDs and dates are rejected before a request can be prepared")
    func rejectsInvalidIDsAndDates() throws {
        for id in ["mass-invalid", "MASS-11111111-2222-3333-4444-555555555555",
                   "mass-AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE", massReadingID + "\n"] {
            #expect(throws: BodyMassClientError.invalidInput) {
                try PreparedBodyMassReading.prepare(kilograms: 82.4, measuredAt: Date(timeIntervalSince1970: 1_000),
                    readingID: id, now: Date(timeIntervalSince1970: 2_000))
            }
        }
        for date in [Date(timeIntervalSince1970: .infinity), Date(timeIntervalSince1970: .nan),
                     Date(timeIntervalSince1970: 253_402_300_800), Date(timeIntervalSince1970: 2_301)] {
            #expect(throws: BodyMassClientError.invalidInput) {
                try PreparedBodyMassReading.prepare(kilograms: 82.4, measuredAt: date,
                    readingID: massReadingID, now: Date(timeIntervalSince1970: 2_000))
            }
        }
        _ = try PreparedBodyMassReading.prepare(kilograms: 82.4, measuredAt: Date(timeIntervalSince1970: 2_300),
            readingID: massReadingID, now: Date(timeIntervalSince1970: 2_000))
    }

    @Test("Unsafe origins and oversized or redirected responses cannot publish state")
    func validatesOriginsAndByteBounds() async throws {
        let recorder = MassHTTPRecorder(data: try APIJSONCoding.encode(massStateFixture()))
        for origin in ["http://mass.invalid", "https://user:password@mass.invalid", "https://mass.invalid?query=1",
                       "https://mass.invalid#fragment"] {
            let client = BodyMassClient(baseURL: try #require(URL(string: origin)), readKey: "mass-read",
                transport: .init(send: { try await recorder.send($0) }))
            await #expect(throws: BodyMassClientError.invalidConfiguration) { _ = try await client.state() }
        }
        #expect(await recorder.requests.isEmpty)
        let large = massClient(MassHTTPRecorder(data: Data(repeating: 32, count: 32 * 1_024 + 1)))
        await #expect(throws: BodyMassClientError.payloadTooLarge) { _ = try await large.state() }
        #expect(throws: BodyMassClientError.invalidInput) {
            try PreparedBodyMassReading.restore(body: Data(repeating: 32, count: 2 * 1_024 + 1))
        }
        for origin in ["https://other-mass.invalid/body-mass", "https://mass.invalid:444/body-mass",
                       "http://mass.invalid/body-mass"] {
            let url = try #require(URL(string: origin))
            let redirected = BodyMassClient(baseURL: URL(string: "https://mass.invalid")!, readKey: "mass-read",
                transport: .init(send: { _ in
                    (try APIJSONCoding.encode(massStateFixture()),
                     try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/2", headerFields: nil)))
                }))
            await #expect(throws: BodyMassClientError.malformedResponse) { _ = try await redirected.state() }
        }
    }
}

let massReadingID = "mass-11111111-2222-3333-4444-555555555555"

func massPreparedFixture(kilograms: Double = 82.4) throws -> PreparedBodyMassReading {
    try .prepare(kilograms: kilograms, measuredAt: Date(timeIntervalSince1970: 1_000.123456),
                 readingID: massReadingID, now: Date(timeIntervalSince1970: 2_000))
}

func massStateFixture(asOf: Date = Date(timeIntervalSince1970: 2_000), average: Double = 80,
                      latestKg: Double = 90) -> BodyMassStatePayload {
    .init(asOf: asOf, averageKilograms: average,
          latest: .init(readingID: "mass-aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee", kilograms: latestKg,
                        measuredAt: Date(timeIntervalSince1970: 1_000), source: .manual), source: .measured)
}

func massReceiptFixture(reading: PreparedBodyMassReading, state: BodyMassStatePayload = massStateFixture(),
                        duplicate: Bool = false) -> BodyMassReceiptPayload {
    .init(readingID: reading.request.readingID, kilograms: reading.request.kilograms,
          measuredAt: reading.request.measuredAt, source: .manual, duplicate: duplicate,
          replayed: !duplicate, projectionRunID: 7, state: state)
}

private func massClient(_ recorder: MassHTTPRecorder) -> BodyMassClient {
    .init(baseURL: URL(string: "https://mass.invalid")!, readKey: "mass-read", appWriteKey: "mass-app-write",
          transport: .init(send: { try await recorder.send($0) }))
}

private actor MassHTTPRecorder {
    let data: Data
    let status: Int
    private(set) var requests: [URLRequest] = []
    init(data: Data, status: Int = 200) { self.data = data; self.status = status }
    func send(_ request: URLRequest) throws -> (Data, URLResponse) {
        requests.append(request)
        return (data, try #require(HTTPURLResponse(url: request.url!, statusCode: status,
            httpVersion: "HTTP/2", headerFields: ["Content-Type": "application/json"])))
    }
}
