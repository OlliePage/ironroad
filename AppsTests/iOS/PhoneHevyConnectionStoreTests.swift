import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("A player's own Hevy on the phone", .serialized)
@MainActor
struct PhoneHevyConnectionStoreTests {
    /// Answers as the server does, and keeps what it was sent.
    private actor Wire {
        private(set) var requests: [URLRequest] = []
        private var answers: [(Int, Data)]
        init(_ answers: [(Int, Data)]) { self.answers = answers }
        func answer(_ request: URLRequest) throws -> (Data, URLResponse) {
            requests.append(request)
            guard !answers.isEmpty, let url = request.url else { throw URLError(.notConnectedToInternet) }
            let (status, body) = answers.removeFirst()
            guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else { throw URLError(.badURL) }
            return (body, response)
        }
    }

    private static let key = "pretend-hevy-key-0001"
    private static let day = Date(timeIntervalSince1970: 1_798_804_800)

    private let settings: ConnectionSettings = {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://hevy-test.invalid"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        return settings
    }()

    private func store(_ wire: Wire) -> PhoneHevyConnectionStore {
        PhoneHevyConnectionStore(settings: settings, clientProvider: {
            SkillsAPIClient(baseURL: URL(string: "https://hevy-test.invalid")!, readKey: "read", appWriteKey: "write",
                            transport: { try await wire.answer($0) })
        })
    }

    private func says(_ state: HevyConnectionPayload.State, newest: HevyConnectionPayload.Newest? = nil) throws -> (Int, Data) {
        (200, try APIJSONCoding.encode(HevyConnectionPayload(state: state, connectedAt: Self.day, newest: newest)))
    }

    private func refuses(_ status: Int, _ refusal: HevyConnectionRefusal) -> (Int, Data) {
        (status, Data(#"{"error":{"code":"\#(refusal.rawValue)","message":"Not for showing."}}"#.utf8))
    }

    @Test("There is a box for a key only where the server takes one, and never for the owner")
    func whoIsAsked() async throws {
        let wire = Wire([try says(.server), refuses(503, .notTaken), (404, Data()), try says(.notConnected), try says(.refused)])
        let hevy = store(wire)
        #expect(hevy.state == nil, "nothing is claimed before the server has said")
        for expected in [nil, nil, nil, HevyConnectionPayload.State.notConnected, .refused] {
            await hevy.refresh()
            #expect(hevy.state == expected)
        }
        await hevy.refresh()
        #expect(hevy.state == .refused, "a page opened with no signal keeps what it knew")
    }

    @Test("The welcome asks again about a Hevy that did not answer, or its page would be passed over, and no more once it knows")
    func welcomeAsksAgain() async throws {
        let wire = Wire([try says(.notConnected)]), hevy = store(wire), mass = MassModelFixture()
        defer { mass.close() }
        let friends = FriendsStore(.init(client: { nil }, scope: { "new" }))
        for _ in 0..<2 { await FirstRunServices.askAgain(hevy: hevy, bodyMass: mass.model, friends: friends) }
        #expect(hevy.state == .notConnected)
        #expect(await wire.requests.count == 1)
    }

    @Test("A key is sent once, with the player's own keys, and the newest workout comes back")
    func connects() async throws {
        let newest = HevyConnectionPayload.Newest(title: "Full Body", endedAt: Self.day)
        let wire = Wire([try says(.connected, newest: newest)]), hevy = store(wire)
        #expect(await hevy.connect(key: Self.key) == .connected(.init(state: .connected, connectedAt: Self.day, newest: newest)))
        #expect(hevy.state == .connected && hevy.problem == nil && !hevy.isBusy)
        let sent = try #require(await wire.requests.first)
        #expect(sent.httpMethod == "PUT" && sent.url?.path == "/hevy/connection")
        #expect(sent.value(forHTTPHeaderField: "Authorization") == "write")
        #expect(sent.url?.absoluteString.contains(Self.key) == false)
        let body = try JSONDecoder().decode(HevyConnectionRequest.self, from: try #require(sent.httpBody))
        #expect(body.key == Self.key && !"\(body)".contains(Self.key))
        let shown = FirstRunHevyConnection(newest: newest, now: Self.day)
        #expect(shown == .init(title: "Full Body", whenDone: "Today"))
        #expect(FirstRunHevyConnection(newest: nil).title == HevyConnectionCopy.nothingYet)
    }

    @Test("What went wrong is said in the app's own words", arguments: [
        (422, HevyConnectionRefusal.refusedByHevy, nil as String?), (400, .notAKey, nil),
        (503, .hevyNotAnswering, HevyConnectionCopy.notAnswering), (409, .inUse, HevyConnectionCopy.inUse),
        (429, .tooMany, HevyConnectionCopy.tooMany),
    ])
    func refusals(status: Int, refusal: HevyConnectionRefusal, words: String?) async throws {
        let hevy = store(Wire([try says(.connected), refuses(status, refusal)]))
        await hevy.refresh()
        let expected: PhoneHevyConnectionStore.Outcome = words.map { .failed($0) } ?? .refused
        #expect(await hevy.connect(key: Self.key) == expected)
        #expect(hevy.problem == (words ?? HevyConnectionCopy.keyRefused))
        #expect(hevy.state == .connected, "a key that already works is still there")
    }

    @Test("A key can be taken back, and another player on this phone starts with nothing known")
    func removes() async throws {
        let wire = Wire([try says(.connected), try says(.notConnected), try says(.connected)]), hevy = store(wire)
        await hevy.refresh()
        hevy.asksToRemove = true
        await hevy.remove()
        #expect(hevy.state == .notConnected && !hevy.asksToRemove)
        #expect(await wire.requests.last?.httpMethod == "DELETE")
        await hevy.refresh()
        #expect(hevy.state == .connected)
        settings.readKey = "somebody-else"
        await hevy.refresh()
        #expect(hevy.state == nil)
    }
}
