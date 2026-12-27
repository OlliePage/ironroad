import Combine
import Foundation
import IronroadCore
import SwiftUI

extension WatchOutingPermission {
    /// Nil while there is no telling: no connection yet, or a grant that cannot
    /// be read before the Watch's first unlock. A connection without a grant is
    /// something else, "not known", and both leave every kept outing alone.
    @MainActor
    static func current(_ settings: ConnectionSettings) -> Self? {
        let scope = ReadRequestIdentity.current(settings).scope
        guard scope != RecoveryEnergyScopeIdentity.unconfigured, settings.watchGrantCanBeRead else { return nil }
        let grant = settings.watchGrant
        return .init(scope: scope, readsOutings: grant?.readsOutings, changesOff: grant?.changes == .off,
                     isPossible: grant?.changes != .unavailable)
    }
}

/// The outings, joined to the rest of the app. Nothing here is waited for: a
/// page never stands still because an outing is on its way.
extension WatchWorkoutHub {
    /// Sends what is waiting as soon as the iPhone brings a key, a switch or
    /// another connection. The settings also announce much that is none of
    /// these, and a try each time could wear out the server's patience.
    func followOutings(_ settings: ConnectionSettings) -> AnyCancellable {
        outings.onNews = { [weak self] news in Task { await self?.outingsWereTaken(news) } }
        questions.answered = { [weak self] in await self?.questionAnswered(recordID: $0) }
        questions.settled = { [weak self] in self?.outingsTaken += 1 }
        return settings.objectWillChange
            // A new connection is announced before it is in place.
            .receive(on: DispatchQueue.main)
            .map { [weak settings] in settings.map { OutingSwitches($0) } }
            .prepend(OutingSwitches(settings))
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in self?.outingsMayGo() }
    }

    /// After each of the hub's rounds, and when a switch or the connection changes.
    func outingsMayGo() { Task { await outings.refresh() } }

    func outingsFollowActivity() {
        // Asked when its turn comes, so that two quick changes cannot end the wrong way round.
        Task { await outings.setActive(isActive) }
    }

    /// Only the newest result opens. The others wait in Results, as they do when
    /// several arrive together from the iPhone.
    private func outingsWereTaken(_ news: WatchOutingNews) async {
        // Not on screen: the app reads everything again when it next is.
        guard isActive else { return }
        // A settled visitor leaves his reward in the bag, and changes nothing else.
        guard let newest = news.newest else { return await reread([.bag]) }
        await reread([.history, .skills, .results])
        guard isActive else { return }
        outingsTaken += 1
        // Another account's is not found, and the app may have been closed while this was asked for.
        if let result = await results.find(newest.activityID), isActive { outingResult = result }
    }

    /// For the answer to "Same activity?" given on this Watch, once the server
    /// has taken it: a kept outing may have waited for it to settle the visitor.
    func questionAnswered(recordID: String) async { await outings.questionAnswered(recordID: recordID) }
}

/// Everything in the settings that decides whether an outing may go.
private struct OutingSwitches: Equatable {
    let permission: WatchOutingPermission?
    let key: String?

    @MainActor
    init(_ settings: ConnectionSettings) {
        permission = .current(settings)
        key = settings.watchWriteConfiguration?.key
    }
}

extension EnvironmentValues {
    /// `WatchWorkoutHub.outingsTaken`, for an entry that is open.
    @Entry var watchOutingsTaken = 0
}

/// Where the result of an outing just taken may open by itself: on the
/// launcher or History, and never over a page the player has gone to.
enum WatchOutingResultPlace {
    static func isFree(_ path: [WatchOutcomeDestination]) -> Bool { path.isEmpty || path == [.tab(.adventureLog)] }
}
