import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Workout outcome client")
struct WorkoutOutcomeClientTests {
    private let baseURL = URL(string: "https://example.test/api")!
    private let eventID = "evt_0123456789abcdef0123456789abcdef"

    @Test("Reads unseen and exact frozen outcomes with the read credential")
    func readsFrozenOutcomesWithReadKey() async throws {
        let outcome = fixtureOutcome()
        let recorder = HTTPRecorder(stubs: [
            .init(status: 200, data: try listData([outcome])),
            .init(status: 200, data: try APIJSONCoding.encode(outcome))
        ])
        let client = makeClient(recorder: recorder)

        let page = try await client.unseenOutcomes(limit: 20)
        let direct = try await client.outcome(eventID: eventID)

        #expect(page.outcomes == [outcome])
        #expect(direct.presentation.contentVersion == 1)
        #expect(direct.presentation.title == "LEVEL UP!")
        #expect(direct.presentation.body == "Bench Press raised Chest to level 2.")
        #expect(direct.presentation.iconToken == .skill(.chest))
        #expect(direct.presentation.actionIdentifier == .viewLevels)

        let requests = await recorder.recordedRequests()
        #expect(requests.count == 2)
        #expect(requests[0].value(forHTTPHeaderField: "Authorization") == "read-secret")
        #expect(requests[0].timeoutInterval == 15)
        #expect(requests[0].cachePolicy == .reloadIgnoringLocalCacheData)
        #expect(requests[0].url?.path == "/api/outcomes")
        #expect(URLComponents(url: requests[0].url!, resolvingAgainstBaseURL: false)?
            .queryItems == [
                URLQueryItem(name: "state", value: "unseen"),
                URLQueryItem(name: "limit", value: "20")
            ])
        #expect(requests[1].url?.path == "/api/outcomes/\(eventID)")
    }

    @Test("A Health result decodes like a Hevy workout")
    func healthResultDecodesLikeAWorkout() async throws {
        let outcome = fixtureOutcome(
            source: .healthKit,
            sourceWorkoutID: "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2",
            workoutID: "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2",
            workoutTitle: "Mindful minutes"
        )
        let recorder = HTTPRecorder(stubs: [
            .init(status: 200, data: try APIJSONCoding.encode(outcome))
        ])
        let client = makeClient(recorder: recorder)

        let direct = try await client.outcome(eventID: eventID)

        #expect(direct == outcome)
    }

    @Test("Receipt and registration mutations use only the notification key")
    func notificationMutationsUseNotificationWriteKey() async throws {
        let seen = fixtureOutcome(seenAt: Date(timeIntervalSince1970: 2_000))
        let registration = registrationData(revision: 1)
        let recorder = HTTPRecorder(stubs: [
            .init(status: 200, data: try APIJSONCoding.encode(seen)),
            .init(status: 200, data: registration),
            .init(status: 204, data: Data())
        ])
        let client = makeClient(recorder: recorder)
        let token = Data([0x00, 0xab, 0xcd, 0xef])

        _ = try await client.markSeen(eventID: eventID)
        _ = try await client.registerPush(
            installationID: installationID,
            platform: .ios,
            environment: .sandbox,
            token: token,
            expectedRevision: nil,
            appVersion: "0.1.0"
        )
        _ = try await client.disablePush(
            installationID: installationID,
            platform: .ios,
            token: token,
            expectedRevision: 1
        )

        let requests = await recorder.recordedRequests()
        #expect(requests.map { $0.value(forHTTPHeaderField: "Authorization") }
            == ["notification-secret", "notification-secret", "notification-secret"])
        #expect(requests.map(\.httpMethod) == ["POST", "PUT", "DELETE"])
        #expect(requests.allSatisfy { $0.timeoutInterval == 15 })
        let registrationBody = try #require(requests[1].httpBody)
        let registrationObject = try JSONSerialization.jsonObject(
            with: registrationBody
        )
        let registrationJSON = try #require(registrationObject as? [String: Any])
        #expect(registrationJSON["token"] as? String == "00abcdef")
        #expect(registrationJSON["topic"] == nil)
        #expect(Set(registrationJSON.keys) == [
            "schemaVersion", "platform", "environment", "token",
            "expectedRevision", "appVersion"
        ])
    }

    @Test("Time zone reports use the notification key, PUT the device's zone route, and map 204/404 without touching revision")
    func updateTimeZoneRequestShapeAndStatusMapping() async throws {
        let recorder = HTTPRecorder(stubs: [
            .init(status: 204, data: Data()),
            .init(status: 404, data: Data())
        ])
        let client = makeClient(recorder: recorder)

        #expect(try await client.updateTimeZone(
            installationID: installationID,
            platform: .ios,
            timeZone: "Asia/Tokyo"
        ) == true)
        #expect(try await client.updateTimeZone(
            installationID: installationID,
            platform: .ios,
            timeZone: "Asia/Tokyo"
        ) == false)

        let requests = await recorder.recordedRequests()
        #expect(requests.count == 2)
        #expect(requests.allSatisfy { $0.httpMethod == "PUT" })
        #expect(requests.allSatisfy {
            $0.value(forHTTPHeaderField: "Authorization") == "notification-secret"
        })
        #expect(requests.allSatisfy { $0.url?.path == "/api/devices/\(installationID)/timezone" })
        let body = try #require(requests[0].httpBody)
        let object = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(object["timeZone"] as? String == "Asia/Tokyo")
        #expect(object["platform"] as? String == "ios")
        #expect(Set(object.keys) == ["schemaVersion", "platform", "timeZone"])
        // Never carries a revision: it must be impossible for this route to
        // race or conflict with `registerPush`'s CAS.
        #expect(object["expectedRevision"] == nil)
        #expect(object["revision"] == nil)
    }

    @Test("A non-empty 204 on the time zone route is malformed, and other statuses map like every other route")
    func updateTimeZoneMalformedAndErrorMapping() async throws {
        let malformed = HTTPRecorder(stubs: [.init(status: 204, data: Data([0x7b]))])
        #expect(await clientError {
            try await makeClient(recorder: malformed).updateTimeZone(
                installationID: installationID, platform: .ios, timeZone: "Asia/Tokyo"
            )
        } == .malformedResponse)

        let serverError = HTTPRecorder(stubs: [.init(status: 503, data: Data())])
        #expect(await clientError {
            try await makeClient(recorder: serverError).updateTimeZone(
                installationID: installationID, platform: .ios, timeZone: "Asia/Tokyo"
            )
        } == .server(status: 503))
    }

    @Test("Reading a registration back uses the notification key and carries no body or token")
    func pushRegistrationRequestShape() async throws {
        let recorder = HTTPRecorder(stubs: [.init(status: 200, data: Data(
            #"{"enabled":true,"environment":"production","revision":3,"schemaVersion":1}"#.utf8))])

        #expect(try await makeClient(recorder: recorder)
            .pushRegistration(installationID: installationID, platform: .watchos)
            == .enabled(revision: 3, environment: .production))

        let request = try #require(await recorder.recordedRequests().first)
        #expect(request.httpMethod == "GET")
        #expect(request.httpBody == nil)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "notification-secret")
        #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
        #expect(request.url?.absoluteString
            == "https://example.test/api/devices/\(installationID)/push?platform=watchos")
    }

    /// A server without the route answers 404 too, so only the server's own
    /// "no registration" may count as missing: treating the other as missing
    /// would make every healthy device register again on every foreground.
    @Test("Each registration answer keeps its own meaning", arguments: [
        (200, #"{"disabledReason":"apns_invalid_token","enabled":false,"environment":"production","revision":2,"schemaVersion":1}"#,
         .success(.disabled(revision: 2, reason: .apnsInvalidToken))),
        (200, #"{"enabled":false,"environment":"sandbox","revision":2,"schemaVersion":1}"#,
         .success(.disabled(revision: 2, reason: nil))),
        (200, #"{"disabledReason":"a_later_reason","enabled":false,"environment":"sandbox","revision":2,"schemaVersion":1}"#,
         .success(.disabled(revision: 2, reason: nil))),
        (404, #"{"error":{"code":"registration_not_found","message":"The device registration was not found."}}"#,
         .success(.missing)),
        (404, "", .failure(.notFound)),
        (404, #"{"error":{"message":"Not Found"}}"#, .failure(.notFound)),
        (401, "", .failure(.unauthorised)),
        (503, "", .failure(.server(status: 503))),
        (200, #"{"enabled":true,"environment":"production","revision":0,"schemaVersion":1}"#, .failure(.malformedResponse)),
        (200, #"{"enabled":true,"environment":"production","revision":1,"schemaVersion":2}"#, .failure(.malformedResponse)),
        (200, #"{"enabled":true,"environment":"staging","revision":1,"schemaVersion":1}"#, .failure(.malformedResponse))
    ] as [(Int, String, Result<PushServerRegistration<NotificationPushEnvironment>, WorkoutOutcomeClientError>)])
    func pushRegistrationAnswers(
        status: Int, body: String,
        expected: Result<PushServerRegistration<NotificationPushEnvironment>, WorkoutOutcomeClientError>
    ) async {
        let recorder = HTTPRecorder(stubs: [.init(status: status, data: Data(body.utf8))])
        let answer: Result<PushServerRegistration<NotificationPushEnvironment>, WorkoutOutcomeClientError>
        do {
            answer = .success(try await makeClient(recorder: recorder)
                .pushRegistration(installationID: installationID, platform: .ios))
        } catch let error as WorkoutOutcomeClientError {
            answer = .failure(error)
        } catch {
            Issue.record("Unexpected error: \(error)")
            return
        }
        #expect(answer == expected)
    }

    /// As for the answers above: any other 404 must not make the app forget
    /// the revision it holds.
    @Test("An upload the server has no registration for is told apart from any other 404")
    func registerPushNotFound() async throws {
        let recorder = HTTPRecorder(stubs: [
            .init(status: 404, data: Data(
                #"{"error":{"code":"registration_not_found","message":"The device registration was not found."}}"#.utf8)),
            .init(status: 404, data: Data()),
            .init(status: 404, data: Data(#"{"error":{"message":"Not Found"}}"#.utf8))
        ])
        let client = makeClient(recorder: recorder)
        let upload = {
            try await client.registerPush(
                installationID: installationID, platform: .ios, environment: .production,
                token: Data([1, 2]), expectedRevision: 5, appVersion: "0.1.0")
        }
        #expect(try await upload() == .notFound)
        for _ in 1...2 {
            await #expect(throws: WorkoutOutcomeClientError.notFound) { try await upload() }
        }
    }

    @Test("Preference replacement keeps the broader app-write boundary")
    func preferencesUseReadThenAppWriteKey() async throws {
        let current = NotificationPreferencesPayload(
            revision: 1,
            preferences: .defaults
        )
        let updated = NotificationPreferencesPayload(
            revision: 2,
            preferences: .defaults
        )
        let recorder = HTTPRecorder(stubs: [
            .init(status: 200, data: try APIJSONCoding.encode(current)),
            .init(status: 200, data: try APIJSONCoding.encode(updated))
        ])
        let client = makeClient(recorder: recorder)

        #expect(try await client.notificationPreferences() == current)
        #expect(try await client.replaceNotificationPreferences(
            .defaults,
            expectedRevision: 1
        ) == .updated(updated))

        let requests = await recorder.recordedRequests()
        #expect(requests[0].value(forHTTPHeaderField: "Authorization") == "read-secret")
        #expect(requests[1].value(forHTTPHeaderField: "Authorization") == "app-secret")
        #expect(requests[1].value(forHTTPHeaderField: "Authorization")
            != "notification-secret")
    }

    @Test("Scoped credentials never fall back and wrong-scope 401 is explicit")
    func missingAndWrongScopedKeys() async throws {
        let noWrites = WorkoutOutcomeClient(
            baseURL: baseURL,
            readKey: "read-secret",
            transport: .init(send: { _ in Issue.record("Network must not run"); throw StubFailure() })
        )
        #expect(await clientError {
            try await noWrites.markSeen(eventID: eventID)
        } == .notificationWriteNotConfigured)
        #expect(await clientError {
            try await noWrites.replaceNotificationPreferences(.defaults, expectedRevision: 1)
        } == .appWriteNotConfigured)

        let rejectsWrongScope = HTTPRecorder(stubs: [.init(status: 401, data: Data())])
        let wrong = WorkoutOutcomeClient(
            baseURL: baseURL,
            readKey: "app-secret",
            transport: transport(for: rejectsWrongScope)
        )
        #expect(await clientError {
            try await wrong.outcome(eventID: eventID)
        } == .unauthorised)
    }

    @Test("HTTPS origin, IDs, limits, and response bodies are bounded")
    func validatesOriginIdentifiersAndBounds() async throws {
        let never = WorkoutOutcomeHTTPTransport(send: { _ in
            Issue.record("Invalid input must not reach transport")
            throw StubFailure()
        })
        let insecure = WorkoutOutcomeClient(
            baseURL: URL(string: "http://example.test")!,
            readKey: "read-secret",
            transport: never
        )
        #expect(await clientError { try await insecure.unseenOutcomes() }
            == .invalidConfiguration)

        let valid = WorkoutOutcomeClient(
            baseURL: baseURL,
            readKey: "read-secret",
            notificationWriteKey: "notification-secret",
            transport: never
        )
        #expect(await clientError { try await valid.unseenOutcomes(limit: 51) }
            == .invalidRequest)
        #expect(await clientError { try await valid.outcome(eventID: "not-an-event") }
            == .invalidRequest)
        #expect(await clientError {
            try await valid.registerPush(
                installationID: installationID,
                platform: .ios,
                environment: .sandbox,
                token: Data(repeating: 1, count: 257),
                expectedRevision: nil,
                appVersion: "0.1.0"
            )
        } == .invalidRequest)

        let oversized = HTTPRecorder(stubs: [
            .init(
                status: 200,
                data: Data(repeating: 0, count: WorkoutOutcomeClient.maximumResponseBodyBytes + 1)
            )
        ])
        #expect(await clientError {
            try await makeClient(recorder: oversized).outcome(eventID: eventID)
        } == .payloadTooLarge)
    }

    @Test("Pending/unknown events and every HTTP error class map deterministically")
    func mapsResponses() async throws {
        let cases: [(Int, WorkoutOutcomeClientError)] = [
            (400, .invalidRequest),
            (401, .unauthorised),
            (403, .unauthorised),
            (404, .notFound),
            (413, .payloadTooLarge),
            (503, .server(status: 503))
        ]
        for (status, expected) in cases {
            let recorder = HTTPRecorder(stubs: [.init(status: status, data: Data())])
            #expect(await clientError {
                try await makeClient(recorder: recorder).outcome(eventID: eventID)
            } == expected)
        }
    }

    @Test("Conflict documents remain authoritative and tokens are never echoed")
    func decodesConflictDocuments() async throws {
        let preferences = NotificationPreferencesPayload(
            revision: 4,
            preferences: .defaults
        )
        let recorder = HTTPRecorder(stubs: [
            .init(status: 409, data: registrationData(revision: 8)),
            .init(status: 409, data: try APIJSONCoding.encode(preferences))
        ])
        let client = makeClient(recorder: recorder)

        let registrationResult = try await client.registerPush(
            installationID: installationID,
            platform: .ios,
            environment: .sandbox,
            token: Data([1, 2]),
            expectedRevision: 7,
            appVersion: "0.1.0"
        )
        guard case .conflict(let current) = registrationResult else {
            Issue.record("Expected registration conflict")
            return
        }
        #expect(current.revision == 8)
        let serialized = String(data: registrationData(revision: 8), encoding: .utf8)!
        #expect(!serialized.contains("token"))

        #expect(try await client.replaceNotificationPreferences(
            .defaults,
            expectedRevision: 3
        ) == .conflict(current: preferences))
    }

    @Test("RFC 3339 whole seconds decode and malformed contracts fail closed")
    func dateAndMalformedContractHandling() async throws {
        let milliseconds = String(
            data: try APIJSONCoding.encode(fixtureOutcome()),
            encoding: .utf8
        )!
        let wholeSeconds = milliseconds.replacingOccurrences(of: ".000Z", with: "Z")
        let malformedList = """
        {"schemaVersion":1,"outcomes":[],"unseenCount":0,"hasMore":false,"extra":true}
        """
        let recorder = HTTPRecorder(stubs: [
            .init(status: 200, data: Data(wholeSeconds.utf8)),
            .init(status: 200, data: Data(malformedList.utf8))
        ])
        let client = makeClient(recorder: recorder)

        #expect(try await client.outcome(eventID: eventID).finalizedAt
            == Date(timeIntervalSince1970: 1_000))
        #expect(await clientError { try await client.unseenOutcomes() }
            == .malformedResponse)
    }

    @Test("Transport and diagnostic text are secret-free")
    func errorsAndDescriptionsRedactSecrets() async throws {
        let recorder = HTTPRecorder(stubs: [.init(status: 503, data: Data())])
        let client = makeClient(recorder: recorder)
        _ = await clientError { try await client.outcome(eventID: eventID) }
        let request = try #require(await recorder.recordedRequests().first)
        let description = client.redactedDescription(for: request)

        #expect(description.contains("GET /api/outcomes/"))
        #expect(description.contains("<redacted>"))
        #expect(!description.contains("read-secret"))
        #expect(!String(describing: WorkoutOutcomeClientError.transport)
            .contains("notification-secret"))
    }

    private var installationID: String {
        "01234567-89ab-cdef-0123-456789abcdef"
    }

    private func makeClient(recorder: HTTPRecorder) -> WorkoutOutcomeClient {
        WorkoutOutcomeClient(
            baseURL: baseURL,
            readKey: "read-secret",
            notificationWriteKey: "notification-secret",
            appWriteKey: "app-secret",
            transport: transport(for: recorder)
        )
    }

    private func transport(for recorder: HTTPRecorder) -> WorkoutOutcomeHTTPTransport {
        .init(send: { request in try await recorder.send(request) })
    }

    private func fixtureOutcome(
        seenAt: Date? = nil,
        source: WorkoutOutcomeSource = .hevy,
        sourceWorkoutID: String = "hevy-1",
        workoutID: String? = "workout-1",
        workoutTitle: String = "Bench Press"
    ) -> WorkoutOutcomePayload {
        WorkoutOutcomePayload(
            id: eventID,
            source: source,
            sourceWorkoutID: sourceWorkoutID,
            workoutID: workoutID,
            workoutTitle: workoutTitle,
            occurredAt: Date(timeIntervalSince1970: 900),
            finalizedAt: Date(timeIntervalSince1970: 1_000),
            energyXP: .init(
                status: .neutralUnavailable,
                tier: nil,
                multiplierNumerator: 1,
                multiplierDenominator: 1
            ),
            totalXP: 100,
            totalLevelBefore: Skill.allCases.count,
            totalLevelAfter: Skill.allCases.count + 1,
            skillAwards: [
                .init(
                    skill: .chest,
                    xpAwarded: 100,
                    totalXPBefore: 0,
                    totalXPAfter: 100,
                    levelBefore: 1,
                    levelAfter: 2
                )
            ],
            reward: nil,
            presentation: .init(
                contentVersion: 1,
                category: .levelUp,
                categoryIdentifier: .levelUp,
                title: "LEVEL UP!",
                body: "Bench Press raised Chest to level 2.",
                iconToken: .skill(.chest),
                actionIdentifier: .viewLevels,
                actionTitle: "View levels",
                route: .workoutOutcome
            ),
            seenAt: seenAt
        )
    }

    private func listData(_ outcomes: [WorkoutOutcomePayload]) throws -> Data {
        let outcomeObjects = try outcomes.map {
            try JSONSerialization.jsonObject(with: APIJSONCoding.encode($0))
        }
        return try JSONSerialization.data(withJSONObject: [
            "schemaVersion": 1,
            "outcomes": outcomeObjects,
            "unseenCount": outcomes.count,
            "hasMore": false
        ], options: [.sortedKeys])
    }

    private func registrationData(revision: Int) -> Data {
        Data("""
        {"schemaVersion":1,"installationID":"\(installationID)","platform":"ios","environment":"sandbox","topic":"uk.co.ollie.ironroad","revision":\(revision),"enabled":true,"appVersion":"0.1.0"}
        """.utf8)
    }
}

private struct HTTPStub: Sendable {
    let status: Int
    let data: Data
    let responseURL: URL?

    init(status: Int, data: Data, responseURL: URL? = nil) {
        self.status = status
        self.data = data
        self.responseURL = responseURL
    }
}

private actor HTTPRecorder {
    private var stubs: [HTTPStub]
    private var requests: [URLRequest] = []

    init(stubs: [HTTPStub]) {
        self.stubs = stubs
    }

    func send(_ request: URLRequest) throws -> (Data, URLResponse) {
        requests.append(request)
        guard !stubs.isEmpty else { throw StubFailure() }
        let stub = stubs.removeFirst()
        let url = stub.responseURL ?? request.url!
        let response = HTTPURLResponse(
            url: url,
            statusCode: stub.status,
            httpVersion: "HTTP/2",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (stub.data, response)
    }

    func recordedRequests() -> [URLRequest] { requests }
}

private struct StubFailure: Error {}

private func clientError<T: Sendable>(
    _ operation: () async throws -> T
) async -> WorkoutOutcomeClientError? {
    do {
        _ = try await operation()
        Issue.record("Expected a client error")
        return nil
    } catch let error as WorkoutOutcomeClientError {
        return error
    } catch {
        Issue.record("Unexpected error: \(error)")
        return nil
    }
}
