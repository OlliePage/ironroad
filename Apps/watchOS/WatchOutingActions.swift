import Foundation
import IronroadCore

/// Outings leave the Watch the way every other change does, with its own key.
/// Unlike the others, one may be sent as often as it takes: the server knows it
/// by its name. So whatever has no clear answer waits and goes again.
extension WatchActions: WatchOutingSending {
    func sendOuting(_ body: Data) async -> WatchOutingSendResult {
        let result: WatchActionResult<HealthActivityReceiptPayload, WatchOutingSendResult> = await send { way in
            let reply = LastReply()
            do {
                return try await way.client(noting: reply).submitHealthActivity(body: body)
            } catch where reply.saysTooSoon {
                throw TooSoon()
            }
        } refused: { error, status in
            switch status {
            case 409: .alreadyHeld
            case 429: .busy
            case 400: error is TooSoon ? .wait(.serverBusy) : .rejected
            default: nil
            }
        }
        return switch result {
        case .done(let receipt): .taken(receipt)
        case .refused(let answer): answer
        case .notSent, .unanswered, .superseded: .wait(result.wait)
        }
    }

    func completeVisit(_ eventID: Int64, body: Data) async -> WatchVisitResult {
        let result: WatchActionResult<RandomEventCompletionReceipt, WatchVisitResult> = await send { way in
            let receipt = try await way.client.completeRandomEvent(id: eventID, body: body)
            // Another visitor's receipt settles nothing about this one.
            guard receipt.eventID == eventID else { throw SkillsAPIError.malformedResponse }
            return receipt
        } refused: { _, status in
            switch status {
            case 400, 404, 409: .refused
            case 429: .busy
            default: nil
            }
        }
        return switch result {
        case .done(let receipt): .settled(receipt)
        case .refused(let answer): answer
        case .notSent, .unanswered, .superseded: .wait(result.wait)
        }
    }

    /// The one thing here that only reads, so it goes with the read key.
    func visits() async -> RandomEventsPayload? {
        guard let read = settings.configuration else { return nil }
        let scope = ReadRequestIdentity.current(settings).scope
        let visits = try? await SkillsAPIClient(baseURL: read.url, readKey: read.key, transport: transport).randomEvents()
        return scope == ReadRequestIdentity.current(settings).scope ? visits : nil
    }
}

private extension WatchActionResult {
    /// What an outing waits for when nothing came of this attempt. With no
    /// answer at all there was a connection, so it is the server that is slow.
    var wait: WatchOutingWait {
        guard case .notSent(let reason) = self else { return .serverBusy }
        return switch reason {
        case .noSignal: .noSignal
        case .unreachable: .serverBusy
        case .noKey, .keyRefused, .changesOff: .needsKey
        case .notPossible: .notPossible
        case .notAllowed: .notAllowed
        }
    }
}

/// The outing ends in the server's future, because this Watch's clock is ahead.
/// That passes by itself, which no other 400 does.
private struct TooSoon: Error {}

/// The words of the last answer, which the shared client reduces to its status.
@MainActor
private final class LastReply {
    private var data = Data()

    func noting(_ transport: @escaping WatchActions.Transport) -> WatchActions.Transport {
        { request in
            let (data, response) = try await transport(request)
            await self.keep(data)
            return (data, response)
        }
    }

    private func keep(_ data: Data) { self.data = data }

    var saysTooSoon: Bool {
        struct Envelope: Decodable {
            struct Refusal: Decodable { let reason: String? }
            let error: Refusal
        }
        return (try? JSONDecoder().decode(Envelope.self, from: data))?.error.reason == "occurred_in_the_future"
    }
}

private extension WatchActions.Way {
    @MainActor
    func client(noting reply: LastReply) -> SkillsAPIClient {
        .init(baseURL: url, readKey: "", appWriteKey: key, transport: reply.noting(transport))
    }
}
