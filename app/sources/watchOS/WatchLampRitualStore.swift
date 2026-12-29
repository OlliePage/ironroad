import Combine
import Foundation
import IronroadCore
import SwiftUI

/// The Watch's outstanding lamp rubs, one per account. A rub is saved before
/// sending and cleared only when the player has read what the server gave for
/// it, the server refuses it, or the first send proves it never got that far.
/// So a restart, a lost reply or a reward nobody saw leaves Check result and
/// never a second, different spend. Another account's record is never read,
/// replaced or deleted.
///
/// It is kept as the iPhone used to be sent it, so a rub that was waiting when
/// the Watch began to send its own is finished under the ID it already has.
@MainActor
final class WatchLampRitualStore: ObservableObject {
    enum Status: Equatable {
        case idle, sending, confirmed(LampSpendResponse), refused, pending
        /// A first send that changed nothing, and why, so the Watch can say what to do about it.
        case notSent(WatchNotSent)
    }
    typealias Send = @MainActor (LampSpendRequest) async -> WatchActionResult<LampSpendResponse, LampSpendRefusal>

    @Published private(set) var status: Status = .idle { didSet { outcomeIsRead = false } }
    /// The player has had what came of the last rub in front of them. An answer can
    /// come after the page was left, and then only the next visit can show it.
    @Published private var outcomeIsRead = false
    /// Why the last Check result changed nothing. The rub itself is still
    /// unknown: this says nothing about the time it was first sent.
    @Published private(set) var checkStopped: WatchNotSent?
    /// When this account's latest rub settled, whichever way it went. Levels and
    /// stock read before then may be from before the rub.
    private(set) var settledAt: Date?
    @Published private var saved: [String: LampRelayRequest]
    private var inFlight: Set<String> = []
    private var checking: Set<String> = []
    private var statusScope: String
    private let settings: ConnectionSettings
    private let defaults: UserDefaults
    private let now: () -> Date
    private let send: Send
    private var observation: AnyCancellable?
    private static let key = PlayerTraces.waitingRubs

    private var currentScope: String { ReadRequestIdentity.current(settings).scope }

    /// The current account's rub that waits for an answer, if any.
    var outstanding: LampRelayRequest? { isAnswered ? nil : saved[currentScope] }

    /// The rub has its reward. It stays saved until that has been read: after a
    /// restart Check result asks again, and the server repeats what it gave.
    private var isAnswered: Bool {
        if case .confirmed = status { return statusScope == currentScope }
        return false
    }

    struct Rub: Equatable {
        let grade: LampGrade, skill: Skill

        init(grade: LampGrade, skill: Skill) { self.grade = grade; self.skill = skill }

        init?(itemID: String, skill: Skill) {
            guard let grade = LampGrade(itemID: ItemID(rawValue: itemID)) else { return nil }
            self.init(grade: grade, skill: skill)
        }
    }

    /// The rub the page is about: one being sent, waiting for Check result, just
    /// rewarded or come to nothing. The page can be opened for another lamp in the meantime.
    var rubOnShow: Rub? {
        switch status {
        case .sending, .pending: outstanding.flatMap { Rub(itemID: $0.itemID, skill: $0.skill) }
        case .confirmed(let response): Rub(itemID: response.itemID, skill: response.skill)
        case .notSent, .refused: failed
        case .idle: nil
        }
    }
    private var failed: Rub?

    /// The rub the player has not heard the end of: on its way, waiting for Check
    /// result, or over without its outcome having been read. Inventory leads back to it.
    var unread: Rub? { outcomeIsRead ? nil : rubOnShow }

    /// Check result is asking about the waiting rub, as opposed to a new rub being sent.
    var isChecking: Bool { status == .sending && checking.contains(currentScope) }

    init(settings: ConnectionSettings, defaults: UserDefaults = .standard, send: @escaping Send,
         now: @escaping () -> Date = Date.init) {
        self.settings = settings
        self.defaults = defaults
        self.now = now
        self.send = send
        saved = Self.kept(in: defaults).compactMapValues { try? JSONDecoder().decode(LampRelayRequest.self, from: $0) }
        statusScope = ReadRequestIdentity.current(settings).scope
        status = saved[statusScope] == nil ? .idle : .pending
        observation = settings.$configurationVersion
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in Task { @MainActor in self?.refresh() } }
    }

    /// Re-reads the current account. Called on every action and whenever the
    /// connection changes, so a switch never shows another account's rub.
    func refresh() {
        // A clock put back would have the page wait until the old time comes round again.
        if let settled = settledAt { settledAt = min(settled, now()) }
        let scope = currentScope
        guard scope != statusScope else { return }
        statusScope = scope
        checkStopped = nil
        settledAt = nil
        status = restingStatus(scope)
    }

    private func restingStatus(_ scope: String) -> Status {
        inFlight.contains(scope) ? .sending : (saved[scope] == nil ? .idle : .pending)
    }

    func rub(grade: LampGrade, skill: Skill) async {
        refresh()
        guard status != .sending else { return }
        guard outstanding == nil else { status = .pending; return }
        let request = LampRelayRequest(operationID: UUID().uuidString.lowercased(),
                                       readScope: currentScope,
                                       itemID: grade.itemID.rawValue, skill: skill, quantity: 1)
        save(request, scope: request.readScope)
        await deliver(request, isRetry: false)
    }

    func checkResult() async {
        refresh()
        guard let request = outstanding, status != .sending else { return }
        await deliver(request, isRetry: true)
    }

    /// The page has had this outcome in front of the player. What has no outcome
    /// yet is never over because somebody looked at it.
    func outcomeWasRead() {
        refresh()
        switch status {
        case .confirmed, .notSent, .refused:
            if isAnswered { save(nil, scope: statusScope) }
            outcomeIsRead = true
        case .idle, .sending, .pending: break
        }
    }

    /// The store outlives the page. One opened again starts on choosing, unless
    /// something has come of the last rub that nobody has read.
    func pageOpened() {
        refresh()
        if outcomeIsRead { status = .idle }
    }

    /// After the result has been shown, the screen returns to choosing.
    func acknowledge() {
        refresh()
        guard outstanding == nil, status != .sending else { return }
        if isAnswered { save(nil, scope: statusScope) }
        status = .idle
    }

    /// Dismisses a failure that proved nothing was spent (never sent, or
    /// refused). A pending rub stays until Check result settles it.
    func acknowledgeFailure() {
        refresh()
        guard outstanding == nil else { return }
        switch status {
        case .notSent, .refused: status = .idle
        default: break
        }
    }

    private func deliver(_ request: LampRelayRequest, isRetry: Bool) async {
        let scope = request.readScope
        inFlight.insert(scope)
        if isRetry { checking.insert(scope) }
        checkStopped = nil
        status = .sending
        let answer = await send(request.spend)
        // An answer that comes under another account settles nothing: the rub
        // waits for its own, and Check result asks again.
        guard currentScope == scope else { finish(.pending, scope: scope); return }
        switch answer {
        case .done(let response) where response.requestID == request.serverRequestID:
            finish(.confirmed(response), scope: scope)
        case .done, .unanswered, .superseded:
            finish(.pending, scope: scope)
        case .refused:
            save(nil, scope: scope)
            finish(.refused, scope: scope, failed: request)
        case .notSent(let reason):
            // A retry may follow a first send that did reach the server, so only a first send is proven unspent.
            if isRetry {
                finish(.pending, scope: scope)
                checkStopped = reason
            } else {
                save(nil, scope: scope)
                finish(.notSent(reason), scope: scope, failed: request)
            }
        }
    }

    /// Ends this account's send. The screen changes only if it is still on that
    /// account; otherwise it is re-read, so another account's send in flight keeps showing.
    private func finish(_ outcome: Status, scope: String, failed request: LampRelayRequest? = nil) {
        inFlight.remove(scope)
        checking.remove(scope)
        if currentScope == scope {
            statusScope = scope
            settledAt = now()
            failed = request.flatMap { Rub(itemID: $0.itemID, skill: $0.skill) }
            status = outcome
        } else {
            refresh()
        }
    }

    private func save(_ request: LampRelayRequest?, scope: String) {
        saved[scope] = request
        // Read again, or a player whose rub was cleared off this Watch would have it written back.
        var all = Self.kept(in: defaults)
        all[scope] = request.flatMap { try? JSONEncoder().encode($0) }
        if let data = try? JSONEncoder().encode(all) {
            defaults.set(data, forKey: Self.key)
        }
    }

    /// Bytes per account, as they were written, so an unreadable entry is preserved rather than dropped.
    private static func kept(in defaults: UserDefaults) -> [String: Data] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([String: Data].self, from: $0) } ?? [:]
    }
}

extension LampRelayRequest {
    /// What the server is asked. The ID is the rub's own, however often it goes.
    var spend: LampSpendRequest { .init(requestID: serverRequestID, itemID: itemID, skill: skill, quantity: quantity) }
}
