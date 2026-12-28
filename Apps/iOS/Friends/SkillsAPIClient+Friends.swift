import Foundation
import IronroadCore

/// Why the server would not do something about the player's friends.
enum FriendsRefusal: Error, Equatable, Sendable {
    /// The server has friends switched off, or is older than they are.
    case off
    /// It was never a code, or it has been used, cancelled or left too long. It does not say which.
    case codeCannotBeUsed
    case ownCode
    case tooManyInvitations
    /// The friend ended it first.
    case notAFriend
    /// What was sent, which the app checks before it sends anything.
    case invalid
}

/// Every one of these gives back the whole list as it then is, and may be sent
/// again after an answer that was lost.
extension SkillsAPIClient {
    func friends() async throws -> FriendsPayload { try await friends(readRequest(path: ["friends"])) }

    func inviteFriend(_ invitation: FriendInvitationRequest) async throws -> FriendsPayload {
        try await friends(writeRequest(path: ["friends", "invitations"], method: "POST", body: invitation))
    }

    func cancelFriendInvitation(requestID: String) async throws -> FriendsPayload {
        try await friends(writeRequest(path: ["friends", "invitations", requestID], method: "DELETE", body: nil as FriendInvitationRequest?))
    }

    func acceptFriend(_ code: FriendCode, name: String) async throws -> FriendsPayload {
        try await friends(writeRequest(path: ["friends", "accept"], method: "POST", body: FriendAcceptRequest(code: code.text, name: name)))
    }

    func renameFriend(linkID: String, to name: String) async throws -> FriendsPayload {
        try await friends(writeRequest(path: ["friends", linkID], method: "PUT", body: FriendRenameRequest(name: name)))
    }

    func removeFriend(linkID: String) async throws -> FriendsPayload {
        try await friends(writeRequest(path: ["friends", linkID], method: "DELETE", body: nil as FriendRenameRequest?))
    }

    private func friends(_ request: URLRequest) async throws -> FriendsPayload {
        let (status, data) = try await send(request)
        guard status == 200 else { throw Self.friendsFailure(status, data) }
        do { return try APIJSONCoding.decode(FriendsPayload.self, from: data) } catch { throw SkillsAPIError.malformedResponse }
    }

    private static func friendsFailure(_ status: Int, _ data: Data) -> any Error {
        struct Envelope: Decodable { struct Failure: Decodable { let code: String }; let error: Failure }
        return switch (status, (try? JSONDecoder().decode(Envelope.self, from: data))?.error.code) {
        case (404, "code_not_found"): FriendsRefusal.codeCannotBeUsed
        case (404, "friend_not_found"): FriendsRefusal.notAFriend
        case (404, _), (503, "friends_unavailable"): FriendsRefusal.off
        case (409, "own_code"): FriendsRefusal.ownCode
        case (409, "too_many_invitations"): FriendsRefusal.tooManyInvitations
        case (400, _), (409, _), (413, _): FriendsRefusal.invalid
        case (401, _), (403, _): SkillsAPIError.unauthorised
        default: SkillsAPIError.server(status: status)
        }
    }
}
