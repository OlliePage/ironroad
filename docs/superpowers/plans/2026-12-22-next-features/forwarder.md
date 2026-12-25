# Lane `forwarder`: production copies each scored workout to the dev server

Node: `pl-dev-forwarder`. No migration. Off unless `DEV_SERVER_URL` and `DEV_SERVER_KEY` are both set (HTTPS only), so nothing changes on deploy.

Rules on record: `docs/superpowers/specs/2026-09-06-dev-server-design.md`, "The rules this must not break": forward only after the scoring transaction commits; fire and forget; a failure is logged and never retried into the real
ledger; a slow or dead dev server can neither delay Hevy's acknowledgement nor fail an ingest. `Sources/IronroadServer/DevServerClient.swift`: send the workout already fetched while scoring, never a second call to Hevy; the
transport is injected because `IronroadServer` has no HTTP client.

Already there: `DevForwarding`, `NoDevServer`, `DevServerConfiguration.fromEnvironment`, `DevServerClient`, and the hook in `Sources/IronroadServer/WebhookIngestService.swift` (`forwardToDev`, after `markCompleted`). Nothing wires them:
`Sources/IronroadServer/ServerComposition.swift` (about 297) builds the ingest service without `dev:`.

1. **Hand-off without a second fetch.** A small bounded in-memory hand-off that wraps the `fetchWorkout` closure the processor uses, keeps the last fetched body per workout id, gives it to the forwarder once, and drops it on completion, on
   failure, and when the bound is reached (oldest first). When no dev server is configured it must not exist at all: the processor gets the original closure. `fetchWorkout` is also used by the importers; decide which of those callers should be
   wrapped, by reading who reaches `complete(workoutID:)`, and explain it. If the body is no longer held (a repaired ledger row after a crash, for example) log one line and forward nothing.
2. **Only the owner's workouts.** Today there is one user; the forwarder must not send a second account's workouts later. Make that explicit in one place, or explain why the composition already guarantees it.
3. **Composition.** Add an optional dev-forwarding parameter to `ServerComposition.build`, defaulting to off, so existing callers and the QA server do not change. The QA server must never forward.
4. **Transport.** In `Sources/ironroad-server/Entrypoint.swift`, an `AsyncHTTPClient` transport with a short total timeout (name the constant and say why that value) and no redirects followed, built only when configured. No key, URL query or
   workout body in any log line. A malformed or half-set pair logs one clear warning at boot without the key, and boots normally.
5. **Shutdown.** Forwards run on the same background runner as ingests, so prove a dev server that never answers cannot hold up the shutdown drain longer than the timeout.

Tests: off by default and with half the pair; exactly one Hevy fetch per workout with forwarding on; order (stash, then webhook, only after the ledger row completes); nothing forwarded for a failed ingest; a hanging, refusing or failing dev server leaves
the outcome, the ledger row and the acknowledgement unchanged; the bound; drain. If practical, one round trip through the real QA server composition in process (no sockets to the outside).
Update the comment in `DevServerClient.swift` that says nothing wires this up. Propose the runbook text that names the two secrets and how to turn it on and off; do not set anything.
