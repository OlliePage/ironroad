import Foundation
import IronroadCore

/// What came of one action from the Watch.
enum WatchActionResult<Value: Sendable, Refusal: Sendable>: Sendable {
    case done(Value)
    /// The server looked at it and said no.
    case refused(Refusal)
    /// This attempt changed nothing. When an earlier one got no answer, this
    /// says nothing about that one.
    case notSent(WatchNotSent)
    /// The server may have done it. Look, or ask again in exactly the same way.
    case unanswered
    /// The Watch moved to another account while it was out: show nothing.
    case superseded
}

extension WatchActionResult: Equatable where Value: Equatable, Refusal: Equatable {}

/// What the server said when it refused, as it said it.
struct ServerRefusal: Sendable, Equatable {
    let status: Int
    /// All nil when the body is not the server's own error, such as a page a
    /// Wi-Fi network put in the way.
    let code: String?
    let message: String?
    let reason: String?
    /// Kept whole, for a refusal that carries more than its words.
    let body: Data

    init(status: Int, body: Data) {
        struct Envelope: Decodable {
            struct Words: Decodable {
                let code: String
                let message: String?
                let reason: String?
            }
            let error: Words
        }
        let words = (try? JSONDecoder().decode(Envelope.self, from: body))?.error
        self.status = status
        code = words?.code
        message = words?.message
        reason = words?.reason
        self.body = body
    }
}

/// The question has been answered elsewhere, or has gone. Read its entry again.
struct QuestionSettled: Sendable, Equatable {}

/// The one way the Watch changes anything: with the key the iPhone gave it, on
/// the routes that key opens. Nothing is kept here to be sent later, and nothing
/// is sent twice.
///
/// The shared clients fold every network error into one case, and a key the
/// server does not know (401) into one that is not meant for this (403). So what
/// really happened, and what the server said, is noted underneath them, and the
/// result is chosen from that.
@MainActor
final class WatchActions {
    typealias Transport = SkillsAPIClient.Transport

    let settings: ConnectionSettings
    let transport: Transport

    init(settings: ConnectionSettings, transport: @escaping Transport = { try await URLSession.shared.serverData(for: $0) }) {
        self.settings = settings
        self.transport = transport
    }

    /// Safe to repeat: an open box answers with the same items and `duplicate`.
    func openBox(_ workoutID: String) async -> WatchActionResult<OpenDropsResponse, BoxRefusal> {
        await send { try await $0.client.openDrop(workoutID: workoutID) } refused: { _, answer in
            switch answer?.status {
            case 409: .notReady
            case 404: .gone
            default: nil
            }
        }
    }

    /// Safe to repeat with the same `requestID`, and only with that.
    func rubLamp(_ request: LampSpendRequest) async -> WatchActionResult<LampSpendResponse, LampSpendRefusal> {
        await send {
            let response = try await $0.client.spendLamps(request)
            // Another rub's answer settles nothing about this one.
            guard response.requestID == request.requestID else { throw SkillsAPIError.malformedResponse }
            return response
        } refused: { error, _ in error as? LampSpendRefusal }
    }

    /// Anything worn but the Barbell. Nil takes off what is in the slot.
    func wear(itemID: String?, slot: WornSlot) async -> WatchActionResult<BagPayload, String> {
        await send { try await $0.client.wear(itemID: itemID, slot: slot) } refused: { error, _ in
            (error as? WearRefusal).map { $0.code == "item_broken" ? GearWearCopy.repairOnPhone : $0.message }
        }
    }

    /// The Barbell has a route of its own, which refuses without a word.
    func wearBarbell(slot: EquipmentSlot, itemID: EquipmentItemID?, copyID: String?) async
        -> WatchActionResult<EquipmentStatePayload, String> {
        await send { try await $0.client.updateEquipment(slot: slot, itemID: itemID, copyID: copyID) } refused: { _, answer in
            switch answer?.status {
            case 404: WatchActionCopy.barbellGone
            case 400: WatchActionCopy.wrongSlot
            case 409 where answer?.code == "item_broken": GearWearCopy.repairOnPhone
            default: nil
            }
        }
    }

    /// Safe to repeat with the same `requestID`.
    func drink(_ request: ItemDrinkRequest) async -> WatchActionResult<ItemDrinkResponse, String> {
        await send { try await $0.client.drink(request) } refused: { error, _ in (error as? ItemMixRefusal)?.message }
    }

    /// Safe to repeat with the same `operationID`.
    func actOnFind(id: String, request: EquipmentDiscoveryActionRequest) async
        -> WatchActionResult<EquipmentDiscoveryPayload, EquipmentDiscoveryClientError> {
        await send { try await $0.finds.action(id: id, request: request) } refused: { error, _ in
            (error as? EquipmentDiscoveryClientError).flatMap { $0.isRefusal ? $0 : nil }
        }
    }

    func answer(recordID: String, answer: ActivityAnswer) async
        -> WatchActionResult<ActivityAnswerReceiptPayload, QuestionSettled> {
        await send { try await $0.client.answerActivityQuestion(recordID: recordID, answer: answer) } refused: { _, server in
            server?.status == 409 || server?.status == 404 ? QuestionSettled() : nil
        }
    }

    // MARK: - Sending

    /// Where it goes and with what. There is no read key: nothing here reads.
    struct Way {
        let url: URL
        let key: String
        let transport: Transport

        var client: SkillsAPIClient { .init(baseURL: url, readKey: "", appWriteKey: key, transport: transport) }
        var finds: EquipmentDiscoveryClient { .init(baseURL: url, readKey: "", appWriteKey: key, transport: transport) }
    }

    func send<Value: Sendable, Refusal: Sendable>(
        _ request: @MainActor (Way) async throws -> Value,
        refused: (_ error: any Error, _ answer: ServerRefusal?) -> Refusal?
    ) async -> WatchActionResult<Value, Refusal> {
        guard let write = settings.watchWriteConfiguration else { return .notSent(whyNoKey()) }
        let scope = ReadRequestIdentity.current(settings).scope
        let wire = Wire()
        let answer: Result<Value, any Error>
        do {
            answer = .success(try await request(.init(url: write.url, key: write.key, transport: wire.noting(transport))))
        } catch {
            answer = .failure(error)
        }
        // Checked before anything is made of it: it is about the account that asked.
        guard scope == ReadRequestIdentity.current(settings).scope else { return .superseded }
        switch (answer, wire.ending) {
        case (.success(let value), _):
            return .done(value)
        case (.failure, .answered(let server)) where server.status == 401:
            askForKey(inPlaceOf: write.key)
            return .notSent(.keyRefused)
        case (.failure(let error), .answered(let server)) where server.status == 403:
            // The route is shut to this key. No action has anything to add.
            guard server.code != "key_not_allowed" else { return .notSent(.notAllowed) }
            return refused(error, server).map { .refused($0) } ?? .notSent(.notAllowed)
        case (.failure(let error), .answered(let server)):
            return refused(error, server).map { .refused($0) } ?? .unanswered
        case (.failure, .failed(let code)):
            return WatchNotSent(provedBy: code).map { .notSent($0) } ?? .unanswered
        case (.failure(let error), nil):
            // The client itself would not send it.
            return refused(error, nil).map { .refused($0) } ?? .notSent(.unreachable)
        }
    }

    private func whyNoKey() -> WatchNotSent {
        // Not unlocked since it restarted. That is "try again", not "no key".
        guard settings.watchGrantCanBeRead else { return .unreachable }
        switch settings.watchGrant?.changes {
        case .off: return .changesOff
        // The iPhone says so by itself as soon as it can have one.
        case .unavailable: return .notPossible
        case .on, nil: break
        }
        Task { [settings] in await settings.requestWatchGrant(.none) }
        return .noKey
    }

    /// Not waited for: the iPhone may take its time, and the player has their answer.
    private func askForKey(inPlaceOf refused: String) {
        Task { [settings] in
            // A newer one may have come meanwhile, and that one is good.
            guard settings.watchWriteConfiguration?.key == refused else { return }
            await settings.requestWatchGrant(.refused)
        }
    }
}

/// What happened to a request, below the client that made it.
@MainActor
private final class Wire {
    enum Ending {
        case answered(ServerRefusal)
        case failed(URLError.Code)
    }

    /// Nil: the client never sent it.
    private(set) var ending: Ending?

    func noting(_ transport: @escaping WatchActions.Transport) -> WatchActions.Transport {
        { request in
            do {
                let (data, response) = try await transport(request)
                await self.note((response as? HTTPURLResponse).map { .answered(.init(status: $0.statusCode, body: data)) }
                    ?? .failed(.badServerResponse))
                return (data, response)
            } catch {
                await self.note(.failed((error as? URLError)?.code ?? .unknown))
                throw error
            }
        }
    }

    private func note(_ ending: Ending) { self.ending = ending }
}

private extension WatchNotSent {
    /// Only an error that proves nothing left the Watch. Any other may have
    /// come after the server had it all.
    init?(provedBy code: URLError.Code) {
        switch code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff: self = .noSignal
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .secureConnectionFailed: self = .unreachable
        default: return nil
        }
    }
}

private extension EquipmentDiscoveryClientError {
    /// The server looked at the choice and said no, or the find's name could
    /// never be one: nothing was changed.
    var isRefusal: Bool {
        switch self {
        case .invalidRequest, .notFound, .itemNotOwned, .requirementNotMet, .broken, .staleSlot, .operationConflict: true
        case .notConfigured, .writeNotConfigured, .unauthorized, .transport, .malformedResponse, .server: false
        }
    }
}
