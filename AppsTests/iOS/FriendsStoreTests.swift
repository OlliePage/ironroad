import Foundation
import IronroadCore
import Testing

@testable import Ironroad

/// The player's friends, between this phone and the server. The friends are made up.
@Suite("Friends on the phone")
@MainActor
struct FriendsStoreTests {
    nonisolated private static let link = "5e0c1f52-7a3b-4d86-9f21-b04c7d9e6a18"
    nonisolated private static func payload(_ names: String...) -> FriendsPayload {
        let levels = FriendLevels(levelsBySkill: [.chest: 20])
        return FriendsPayload(you: levels, friends: names.map { FriendPayload(linkID: link, name: $0, levels: levels) }, invitations: [])
    }

    @MainActor private final class Device {
        var scope = "one"
        var asked: [String] = []
        var bodies: [String] = []
        /// What the server says to each request in turn. Nil is no signal.
        var answers: [(status: Int, body: Data)?] = []
        /// Runs before an answer comes back.
        var meanwhile: (@MainActor () async -> Void)?

        func says(_ payload: FriendsPayload) throws { answers.append((200, try APIJSONCoding.encode(payload))) }
        func says(_ status: Int, _ code: String) { answers.append((status, Data(#"{"error":{"code":"\#(code)","message":"No."}}"#.utf8))) }

        func store() -> FriendsStore {
            let client = SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read", appWriteKey: "write", transport: { request in
                try await self.respond(to: request)
            })
            return FriendsStore(.init(client: { client }, scope: { self.scope }))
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

    @Test("Each thing a player can do is sent as the server expects, and shows the list that comes back")
    func requests() async throws {
        let device = Device(), store = device.store()
        #expect(store.friends == nil && !store.isOff)
        let code = try #require(FriendCode(typed: "k7qf-2mxd"))
        let steps: [(name: String, step: @MainActor () async -> FriendsStore.Problem?)] = [
            ("One", { await store.refresh() }),
            ("Two", { await store.invite(FriendInvitationRequest(requestID: "id", name: "Ro")) }),
            ("Three", { await store.cancelInvitation(requestID: "id") }),
            ("Four", { await store.accept(code, name: "Al") }),
            ("Five", { await store.rename(linkID: Self.link, to: "Rowan") }),
            ("Six", { await store.remove(linkID: Self.link) })
        ]
        for (name, step) in steps {
            try device.says(Self.payload(name))
            #expect(await step() == nil)
            #expect(store.friends?.rows.map(\.name).contains(name) == true, "\(name)")
        }
        #expect(device.asked == [
            "GET /friends read", "POST /friends/invitations write", "DELETE /friends/invitations/id write",
            "POST /friends/accept write", "PUT /friends/\(Self.link) write", "DELETE /friends/\(Self.link) write"
        ])
        #expect(device.bodies == ["", #"{"name":"Ro","requestID":"id"}"#, "", #"{"code":"K7QF2MXD","name":"Al"}"#, #"{"name":"Rowan"}"#, ""])
    }

    @Test("What the server will not do says why, and leaves the list as it was", arguments: [
        (404, "code_not_found", .refused(.codeCannotBeUsed)), (409, "own_code", .refused(.ownCode)),
        (409, "too_many_invitations", .refused(.tooManyInvitations)), (404, "friend_not_found", .refused(.notAFriend)),
        (400, "name_invalid", .refused(.invalid)), (503, "service_unavailable", .serverBusy), (401, "unauthorised", .serverBusy)
    ] as [(Int, String, FriendsStore.Problem)])
    func refused(status: Int, code: String, problem: FriendsStore.Problem) async throws {
        let device = Device(), store = device.store()
        try device.says(Self.payload("Ro"))
        await store.refresh()
        let before = store.friends
        device.says(status, code)
        #expect(await store.rename(linkID: Self.link, to: "Rowan") == problem)
        #expect(store.friends == before && before != nil && !store.isOff)
    }

    @Test("With no signal the list that was read stays, and nothing is lost")
    func noSignal() async throws {
        let device = Device(), store = device.store()
        try device.says(Self.payload("Ro"))
        await store.refresh()
        device.answers.append(nil)
        #expect(await store.refresh() == .noSignal)
        #expect(store.friends?.rows.count == 2)
    }

    @Test("A server with friends switched off, or from before them, leaves nothing to show", arguments: [(503, "friends_unavailable"), (404, "")])
    func off(status: Int, code: String) async throws {
        let device = Device(), store = device.store()
        try device.says(Self.payload("Ro"))
        await store.refresh()
        device.says(status, code)
        #expect(await store.refresh() == .refused(.off))
        #expect(store.isOff && store.friends == nil)
        try device.says(Self.payload("Ro"))
        await store.refresh()
        #expect(!store.isOff && store.friends != nil)
    }

    @Test("Whoever signs in next never sees them, not even from an answer that was on its way")
    func anotherPlayer() async throws {
        let device = Device(), store = device.store()
        try device.says(Self.payload("Ro"))
        await store.refresh()
        device.scope = "two"
        #expect(store.friends == nil && !store.isOff)
        device.scope = "one"
        try device.says(Self.payload("Ro"))
        device.meanwhile = { device.scope = "two" }
        await store.refresh()
        #expect(store.friends == nil)
    }

    @Test("A list read before a change and answered after it does not undo it")
    func lateAnswer() async throws {
        let device = Device(), store = device.store()
        try device.says(Self.payload("Ro"))
        try device.says(Self.payload())
        device.meanwhile = { #expect(await store.remove(linkID: Self.link) == nil) }
        await store.refresh()
        #expect(store.friends?.rows.map(\.name) == ["You"])
    }
}
