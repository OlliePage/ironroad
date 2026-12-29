import Foundation
import IronroadCore
import Observation

/// Everybody who plays, with their levels. They are other people's, so the list
/// is kept only while the app is open. What is written down is the order the
/// names stood in, to say who has passed the player since they last looked.
@MainActor @Observable
final class FriendsStore {
    @MainActor struct Services {
        /// Nil while no server is connected.
        var client: () -> SkillsAPIClient?
        /// `ConnectionSettings.accountScope`: who is looking.
        var scope: () -> String
        var defaults: UserDefaults = .standard
    }

    @ObservationIgnored private let services: Services
    private var list: (scope: String, friends: FriendsPayload)?
    private var failure: (scope: String, problem: FriendsProblem)?
    /// The order when the player last opened the list, for as long as it is open now.
    private var before: (scope: String, order: FriendsOrder)?
    /// The requests made, and the latest one whose answer is here. An answer
    /// that comes after a later one's is out of date.
    @ObservationIgnored private var asked = 0
    @ObservationIgnored private var answered = 0

    init(_ services: Services) { self.services = services }

    /// Nil until they have been read, and for whoever signs in next.
    var friends: FriendsPresentation? { current.map(FriendsPresentation.init) }

    /// Why the newest read failed. The list from the last good one stays.
    var problem: FriendsProblem? { failure.flatMap { $0.scope == services.scope() ? $0.problem : nil } }

    private var current: FriendsPayload? { list.flatMap { $0.scope == services.scope() ? $0.friends : nil } }

    /// Who has gone past the player since they last opened the list.
    var passed: [String] {
        guard let before, before.scope == services.scope(), let friends else { return [] }
        return friends.order.passed(since: before.order)
    }

    /// The place the player lost in that time, and the one they have now.
    var fall: (place: Int, was: Int)? {
        guard let before, before.scope == services.scope(), let friends else { return nil }
        return friends.order.fall(since: before.order)
    }

    /// Called with the order that is on the page, and with nil once the list is
    /// no longer there.
    func shows(_ order: FriendsOrder?) {
        guard let order else { return before = nil }
        let scope = services.scope(), key = Self.orderKey(scope)
        if before?.scope != scope {
            let last = services.defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(FriendsOrder.self, from: $0) }
            before = (scope, last ?? order)
        }
        if let kept = try? JSONEncoder().encode(order) { services.defaults.set(kept, forKey: key) }
    }

    static func orderKey(_ scope: String) -> String { "ironroad.friends.order.\(scope)" }

    func refresh() async {
        let scope = services.scope(), number = next()
        let answer = await ask { try await $0.friends() }
        guard scope == services.scope(), number > answered else { return }
        switch answer {
        case .success(let friends):
            answered = number
            list = (scope, friends)
            failure = nil
        case .failure(let problem): failure = (scope, problem)
        }
    }

    /// Nil once everybody else sees it.
    func setName(_ typed: String) async -> FriendsProblem? {
        guard let name = FriendName.kept(typed) else { return .badName }
        let scope = services.scope(), number = next()
        switch await ask({ try await $0.setFriendName(name) }) {
        case .failure(let problem): return problem
        case .success(let kept):
            guard scope == services.scope() else { return nil }
            // A read that was sent before this would bring the old name back.
            answered = max(answered, number)
            if let current {
                list = (scope, FriendsPayload(name: kept.name, you: current.you, friends: current.friends))
            } else {
                await refresh()
            }
            return nil
        }
    }

    private func next() -> Int {
        asked += 1
        return asked
    }

    private func ask<Answer: Sendable>(
        _ request: @MainActor (SkillsAPIClient) async throws -> Answer
    ) async -> Result<Answer, FriendsProblem> {
        guard let client = services.client() else { return .failure(.serverBusy) }
        do {
            return .success(try await request(client))
        } catch SkillsAPIError.transport {
            return .failure(.noSignal)
        } catch let problem as FriendsProblem {
            return .failure(problem)
        } catch {
            return .failure(.serverBusy)
        }
    }
}
