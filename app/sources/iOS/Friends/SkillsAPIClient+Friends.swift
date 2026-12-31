import Foundation
import IronroadCore

/// Either may be sent again after an answer that was lost.
extension SkillsAPIClient {
    func friends() async throws -> FriendsPayload { try await friends(readRequest(path: ["friends"])) }

    func shareOutfit(_ shared: Bool) async throws -> FriendOutfitSharing {
        try await friends(writeRequest(path: ["friends", "outfit"], method: "PUT", body: FriendOutfitSharing(shared: shared)))
    }

    /// The name as the server kept it.
    func setFriendName(_ name: String) async throws -> FriendNamePayload {
        try await friends(writeRequest(path: ["friends", "name"], method: "PUT", body: FriendNamePayload(name: name)))
    }

    private func friends<Answer: Decodable>(_ request: URLRequest) async throws -> Answer {
        let (status, data) = try await send(request)
        switch status {
        case 200:
            do { return try APIJSONCoding.decode(Answer.self, from: data) } catch { throw SkillsAPIError.malformedResponse }
        case 400, 413: throw FriendsProblem.badName
        case 401, 403: throw SkillsAPIError.unauthorised
        default: throw SkillsAPIError.server(status: status)
        }
    }
}
