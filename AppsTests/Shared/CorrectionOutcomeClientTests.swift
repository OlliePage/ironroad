import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Mixed progression inbox client")
struct CorrectionOutcomeClientTests {
    @Test("Decay digests decode through list, detail and seen with scoped credentials")
    func readsAndAcknowledgesDecayDigest() async throws {
        let digest = try phoneDecayDigestFixture()
        let page = try await correctionClient(CorrectionHTTPRecorder(data: correctionPageData([.decayDigest(digest)]))).unseenOutcomes()
        #expect(page.items == [.decayDigest(digest)] && page.outcomes.isEmpty && page.unseenCount == 1)
        let read = CorrectionHTTPRecorder(data: try APIJSONCoding.encode(digest))
        #expect(try await correctionClient(read).inboxItem(eventID: digest.id) == .decayDigest(digest))
        #expect(await read.requests.first?.value(forHTTPHeaderField: "Authorization") == "correction-read")
        #expect(await read.requests.first?.value(forHTTPHeaderField: "X-Ironroad-Decay-Digest") == "1")
        let seen = try phoneDecayDigestFixture(seenAt: digest.finalizedAt.addingTimeInterval(30))
        let write = CorrectionHTTPRecorder(data: try APIJSONCoding.encode(seen))
        #expect(try await correctionClient(write).markItemSeen(eventID: seen.id) == .decayDigest(seen))
        #expect(await write.requests.first?.value(forHTTPHeaderField: "Authorization") == "correction-notification")
        #expect(await write.requests.first?.value(forHTTPHeaderField: "X-Ironroad-Decay-Digest") == "1")
    }

    @Test("Digest envelopes reject conflicting kinds and additional keys")
    func rejectsConflictingDigestEnvelope() async throws {
        let digest = try phoneDecayDigestFixture()
        let raw = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(digest)) as? [String: Any])
        for row: [String: Any] in [
            ["kind": "correction", "decayDigest": raw],
            ["kind": "decayDigest", "decayDigest": raw, "correction": raw],
            ["kind": "decayDigest", "decayDigest": raw, "unknown": true],
            ["kind": "decayDigest", "decayDigest": NSNull()]
        ] {
            let body: [String: Any] = ["schemaVersion": 1, "outcomes": [], "items": [row], "unseenCount": 1, "hasMore": false]
            let client = correctionClient(CorrectionHTTPRecorder(data: try JSONSerialization.data(withJSONObject: body)))
            do { _ = try await client.unseenOutcomes(); Issue.record("Accepted conflicting digest envelope") }
            catch let error as WorkoutOutcomeClientError { #expect(error == .malformedResponse) }
        }
    }

    @Test("Malformed digests fail closed on all three receipt paths")
    func rejectsMalformedDigestOnEveryPath() async throws {
        let digest = try phoneDecayDigestFixture()
        let seed = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(digest)) as? [String: Any])
        let edits: [(inout [String: Any]) -> Void] = [
            { $0["kind"] = "correction" }, { $0["kind"] = "outcome" }, { $0["kind"] = "future" },
            { $0["schemaVersion"] = 2 }, { $0["forecastAt"] = $0["finalizedAt"] },
            { $0["unknown"] = true }, { $0.removeValue(forKey: "seenAt") }, { $0["skills"] = [] },
            { value in var rows = value["skills"] as! [[String: Any]]; rows[0]["unknown"] = true; value["skills"] = rows },
            { value in var rows = value["skills"] as! [[String: Any]]; rows[0]["levelAfter"] = 80; value["skills"] = rows }
        ]
        for (variant, edit) in edits.enumerated() {
            for route in 0..<3 {
                var object = seed
                if route == 2 { object["seenAt"] = "1970-01-01T00:40:00Z" }
                edit(&object)
                let body: [String: Any] = route == 1
                    ? ["schemaVersion": 1, "outcomes": [], "items": [["kind": "decayDigest", "decayDigest": object]], "unseenCount": 1, "hasMore": false] : object
                let client = correctionClient(CorrectionHTTPRecorder(data: try JSONSerialization.data(withJSONObject: body)))
                do {
                    if route == 0 { _ = try await client.inboxItem(eventID: digest.id) }
                    else if route == 1 { _ = try await client.unseenOutcomes() }
                    else { _ = try await client.markItemSeen(eventID: digest.id) }
                    Issue.record("Accepted digest mutation \(variant), route \(route)")
                } catch let error as WorkoutOutcomeClientError { #expect(error == .malformedResponse) }
            }
        }
    }

    @Test("New mixed and correction-only pages use the union count and legacy subset")
    func readsMixedAndCorrectionOnlyPages() async throws {
        let workout = try phoneOutcomeFixture()
        let correction = try phoneCorrectionFixture()
        let digest = try phoneDecayDigestFixture()
        for items: [ProgressionInboxItem] in [[.outcome(workout), .correction(correction)], [.correction(correction)],
            [.outcome(workout), .correction(correction), .decayDigest(digest)], [.decayDigest(digest)]] {
            let recorder = CorrectionHTTPRecorder(data: try correctionPageData(items))
            let page = try await correctionClient(recorder).unseenOutcomes()
            #expect(page.unseenCount == items.count)
            #expect(page.hasMore == false)
            #expect(page.outcomes == items.compactMap(\.workoutOutcome))
        }
    }

    @Test("Raw correction detail and seen documents use the read and notification keys")
    func readsAndAcknowledgesRawCorrection() async throws {
        let correction = try phoneCorrectionFixture()
        let read = CorrectionHTTPRecorder(data: try APIJSONCoding.encode(correction))
        #expect(try await correctionClient(read).inboxItem(eventID: correction.id) == .correction(correction))
        #expect(await read.requests.first?.value(forHTTPHeaderField: "Authorization") == "correction-read")
        let seen = try phoneCorrectionFixture(seenAt: correction.finalizedAt.addingTimeInterval(30))
        let write = CorrectionHTTPRecorder(data: try APIJSONCoding.encode(seen))
        #expect(try await correctionClient(write).markItemSeen(eventID: seen.id) == .correction(seen))
        #expect(await write.requests.first?.value(forHTTPHeaderField: "Authorization") == "correction-notification")
        #expect(await write.requests.first?.httpMethod == "POST")
        let body = try #require(await write.requests.first?.httpBody)
        let object = try #require(JSONSerialization.jsonObject(with: body) as? [String: Int])
        #expect(object == ["schemaVersion": 1])
    }

    @Test("Malformed union data never falls back to the readable legacy outcomes")
    func rejectsMalformedUnionRatherThanFallback() async throws {
        let workout = try phoneOutcomeFixture()
        let correction = try phoneCorrectionFixture()
        let valid = try #require(JSONSerialization.jsonObject(with: correctionPageData([.outcome(workout), .correction(correction)])) as? [String: Any])
        let edits: [(inout [String: Any]) -> Void] = [
            { $0["items"] = NSNull() },
            { $0["items"] = [] },
            { $0["unknown"] = true },
            { value in var rows = value["items"] as! [[String: Any]]; rows[1]["kind"] = "future"; value["items"] = rows },
            { value in var rows = value["items"] as! [[String: Any]]; rows[1]["outcome"] = rows[0]["outcome"]; value["items"] = rows },
            { value in var rows = value["items"] as! [[String: Any]]; rows[1]["unknown"] = true; value["items"] = rows },
            { value in var rows = value["items"] as! [[String: Any]]; rows[1]["correction"] = NSNull(); value["items"] = rows },
            { value in let rows = value["items"] as! [[String: Any]]; value["items"] = Array(rows.reversed()) },
            { value in let rows = value["items"] as! [[String: Any]]; value["items"] = [rows[0], rows[0]] },
            { $0["outcomes"] = [] }
        ]
        for (index, edit) in edits.enumerated() {
            var value = valid; edit(&value)
            let recorder = CorrectionHTTPRecorder(data: try JSONSerialization.data(withJSONObject: value))
            do { _ = try await correctionClient(recorder).unseenOutcomes(); Issue.record("Accepted union mutation \(index)") }
            catch let error as WorkoutOutcomeClientError { #expect(error == .malformedResponse) }
        }
    }

    @Test("Correction validation is strict on detail, nested list and seen paths")
    func rejectsInvalidCorrectionOnEveryPath() async throws {
        let correction = try phoneCorrectionFixture()
        let seed = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(correction)) as? [String: Any])
        let edits: [(inout [String: Any]) -> Void] = [
            { $0["kind"] = "outcome" },
            { $0.removeValue(forKey: "kind") },
            { $0["schemaVersion"] = 2 },
            { $0["totalXP"] = 25 },
            { $0["cause"] = "future" },
            { $0.removeValue(forKey: "seenAt") },
            { $0["skills"] = [] },
            { value in var rows = value["skills"] as! [[String: Any]]; rows[0]["unknown"] = true; value["skills"] = rows },
            { value in var rows = value["skills"] as! [[String: Any]]; rows[0]["levelAfter"] = 80; value["skills"] = rows },
            { value in var rows = value["skills"] as! [[String: Any]]; rows[0]["totalXPAfter"] = -1; value["skills"] = rows }
        ]
        for (variant, edit) in edits.enumerated() {
            for route in 0..<3 {
                var object = seed
                if route == 2 { object["seenAt"] = "1970-01-01T00:40:00Z" }
                edit(&object)
                let body: [String: Any] = route == 1
                    ? ["schemaVersion": 1, "outcomes": [], "items": [["kind": "correction", "correction": object]], "unseenCount": 1, "hasMore": false] : object
                let client = correctionClient(CorrectionHTTPRecorder(data: try JSONSerialization.data(withJSONObject: body)))
                do {
                    if route == 0 { _ = try await client.inboxItem(eventID: correction.id) }
                    else if route == 1 { _ = try await client.unseenOutcomes() }
                    else { _ = try await client.markItemSeen(eventID: correction.id) }
                    Issue.record("Accepted correction mutation \(variant), route \(route)")
                } catch let error as WorkoutOutcomeClientError { #expect(error == .malformedResponse) }
            }
        }
    }
}

private func correctionClient(_ recorder: CorrectionHTTPRecorder) -> WorkoutOutcomeClient {
    .init(baseURL: URL(string: "https://correction.invalid")!, readKey: "correction-read",
          notificationWriteKey: "correction-notification", appWriteKey: "correction-app",
          transport: .init(send: { try await recorder.send($0) }))
}

private actor CorrectionHTTPRecorder {
    let data: Data
    private(set) var requests: [URLRequest] = []
    init(data: Data) { self.data = data }
    func send(_ request: URLRequest) throws -> (Data, URLResponse) {
        requests.append(request)
        return (data, try #require(HTTPURLResponse(url: request.url!, statusCode: 200,
            httpVersion: "HTTP/2", headerFields: ["Content-Type": "application/json"])))
    }
}

func correctionPageData(_ items: [ProgressionInboxItem], unseenCount: Int? = nil) throws -> Data {
    let rows = try items.map { try JSONSerialization.jsonObject(with: APIJSONCoding.encode($0)) }
    let legacy = try items.compactMap(\.workoutOutcome).map { try JSONSerialization.jsonObject(with: APIJSONCoding.encode($0)) }
    let count = unseenCount ?? items.count
    return try JSONSerialization.data(withJSONObject: [
        "schemaVersion": 1, "items": rows, "outcomes": legacy, "unseenCount": count, "hasMore": count > items.count
    ])
}

func phoneCorrectionFixture(id: String = phoneEventID(95), seenAt: Date? = nil,
                            finalizedAt: Date = Date(timeIntervalSince1970: 1_500),
                            cause: CorrectionCause = .hevyEdit,
                            sourceWorkoutID: String = "edited-workout") throws -> CorrectionOutcomePayload {
    let skills = [WorkoutOutcomeSkillProgression(skill: .chest, totalXPBefore: 174, totalXPAfter: 83, levelBefore: 3, levelAfter: 2)]
    return try CorrectionOutcomePayload(id: id, cause: cause, sourceWorkoutID: sourceWorkoutID,
        occurredAt: finalizedAt.addingTimeInterval(-5), finalizedAt: finalizedAt, skills: skills,
        presentation: CorrectionContentV1.make(cause: cause, skills: skills), seenAt: seenAt).validated()
}

func phoneDecayDigestFixture(seenAt: Date? = nil) throws -> DecayDigestOutcomePayload {
    let at = Date(timeIntervalSince1970: 1_500)
    let skills = [WorkoutOutcomeSkillProgression(skill: .chest, totalXPBefore: 174, totalXPAfter: 83,
        levelBefore: 3, levelAfter: 2)]
    let forecastAt = at.addingTimeInterval(48 * 60 * 60)
    return try DecayDigestOutcomePayload(id: phoneEventID(96), occurredAt: at, finalizedAt: at,
        forecastAt: forecastAt, skills: skills,
        presentation: DecayDigestContentV1.make(skills: skills, forecastAt: forecastAt), seenAt: seenAt).validated()
}
