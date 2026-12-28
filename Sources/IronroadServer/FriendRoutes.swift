import Foundation
import Hummingbird
import IronroadCore
import Logging

/// An answer to give instead of the player's friends.
private struct Refused: Error { let response: Response }

extension WebhookRouter {
    /// One name, or one code and one name. A name is 40 characters at most.
    static let maximumFriendBodyBytes = 1_024

    /// Friends (`docs/superpowers/plans/2026-12-22-next-features/friends.md`).
    /// Every route answers with the whole of `GET /friends`. They are shut to a
    /// Watch, and answer 503 `friends_unavailable` while `IRONROAD_FRIENDS` is off.
    ///
    /// No name, no code and no two players' ids together may ever reach the log.
    static func registerFriendRoutes(
        on players: PlayerRoutes, store: (any FriendStore)?, enabled: Bool, now: @escaping @Sendable () -> Date, logger: Logger
    ) {
        @Sendable func answer(_ caller: Caller, _ what: String, after change: (any FriendStore) async throws -> Void = { _ in }) async -> Response {
            guard enabled else {
                return apiError(.serviceUnavailable, code: "friends_unavailable", message: "Friends are not switched on.")
            }
            let fault = apiError(.serviceUnavailable, code: "service_unavailable", message: "Friends are temporarily unavailable.")
            guard let store else { return fault }
            do {
                try await change(store)
                return try await apiJSONResponse(.ok, store.friends(at: now(), for: caller.user))
            } catch let refused as Refused {
                return refused.response
            } catch {
                logger.error("Friends: could not \(what)", metadata: ["error": .string(String(describing: error))])
                return fault
            }
        }
        @Sendable func refuse(_ status: HTTPResponse.Status, _ code: String, _ message: String) -> Refused {
            Refused(response: apiError(status, code: code, message: message))
        }
        @Sendable func body<Value: Decodable & Sendable>(_ type: Value.Type, _ keys: Set<String>, of request: Request) async throws -> Value {
            guard let buffer = try? await request.body.collect(upTo: maximumFriendBodyBytes) else {
                throw refuse(.contentTooLarge, "payload_too_large", "The request is too large.")
            }
            guard let sent = try? decodeExactJSON(type, from: Data(buffer.readableBytesView), keys: keys) else {
                throw refuse(.badRequest, "invalid_request", "The request is not valid.")
            }
            return sent
        }
        @Sendable func name(_ sent: String) throws -> String {
            guard let name = FriendName.kept(sent) else {
                throw refuse(.badRequest, "name_invalid", "A name is 1 to 40 characters on one line.")
            }
            return name
        }
        /// Both kinds of id are made as lower-case UUIDs.
        @Sendable func id(_ sent: String?) throws -> String {
            guard let sent, UUID(uuidString: sent)?.uuidString.lowercased() == sent else {
                throw refuse(.badRequest, "invalid_request", "The request is not valid.")
            }
            return sent
        }

        players.get("/friends", .read) { _, _, caller -> Response in await answer(caller, "read them") }

        players.post("/friends/invitations", .appWrite) { request, _, caller -> Response in
            await answer(caller, "invite one") { store in
                let sent = try await body(FriendInvitationRequest.self, FriendInvitationRequest.keys, of: request)
                switch try await store.invite(requestID: id(sent.requestID), name: name(sent.name), at: now(), for: caller.user) {
                case .made: return
                case .nameChanged: throw refuse(.conflict, "invitation_changed", "That invitation was made with another name.")
                case .tooMany: throw refuse(.conflict, "too_many_invitations", "You have as many invitations out as you can.")
                }
            }
        }

        players.delete("/friends/invitations/:requestID", .appWrite) { _, context, caller -> Response in
            await answer(caller, "cancel an invitation") { store in
                try await store.cancelInvitation(requestID: id(context.parameters.get("requestID")), at: now(), for: caller.user)
            }
        }

        players.post("/friends/accept", .appWrite) { request, _, caller -> Response in
            await answer(caller, "accept an invitation") { store in
                let sent = try await body(FriendAcceptRequest.self, FriendAcceptRequest.keys, of: request)
                let name = try name(sent.name)
                // One answer for every code that cannot be used, so that it
                // tells nobody which it was.
                guard let code = FriendCode(typed: sent.code),
                      case let accepted = try await store.accept(code, name: name, at: now(), for: caller.user), accepted != .unknown else {
                    throw refuse(.notFound, "code_not_found", "That code cannot be used.")
                }
                guard accepted == .friends else { throw refuse(.conflict, "own_code", "That is your own code.") }
            }
        }

        players.put("/friends/:linkID", .appWrite) { request, context, caller -> Response in
            await answer(caller, "rename one") { store in
                let linkID = try id(context.parameters.get("linkID"))
                let sent = try await body(FriendRenameRequest.self, FriendRenameRequest.keys, of: request)
                guard try await store.rename(linkID: linkID, to: name(sent.name), at: now(), for: caller.user) else {
                    throw refuse(.notFound, "friend_not_found", "You have no such friend.")
                }
            }
        }

        players.delete("/friends/:linkID", .appWrite) { _, context, caller -> Response in
            await answer(caller, "remove one") { store in
                try await store.remove(linkID: id(context.parameters.get("linkID")), at: now(), for: caller.user)
            }
        }
    }
}
