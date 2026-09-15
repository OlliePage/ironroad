import Foundation
import Hummingbird
import IronroadCore
import IronroadServer
import Logging

enum QAProjectionRoutes {
    static func mount(
        on router: Router<BasicRequestContext>, pathPrefix: String,
        authenticator: WebhookAuthenticator, clock: QAClock,
        projection: (any ProjectionStore)?, processor: ScoringWorkoutProcessor?,
        history: (any WorkoutHistoryStore)?, currentUser: any CurrentUserResolving,
        maximumBodyBytes: Int, logger: Logger
    ) {
        @Sendable func response<T: Encodable>(for payload: T) throws -> Response {
            var buffer = ByteBuffer()
            try buffer.writeJSONEncodable(payload, encoder: QADevJSON.encoder())
            return Response(status: .ok, headers: [.contentType: "application/json"],
                body: .init(byteBuffer: buffer))
        }

        router.post(RouterPath(pathPrefix + "/projection/replay")) { request, _ -> Response in
            guard authenticator.verify(header: request.headers[.authorization]) == .authenticated else {
                return Response(status: .unauthorized)
            }
            guard let projection, let history else { return Response(status: .serviceUnavailable) }
            let data: Data
            do { data = Data(try await request.body.collect(upTo: maximumBodyBytes).readableBytesView) }
            catch { return Response(status: .contentTooLarge) }
            let input: QAProjectionReplayRequest
            do {
                input = try QADevJSON.decoder().decode(QAProjectionReplayRequest.self, from: data)
                guard input.reason == "dev_replay",
                      input.fromWorkoutID.map(QAProgressionValidation.isWorkoutID) ?? true else {
                    return Response(status: .badRequest)
                }
            } catch { return Response(status: .badRequest) }
            do {
                let user = try currentUser.user(origin: .apiRequest)
                let anchor: Date?
                if let workoutID = input.fromWorkoutID {
                    guard let workout = try await history.workout(id: workoutID, for: user) else {
                        return Response(status: .badRequest)
                    }
                    anchor = workout.endedAt
                } else { anchor = nil }
                let receipt = try await projection.replay(fromDate: anchor, reason: .devReplay,
                    now: clock.current(), for: user)
                return try response(for: receipt.payload())
            } catch {
                logger.warning("QA projection replay did not complete")
                return Response(status: .serviceUnavailable)
            }
        }

        router.post(RouterPath(pathPrefix + "/projection/revision")) { request, _ -> Response in
            guard authenticator.verify(header: request.headers[.authorization]) == .authenticated else {
                return Response(status: .unauthorized)
            }
            guard let processor else { return Response(status: .serviceUnavailable) }
            let data: Data
            do { data = Data(try await request.body.collect(upTo: maximumBodyBytes).readableBytesView) }
            catch { return Response(status: .contentTooLarge) }
            let input: QAProjectionRevisionRequest
            do {
                input = try QADevJSON.decoder().decode(QAProjectionRevisionRequest.self, from: data)
                guard QAProgressionValidation.isWorkoutID(input.workoutID),
                      QAProgressionValidation.isStableID(input.revisionID) else {
                    return Response(status: .badRequest)
                }
            } catch { return Response(status: .badRequest) }
            do {
                let cause = "qa-revision:" + input.revisionID
                let receipt: ProjectionRunReceipt?
                switch input.kind {
                case .updated:
                    receipt = try await processor.reingest(workoutID: input.workoutID,
                        causeKey: cause, at: clock.current())
                case .deleted:
                    receipt = try await processor.markDeleted(workoutID: input.workoutID,
                        causeKey: cause, at: clock.current())
                }
                return try response(for: QAProjectionRevisionPayload(run: try receipt?.payload()))
            } catch ProjectionOperationError.operationConflict {
                return Response(status: .conflict)
            } catch {
                logger.warning("QA workout revision did not complete")
                return Response(status: .serviceUnavailable)
            }
        }
    }
}
