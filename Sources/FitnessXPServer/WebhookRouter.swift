import Foundation
import FitnessXPCore
import Hummingbird
import Logging

/// Builds the HTTP surface: a health check and the Hevy webhook receiver.
///
/// Kept in the library rather than the executable so it can be exercised
/// without launching a process. The executable does nothing but read
/// configuration and start what this returns.
public enum WebhookRouter {

    /// The largest webhook body accepted.
    ///
    /// The real payload is a single workout ID — tens of bytes. This is a
    /// public endpoint, so the cap is what stops an unauthenticated caller
    /// forcing the process to buffer whatever it likes. Generous enough to
    /// survive Hevy adding fields, small enough to be uninteresting as a
    /// memory-exhaustion target.
    public static let maximumBodyBytes = 64 * 1024

    public static func build(
        ingest: WebhookIngestService,
        webhookPath: String,
        xpStore: any SkillXPStore,
        readAPIKey: String,
        workoutHistory: (any WorkoutHistoryStore)? = nil,
        workoutHistoryConstants: WorkoutHistoryConstants = .default,
        logger: Logger = Logger(label: "fitness-xp.http")
    ) -> Router<BasicRequestContext> {
        let router = Router()

        // Fly.io health checks hit this. It deliberately reports only
        // liveness: a health check that also pinged Hevy would take the
        // server out of rotation whenever Hevy had a wobble, which is the
        // opposite of what should happen — a Hevy outage should make ingest
        // fail loudly and retry, not make the receiver unreachable.
        router.get("/health") { _, _ in
            Response(status: .ok)
        }

        router.post(RouterPath(webhookPath)) { request, _ -> Response in
            let buffer: ByteBuffer
            do {
                buffer = try await request.body.collect(upTo: maximumBodyBytes)
            } catch {
                logger.warning("Webhook body exceeded \(maximumBodyBytes) bytes, or could not be read")
                return Response(status: .contentTooLarge)
            }

            let body = Data(buffer.readableBytesView)
            let headers = request.headers.map {
                (name: $0.name.canonicalName, value: $0.value)
            }

            let outcome = await ingest.receive(
                authorizationHeader: request.headers[.authorization],
                body: body,
                headers: headers
            )

            return Response(status: status(for: outcome))
        }

        // Hevy knows the webhook credential and must not thereby gain read
        // access to personal training history. The app uses a separate key.
        let readAuthenticator = WebhookAuthenticator(expectedHeader: readAPIKey)
        router.get("/skills") { request, _ -> Response in
            guard readAuthenticator.verify(header: request.headers[.authorization]) == .authenticated else {
                return Response(status: .unauthorized)
            }

            let totals: [SkillTotals]
            do {
                totals = try await xpStore.totals()
            } catch {
                logger.error("Could not read skill totals", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }

            var buffer = ByteBuffer()
            try buffer.writeJSONEncodable(SkillsPayload(totals: totals))
            return Response(
                status: .ok,
                headers: [.contentType: "application/json"],
                body: .init(byteBuffer: buffer)
            )
        }

        router.get("/workouts") { request, _ -> Response in
            guard readAuthenticator.verify(header: request.headers[.authorization]) == .authenticated else {
                return Response(status: .unauthorized)
            }
            guard let workoutHistory else {
                return Response(status: .serviceUnavailable)
            }

            do {
                let workouts = try await workoutHistory.recentWorkouts(
                    limit: workoutHistoryConstants.recentWorkoutLimit
                )
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(WorkoutListPayload(workouts: workouts))
                return Response(
                    status: .ok,
                    headers: [.contentType: "application/json"],
                    body: .init(byteBuffer: buffer)
                )
            } catch {
                logger.error("Could not read workout history", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }
        }

        router.get("/workouts/:workoutID") { request, context -> Response in
            guard readAuthenticator.verify(header: request.headers[.authorization]) == .authenticated else {
                return Response(status: .unauthorized)
            }
            guard let workoutHistory else {
                return Response(status: .serviceUnavailable)
            }
            guard let workoutID = context.parameters.get("workoutID"),
                  !workoutID.isEmpty,
                  workoutID.utf8.count <= workoutHistoryConstants.maximumWorkoutIDLength
            else {
                return Response(status: .badRequest)
            }

            do {
                guard let workout = try await workoutHistory.workout(id: workoutID) else {
                    return Response(status: .notFound)
                }
                var buffer = ByteBuffer()
                try buffer.writeJSONEncodable(workout)
                return Response(
                    status: .ok,
                    headers: [.contentType: "application/json"],
                    body: .init(byteBuffer: buffer)
                )
            } catch {
                logger.error("Could not read workout detail", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }
        }

        return router
    }

    static func status(for outcome: WebhookIngestService.Outcome) -> HTTPResponse.Status {
        switch outcome {
        case .accepted, .duplicate:
            .ok
        case .unparseable:
            // Acknowledged on purpose: Hevy would otherwise resend a shape
            // this server has already proved it cannot read. The archived body
            // is the recovery route.
            .ok
        case .rejected:
            .unauthorized
        case .archiveUnavailable, .ledgerUnavailable:
            // Persistence failed before the delivery had a durable recovery
            // route, so a Hevy retry is genuinely wanted.
            .serviceUnavailable
        }
    }
}
