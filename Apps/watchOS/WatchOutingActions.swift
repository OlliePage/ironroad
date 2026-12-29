import Foundation
import IronroadCore

/// Outings leave the Watch the way every other change does, with its own key.
/// Unlike the others, one may be sent as often as it takes: the server knows it
/// by its name. So whatever has no clear answer waits and goes again.
extension WatchActions: WatchOutingSending {
    func sendOuting(_ body: Data) async -> WatchOutingSendResult {
        let result: WatchActionResult<HealthActivityReceiptPayload, WatchOutingSendResult> = await send { way in
            try await way.client.submitHealthActivity(body: body, isRecordedHere: false)
        } refused: { _, answer in
            switch answer?.status {
            case 409: .alreadyHeld
            case 429: .busy
            // The outing ends in the server's future, because this Watch's clock
            // is ahead. That passes by itself, which no other 400 does.
            case 400: answer?.reason == "occurred_in_the_future" ? .wait(.serverBusy) : .rejected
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
        } refused: { _, answer in
            switch answer?.status {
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
