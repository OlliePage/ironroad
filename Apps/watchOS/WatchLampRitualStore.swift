import Foundation
import IronroadCore
import SwiftUI

/// The Watch's one outstanding lamp rub. It is saved before sending and
/// cleared only when the iPhone confirms it, refuses it, or proves it never
/// reached the server, so a restart or a lost reply leaves Check result and
/// never a second, different spend.
@MainActor
final class WatchLampRitualStore: ObservableObject {
    enum Status: Equatable { case idle, sending, confirmed(LampSpendResponse), refused, phoneAway, pending, busy }
    typealias Send = @MainActor (LampRelayRequest) async throws -> LampRelayReply

    @Published private(set) var status: Status = .idle
    @Published private(set) var outstanding: LampRelayRequest?
    private let settings: ConnectionSettings
    private let defaults: UserDefaults
    private let send: Send
    private static let key = "ironroad.lampRelay.outstanding.v1"

    init(settings: ConnectionSettings, defaults: UserDefaults = .standard, send: Send? = nil) {
        self.settings = settings
        self.defaults = defaults
        self.send = send ?? { [weak settings] request in
            guard let settings else { throw LampRelayTransportError.phoneUnavailable }
            return try await settings.relayLampSpend(request)
        }
        if let data = defaults.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(LampRelayRequest.self, from: data),
           saved.readScope == ReadRequestIdentity.current(settings).scope {
            outstanding = saved
            status = .pending
        }
    }

    func rub(grade: LampGrade, skill: Skill) async {
        guard outstanding == nil else { status = .pending; return }
        guard status != .sending else { return }
        let request = LampRelayRequest(operationID: UUID().uuidString.lowercased(),
                                       readScope: ReadRequestIdentity.current(settings).scope,
                                       itemID: grade.itemID.rawValue, skill: skill, quantity: 1)
        save(request)
        await deliver(request, isRetry: false)
    }

    func checkResult() async {
        guard let request = outstanding, status != .sending else { return }
        await deliver(request, isRetry: true)
    }

    /// After the result has been shown, the screen returns to choosing.
    func acknowledge() {
        guard outstanding == nil else { return }
        status = .idle
    }

    private func deliver(_ request: LampRelayRequest, isRetry: Bool) async {
        let identity = ReadRequestIdentity.current(settings)
        status = .sending
        let reply: LampRelayReply
        do {
            reply = try await send(request)
        } catch LampRelayTransportError.phoneUnavailable {
            if isRetry { status = .pending } else { save(nil); status = .phoneAway }
            return
        } catch {
            status = .pending
            return
        }
        guard identity == ReadRequestIdentity.current(settings) else { status = .idle; return }
        switch reply {
        case .confirmed(let response) where response.requestID == request.serverRequestID:
            save(nil)
            status = .confirmed(response)
        case .confirmed, .pending:
            status = .pending
        case .refused:
            save(nil)
            status = .refused
        case .notAccepted:
            save(nil)
            status = .busy
        }
    }

    private func save(_ request: LampRelayRequest?) {
        outstanding = request
        if let request, let data = try? JSONEncoder().encode(request) {
            defaults.set(data, forKey: Self.key)
        } else {
            defaults.removeObject(forKey: Self.key)
        }
    }
}
