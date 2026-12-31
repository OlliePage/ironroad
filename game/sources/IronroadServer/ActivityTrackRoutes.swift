import Foundation
import Hummingbird
import IronroadCore
import Logging

extension WebhookRouter {
    /// A recorded run's distance every ten seconds, and the runs there are to
    /// race. They answer while `run` or `watchRun` is in `IRONROAD_TRAIN_PARTS`.
    static func registerActivityTrackRoutes(
        on players: PlayerRoutes, service: TrainService?, tracks: (any ActivityTrackStore)?,
        now: @escaping @Sendable () -> Date, logger: Logger
    ) {
        /// The store, for a caller who may use it.
        @Sendable func open(to caller: Caller) -> (tracks: (any ActivityTrackStore)?, refusal: Response) {
            let (service, refusal) = trainService(service, openFor: [.run, .watchRun], to: caller)
            return (service == nil ? nil : tracks, refusal)
        }
        @Sendable func invalid(_ reason: String? = nil) -> Response {
            apiError(.badRequest, code: "invalid_request", message: "The request is not valid.", reason: reason)
        }
        // Never the track itself, whose figures are the player's.
        @Sendable func failure(_ error: any Error, _ what: String) -> Response {
            logger.error("Activity track \(what) failed", metadata: ["error": .string(String(describing: error))])
            return trainUnavailable()
        }

        // A Watch sends the track of a run that it sent itself. `save` finds the
        // run among the caller's own, so nobody else's can be reached.
        players.post("/activities/track", .appWrite, watch: .ordinary) { request, _, caller -> Response in
            let (tracks, refusal) = open(to: caller)
            guard let tracks else { return refusal }
            guard let buffer = try? await request.body.collect(upTo: ActivityTrackSubmission.maximumBodyBytes) else {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The track is too large.")
            }
            let body = Data(buffer.readableBytesView)
            guard var sent = try? decodeExactJSON(ActivityTrackSubmission.self, from: body, keys: ActivityTrackSubmission.keys) else {
                return invalid()
            }
            sent.target = ActivityTrackSubmission.target(request.headers[.init(ActivityTrackSubmission.targetHeader)!])
            sent.rowMeetingID = request.headers[.init(ActivityTrackSubmission.rowMeetingHeader)!].flatMap(UUID.init(uuidString:))
            sent.wonBy = request.headers[.init(ActivityTrackSubmission.raceHeader)!].flatMap(RaceWinner.init(rawValue:))
            if let reason = sent.validate() {
                return apiError(.badRequest, code: "activity_track_invalid", message: "The track is not valid.", reason: reason)
            }
            do {
                switch try await tracks.save(sent, body: body, receivedAt: now(), for: caller.user) {
                case .recorded: return Response(status: .created)
                case .duplicate: return Response(status: .ok)
                case .conflict:
                    return apiError(.conflict, code: "track_conflict", message: "Another track is already kept for this run.")
                case .noSuchRun:
                    return apiError(.notFound, code: "record_not_found", message: "That run is not recorded.")
                case .distanceDisagrees:
                    return apiError(.unprocessableContent, code: "distance_disagrees",
                                    message: "The track and the run have different distances.")
                }
            } catch { return failure(error, "save") }
        }

        // Who won the runs from before that went up with the track. A device
        // sends what it has kept, once, and each finds only the caller's own.
        players.post("/activities/races", .appWrite, watch: .ordinary) { request, _, caller -> Response in
            let (tracks, refusal) = open(to: caller)
            guard let tracks else { return refusal }
            guard let buffer = try? await request.body.collect(upTo: RaceWinnersSubmission.maximumBodyBytes) else {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The list is too long.")
            }
            guard let sent = try? decodeExactJSON(RaceWinnersSubmission.self, from: Data(buffer.readableBytesView), keys: RaceWinnersSubmission.keys,
                                                  repeatedKeys: .betweenObjects), sent.isValid else { return invalid() }
            do {
                try await tracks.keep(sent.races, for: caller.user)
                return Response(status: .ok)
            } catch { return failure(error, "races") }
        }

        players.get("/activities/history", .read) { request, _, caller -> Response in
            let (tracks, refusal) = open(to: caller)
            guard let tracks else { return refusal }
            let query = request.uri.queryParameters
            guard query.allSatisfy({ ["kind", "limit", "before"].contains($0.key) }), Set(query.map(\.key)).count == query.count else {
                return invalid()
            }
            guard let kind = query["kind"].flatMap({ ActivityType(rawValue: String($0)) }) else { return invalid("kind") }
            guard let limit = query["limit"].map({ Int($0) }) ?? RunHistoryPayload.defaultLimit,
                  RunHistoryPayload.limits.contains(limit) else { return invalid("limit") }
            do {
                guard let page = try await tracks.history(kind: kind, limit: limit, before: query["before"].map(String.init),
                                                          for: caller.user) else { return invalid("before") }
                return try apiJSONResponse(.ok, page)
            } catch { return failure(error, "history") }
        }

        players.get("/activities/track/:recordID", .read) { request, context, caller -> Response in
            let (tracks, refusal) = open(to: caller)
            guard let tracks else { return refusal }
            guard request.uri.queryParameters.isEmpty, let recordID = context.parameters.get("recordID") else { return invalid() }
            do {
                guard let track = try await tracks.track(recordID: recordID, for: caller.user) else {
                    return apiError(.notFound, code: "track_not_found", message: "That run has no track.")
                }
                return try apiJSONResponse(.ok, track)
            } catch { return failure(error, "read") }
        }
    }
}
