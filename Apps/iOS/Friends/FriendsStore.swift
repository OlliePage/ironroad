import Foundation
import IronroadCore
import Observation

/// The player's friends. They are other people's levels, so nothing of them is
/// kept on the phone: with no signal there is no list. It has no screen yet.
@MainActor @Observable
final class FriendsStore {
    @MainActor struct Services {
        /// Nil while no server is connected.
        var client: () -> SkillsAPIClient?
        /// `ConnectionSettings.accountScope`: whose friends these are.
        var scope: () -> String
    }

    enum Problem: Equatable {
        case noSignal, serverBusy, refused(FriendsRefusal)
    }

    private struct Answer { let scope: String, friends: FriendsPayload? }

    @ObservationIgnored private let services: Services
    private var answer: Answer?
    /// The requests made, and the latest one whose answer is here. An answer
    /// that comes after a later one's is out of date.
    @ObservationIgnored private var asked = 0
    @ObservationIgnored private var answered = 0

    init(_ services: Services) { self.services = services }

    /// Nil until they have been read, and for whoever signs in next.
    var friends: FriendsPresentation? { current?.friends.map(FriendsPresentation.init) }

    /// The server has friends switched off, so the app should not mention them.
    var isOff: Bool { current.map { $0.friends == nil } ?? false }

    private var current: Answer? { answer.flatMap { $0.scope == services.scope() ? $0 : nil } }

    @discardableResult func refresh() async -> Problem? { await ask { try await $0.friends() } }

    /// Keep the request until this gives back nil, so that pressing the button
    /// again after an answer that was lost makes no second code.
    func invite(_ invitation: FriendInvitationRequest) async -> Problem? { await ask { try await $0.inviteFriend(invitation) } }

    func cancelInvitation(requestID: String) async -> Problem? { await ask { try await $0.cancelFriendInvitation(requestID: requestID) } }

    func accept(_ code: FriendCode, name: String) async -> Problem? { await ask { try await $0.acceptFriend(code, name: name) } }

    func rename(linkID: String, to name: String) async -> Problem? { await ask { try await $0.renameFriend(linkID: linkID, to: name) } }

    /// Ends it for both.
    func remove(linkID: String) async -> Problem? { await ask { try await $0.removeFriend(linkID: linkID) } }

    private func ask(_ request: @MainActor (SkillsAPIClient) async throws -> FriendsPayload) async -> Problem? {
        guard let client = services.client() else { return .serverBusy }
        let scope = services.scope()
        asked += 1
        let number = asked
        func keep(_ friends: FriendsPayload?) {
            guard number > answered, scope == services.scope() else { return }
            answered = number
            answer = Answer(scope: scope, friends: friends)
        }
        do {
            keep(try await request(client))
            return nil
        } catch SkillsAPIError.transport {
            return .noSignal
        } catch let refusal as FriendsRefusal {
            if refusal == .off { keep(nil) }
            return .refused(refusal)
        } catch {
            return .serverBusy
        }
    }
}
