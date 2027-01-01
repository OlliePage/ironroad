import Foundation
import IronroadCore
import Observation

extension Notification.Name {
    static let rivalGearChanged = Notification.Name("Ironroad.rivalGearChanged")
}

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
    private var privateRival: (scope: String, profile: RivalProfile)?
    private var rivalFailure: (scope: String, problem: FriendsProblem)?
    @ObservationIgnored private var rivalAnswered = 0
    private var list: (scope: String, friends: FriendsPayload)?
    private var failure: (scope: String, problem: FriendsProblem)?
    /// The order when the player last opened the list, for as long as it is open now.
    private var before: (scope: String, order: FriendsOrder)?
    /// Separate read generations. Even a failed newer read supersedes a
    /// previous response that may still contain another player's private gear.
    @ObservationIgnored private var asked = 0
    @ObservationIgnored private var listRequest = 0

    init(_ services: Services) { self.services = services }

    func clear() {
        listRequest = next()
        rivalAnswered = next()
        list = nil
        privateRival = nil
        before = nil
        failure = nil
        rivalFailure = nil
    }

    /// Nil until they have been read, and for whoever signs in next.
    var friends: FriendsPresentation? {
        guard let current else { return nil }
        guard let rival, let season = rival.season, rival.settings.state == .active || rival.settings.state == .paused
        else { return FriendsPresentation(current) }
        return FriendsPresentation(current, rival: (rival.settings.name, season.levels, season.equipped))
    }

    var scope: String { services.scope() }
    var sharingOutfit: Bool? { current?.sharingOutfit }
    var rival: RivalProfile? { privateRival.flatMap { $0.scope == scope ? $0.profile : nil } }
    var rivalProblem: FriendsProblem? { rivalFailure.flatMap { $0.scope == scope ? $0.problem : nil } }

    /// The public list works even if the private service cannot be reached.
    func refreshPage() async {
        async let profile: Void = refreshRival()
        await refresh()
        await profile
    }

    func refreshRival() async {
        let account = scope, number = next()
        rivalAnswered = number
        let result = await ask { try await $0.rivalProfile() }
        guard account == scope, number == rivalAnswered else { return }
        switch result {
        case .success(let profile):
            guard profile.settings.revision >= rival?.settings.revision ?? 0 else { return }
            accept(profile, account: account)
            rivalFailure = nil
        case .failure(let problem):
            privateRival = nil
            rivalFailure = (account, problem)
        }
    }

    private func accept(_ profile: RivalProfile, account: String) {
        let previous = rival?.wager
        privateRival = (account, profile)
        if previous?.locked != profile.wager?.locked || previous?.last != profile.wager?.last {
            NotificationCenter.default.post(name: .rivalGearChanged, object: nil)
        }
    }

    func saveRival(_ settings: RivalSettings, account: String) async -> Bool {
        guard scope == account, rival?.settings.revision == settings.revision else { return false }
        return await changeRival(account: account) { try await $0.saveRival(settings) }
    }

    func wagerRival(_ stake: RivalWagerRequest, account: String) async -> Bool {
        guard scope == account, let rival, rival.settings.revision == stake.revision,
              rival.season?.number == stake.season, rival.wager?.locked == nil else { return false }
        let saved = await changeRival(account: account) { try await $0.wagerRival(stake) }
        if scope == account { await refresh() }
        return saved
    }

    private func changeRival(account: String, request: @MainActor (SkillsAPIClient) async throws -> RivalProfile) async -> Bool {
        let result = await ask(request)
        guard scope == account else { return false }
        switch result {
        case .success(let kept):
            guard kept.settings.revision >= rival?.settings.revision ?? 0 else { return false }
            rivalAnswered = next()
            accept(kept, account: account)
            rivalFailure = nil
            return true
        case .failure:
            // Another device may have saved a new revision while the form was open.
            await refreshRival()
            return false
        }
    }

    func shareOutfit(_ shared: Bool, account: String) async -> Bool {
        guard scope == account, sharingOutfit != nil else { return false }
        let result = await ask { try await $0.shareOutfit(shared) }
        guard scope == account, let current, case .success(let kept) = result else { return false }
        listRequest = next()
        list = (account, FriendsPayload(name: current.name, suggestedName: current.suggestedName, you: current.you,
                                       friends: current.friends, yourOutfit: current.yourOutfit, sharingOutfit: kept.shared))
        return kept.shared == shared
    }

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
        listRequest = number
        let answer = await ask { try await $0.friends() }
        guard scope == services.scope(), number == listRequest else { return }
        switch answer {
        case .success(let friends):
            list = (scope, friends)
            failure = nil
        case .failure(let problem):
            failure = (scope, problem)
            if let current {
                let people = current.friends.map { FriendPayload(name: $0.name, levels: $0.levels) }
                list = (scope, FriendsPayload(name: current.name, suggestedName: current.suggestedName,
                                              you: current.you, friends: people, sharingOutfit: current.sharingOutfit))
            }
        }
    }

    /// Nil once everybody else sees it.
    func setName(_ typed: String) async -> FriendsProblem? {
        guard let name = FriendName.kept(typed) else { return .badName }
        let scope = services.scope()
        switch await ask({ try await $0.setFriendName(name) }) {
        case .failure(let problem): return problem
        case .success(let kept):
            guard scope == services.scope() else { return nil }
            // A read that was sent before this would bring the old name back.
            listRequest = next()
            if let current {
                list = (scope, FriendsPayload(name: kept.name, you: current.you, friends: current.friends,
                                             yourOutfit: current.yourOutfit, sharingOutfit: current.sharingOutfit))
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
