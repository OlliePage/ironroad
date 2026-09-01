import Foundation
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
        case .ledgerUnavailable:
            // The one case where a Hevy retry is genuinely wanted.
            .serviceUnavailable
        }
    }
}
