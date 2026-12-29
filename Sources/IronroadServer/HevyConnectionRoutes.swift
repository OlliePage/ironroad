import Foundation
import Hummingbird
import IronroadCore
import Logging

/// Where a player sees, gives and takes back the key to their own Hevy
/// (`docs/superpowers/plans/2026-12-22-next-features/hevykey.md`).
///
/// Only their iPhone or iPad may: no line here says `watch:`. No answer and no
/// line of the log holds any part of a key, and no refusal is a 401, which the
/// app takes to mean that the player is signed out.
struct HevyConnectionRoutes: Sendable {
    let connections: HevyConnections?
    let logger: Logger

    func mount(on players: PlayerRoutes) {
        players.get("/hevy/connection", .read) { _, _, caller in
            await answer { try await $0.status(for: caller.user) }
        }
        players.put("/hevy/connection", .appWrite) { request, _, caller in
            await answer { connections in
                guard let buffer = try? await request.body.collect(upTo: HevyConnectionRequest.maximumBodyBytes) else {
                    throw HevyConnectionRefusal.notAKey
                }
                guard let sent = try? decodeExactJSON(HevyConnectionRequest.self, from: Data(buffer.readableBytesView),
                                                      keys: HevyConnectionRequest.keys), sent.schemaVersion == 1 else {
                    throw HevyConnectionRefusal.notAKey
                }
                return try await connections.connect(sent.key, for: caller.user)
            }
        }
        players.delete("/hevy/connection", .appWrite) { _, _, caller in
            await answer { try await $0.disconnect(caller.user) }
        }
    }

    /// Without somewhere to keep a key, the body is not even read.
    private func answer(_ work: (HevyConnections) async throws -> HevyConnectionPayload) async -> Response {
        do {
            guard let connections else { throw HevyConnectionRefusal.notTaken }
            return try apiJSONResponse(.ok, try await work(connections))
        } catch let refusal as HevyConnectionRefusal {
            var response = apiError(refusal.status, code: refusal.rawValue, message: refusal.message)
            if refusal == .tooMany { response.headers[.retryAfter] = String(Int(HevyConnections.triesWindow)) }
            return response
        } catch {
            // The kind and not the words, which could be anything's.
            logger.error("Could not answer about a player's own Hevy",
                         metadata: ["errorType": .string(String(reflecting: type(of: error)))])
            return apiError(.serviceUnavailable, code: "service_unavailable", message: "The service is temporarily unavailable.")
        }
    }
}

private extension HevyConnectionRefusal {
    var status: HTTPResponse.Status {
        switch self {
        case .notTaken, .hevyNotAnswering: .serviceUnavailable
        case .notAKey: .badRequest
        case .refusedByHevy: .unprocessableContent
        case .inUse: .conflict
        case .ownersIsASetting: .forbidden
        case .tooMany: .tooManyRequests
        }
    }

    var message: String {
        switch self {
        case .notTaken: "This server does not connect players' own Hevy accounts."
        case .notAKey: "That is not a Hevy key."
        case .refusedByHevy: "Hevy does not take that key."
        case .hevyNotAnswering: "Hevy did not answer, so the key was not saved."
        case .inUse: "That Hevy account is already connected to another player."
        case .ownersIsASetting: "The owner's Hevy key is one of the server's settings."
        case .tooMany: "There have been too many tries. Try again in ten minutes."
        }
    }
}
