import Foundation
import IronroadCore
import Testing

@testable import Ironroad

/// Everybody who plays, between this phone and the server. All of them are made up.
@Suite("Everybody's levels on the phone")
@MainActor
struct FriendsStoreTests {
    nonisolated private static func payload(_ names: String..., own: String? = nil) -> FriendsPayload {
        let levels = FriendLevels(levelsBySkill: [.chest: 20])
        return FriendsPayload(name: own, suggestedName: own == nil ? "Sam" : nil, you: levels, friends: names.map { FriendPayload(name: $0, levels: levels) })
    }

    /// The player has a total of 100.
    nonisolated private static func totals(_ others: KeyValuePairs<String, Int>) -> FriendsPayload {
        FriendsPayload(name: "Alex", you: FriendLevels(totalLevel: 100, skills: []),
                       friends: others.map { FriendPayload(name: $0.key, levels: FriendLevels(totalLevel: $0.value, skills: [])) })
    }

    @MainActor private final class Device {
        var scope = "one"
        let defaults = UserDefaults(suiteName: "friends-\(UUID().uuidString)")!
        var asked: [String] = []
        var bodies: [String] = []
        /// What the server says to each request in turn. Nil is no signal.
        var answers: [(status: Int, body: Data)?] = []
        /// Runs before an answer comes back.
        var meanwhile: (@MainActor () async -> Void)?

        func says(_ payload: some Encodable) throws { answers.append((200, try APIJSONCoding.encode(payload))) }
        func says(_ status: Int, _ code: String) { answers.append((status, Data(#"{"error":{"code":"\#(code)","message":"No."}}"#.utf8))) }

        func store() -> FriendsStore {
            let client = SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read", appWriteKey: "write", transport: { request in
                try await self.respond(to: request)
            })
            return FriendsStore(.init(client: { client }, scope: { self.scope }, defaults: defaults))
        }

        private func respond(to request: URLRequest) async throws -> (Data, URLResponse) {
            asked.append("\(request.httpMethod ?? "GET") \(request.url!.path) \(request.value(forHTTPHeaderField: "Authorization") ?? "")")
            bodies.append(String(decoding: request.httpBody ?? Data(), as: UTF8.self))
            let answer = answers.removeFirst()
            let waiting = meanwhile
            meanwhile = nil
            await waiting?()
            guard let answer else { throw URLError(.notConnectedToInternet) }
            return (answer.body, HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: nil)!)
        }
    }

    @Test("The list is read, and a name that is kept shows at once without the list being asked for again")
    func requests() async throws {
        let device = Device(), store = device.store()
        #expect(store.friends == nil && store.problem == nil)
        try device.says(Self.payload("Ro"))
        await store.refresh()
        #expect(store.friends?.rows.map(\.name) == ["You", "Ro"])
        #expect(store.friends?.name == nil && store.friends?.suggestedName == "Sam")
        try device.says(FriendNamePayload(name: "Alex"))
        #expect(await store.setName(" Alex ") == nil)
        #expect(store.friends?.name == "Alex" && store.friends?.suggestedName == nil)
        #expect(store.friends?.rows.map(\.name) == ["Alex", "Ro"])
        #expect(device.asked == ["GET /friends read", "PUT /friends/name write"])
        #expect(device.bodies == ["", #"{"name":"Alex"}"#])
    }

    @Test("A name given before the list was ever read is there once it is, as in the welcome")
    func nameFirst() async throws {
        let device = Device(), store = device.store()
        try device.says(FriendNamePayload(name: "Alex"))
        try device.says(Self.payload("Ro", own: "Alex"))
        #expect(await store.setName("Alex") == nil)
        #expect(store.friends?.name == "Alex")
    }

    @Test("A rival is private, namesakes stay separate, and a late read cannot replace a saved setting")
    func rival() async throws {
        let device = Device(), store = device.store()
        let levels = FriendLevels(levelsBySkill: [.chest: 42])
        let career = RivalCareer(seed: 3, daysPerWeek: 1, weeklyXP: 1200, levels: levels.skills, difficulty: .normal)
        let start = RivalProfile(settings: RivalSettings(), weekStart: .now, trainingDays: [1, 1, 1, 1], meetingsThisWeek: 0)
        let request = RivalSettings(state: .active, name: "Kit", difficulty: .normal, weeklyLimit: 1)
        let saved = RivalProfile(settings: RivalSettings(revision: 1, state: .active, name: "Kit", difficulty: .normal, weeklyLimit: 1),
                                 weekStart: start.weekStart, trainingDays: start.trainingDays, meetingsThisWeek: 0, season: career.season)
        try device.says(Self.payload("Kit"))
        await store.refresh()
        try device.says(start)
        await store.refreshRival()
        #expect(store.friends?.rows.count == 2)
        try device.says(start)
        try device.says(saved)
        device.meanwhile = { #expect(await store.saveRival(request, account: "one")) }
        await store.refreshRival()
        #expect(store.friends?.rows.map(\.name) == ["Kit", "You", "Kit"])
        #expect(store.friends?.rows.first?.isRival == true)
        #expect(store.friends?.order.ahead == [])
        #expect(device.asked == ["GET /friends read", "GET /rival read", "GET /rival read", "PUT /rival write"])
        device.scope = "two"
        #expect(store.rival == nil)
        #expect(await store.saveRival(request, account: "one") == false)
        #expect(device.asked.count == 4)
    }

    @Test("Outfit sharing requires a confirmed write and a later name change preserves it")
    func outfitSharing() async throws {
        let device = Device(), store = device.store(), players = Self.payload("Kit")
        let outfit = FriendOutfit(worn: ["body": "leather_jerkin"])
        try device.says(FriendsPayload(name: nil, you: players.you, friends: players.friends, yourOutfit: outfit, sharingOutfit: false))
        await store.refresh()
        device.says(503, "service_unavailable")
        #expect(await store.shareOutfit(true, account: "one") == false)
        #expect(store.sharingOutfit == false)
        try device.says(FriendOutfitSharing(shared: true))
        #expect(await store.shareOutfit(true, account: "one"))
        #expect(device.asked.last == "PUT /friends/outfit write")
        try device.says(FriendNamePayload(name: "Sam"))
        #expect(await store.setName("Sam") == nil)
        #expect(store.sharingOutfit == true)
        #expect(store.friends?.rows.first?.equipped == ["leather_jerkin"])
    }

    @Test("What cannot be a name is not sent, and what the server refuses says why and changes nothing", arguments: [
        (400, "name_invalid", .badName), (503, "service_unavailable", .serverBusy), (401, "unauthorised", .serverBusy), (404, "", .serverBusy)
    ] as [(Int, String, FriendsProblem)])
    func refused(status: Int, code: String, problem: FriendsProblem) async throws {
        let device = Device(), store = device.store()
        try device.says(Self.payload("Ro"))
        await store.refresh()
        let before = store.friends
        for typed in ["  ", "alex@example.com", String(repeating: "x", count: 41)] { #expect(await store.setName(typed) == .badName) }
        #expect(device.asked.count == 1)
        device.says(status, code)
        #expect(await store.setName("Alex") == problem)
        #expect(store.friends == before && before != nil)
    }

    @Test("A read that fails says why and keeps the last list on the page, and the next good one takes the words away")
    func failedRead() async throws {
        let device = Device(), store = device.store()
        try device.says(Self.payload("Ro"))
        await store.refresh()
        device.answers.append(nil)
        await store.refresh()
        #expect(store.problem == .noSignal && store.friends?.rows.count == 2)
        device.says(503, "service_unavailable")
        await store.refresh()
        #expect(store.problem == .serverBusy && store.friends?.rows.count == 2)
        try device.says(Self.payload("Ro", "Kit"))
        await store.refresh()
        #expect(store.problem == nil && store.friends?.rows.count == 3)
    }

    @Test("Whoever passed the player is said the next time the list is opened, once, and to that player alone")
    func passed() async throws {
        let device = Device(), first = device.store()
        try device.says(Self.totals(["Morgan": 90, "Kit": 120]))
        await first.refresh()
        first.shows(first.friends?.order)
        #expect(first.passed == [], "There was no earlier list")

        // The app is started again, and has the newer list before it is opened.
        let store = device.store()
        try device.says(Self.totals(["Morgan": 110, "Kit": 120]))
        await store.refresh()
        #expect(store.passed == [])
        store.shows(store.friends?.order)
        #expect(store.passed == ["Morgan"])
        #expect(store.fall?.place == 3 && store.fall?.was == 2)
        // It stays while the list is open, and a newer read adds to it.
        try device.says(Self.totals(["Morgan": 111, "Kit": 120]))
        await store.refresh()
        store.shows(store.friends?.order)
        #expect(store.passed == ["Morgan"])

        store.shows(nil)
        #expect(store.passed == [])
        store.shows(store.friends?.order)
        #expect(store.passed == [] && store.fall == nil, "It was said the time before")

        store.shows(nil)
        device.scope = "two"
        try device.says(Self.totals(["Morgan": 110, "Kit": 90]))
        await store.refresh()
        store.shows(store.friends?.order)
        #expect(store.passed == [], "Another player's order was read")
    }

    @Test("Whoever signs in next never sees them, not even from an answer that was on its way")
    func anotherPlayer() async throws {
        let device = Device(), store = device.store()
        try device.says(Self.payload("Ro"))
        await store.refresh()
        device.answers.append(nil)
        await store.refresh()
        device.scope = "two"
        #expect(store.friends == nil && store.problem == nil)
        device.scope = "one"
        try device.says(Self.payload("Ro", "Kit"))
        device.meanwhile = { device.scope = "two" }
        await store.refresh()
        #expect(store.friends == nil)
        device.scope = "one"
        #expect(store.friends?.rows.count == 2)
    }

    @Test("A list asked for before a name was changed, and answered after it, does not bring the old one back")
    func lateAnswer() async throws {
        let device = Device(), store = device.store()
        try device.says(Self.payload("Ro", own: "Al"))
        await store.refresh()
        try device.says(Self.payload("Ro", own: "Al"))
        try device.says(FriendNamePayload(name: "Alex"))
        device.meanwhile = { #expect(await store.setName("Alex") == nil) }
        await store.refresh()
        #expect(store.friends?.name == "Alex")
    }
}
