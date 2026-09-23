# pl-dev-auth — harden the dev routes for the internet

**Node:** `pl-dev-auth` (area `platform`, size S) · **Branch:** `claude/pl-dev-auth`

## Goal

The seven — actually ten — `/dev` routes were written for loopback and are now hosted
publicly (`docs/operations/dev-server.md`, `docs/superpowers/specs/2026-09-06-dev-server-design.md`
§"Hardened `/dev` authentication"). The design calls for: a credential of production
strength, a refusal that does not distinguish a wrong key from a missing one, and a
decision about whether the destructive reset is reachable at all.

A read-only survey (recorded in the builder brief) found the hard parts already built:

- `WebhookAuthenticator.verify` (`Sources/IronroadServer/WebhookAuthenticator.swift`) is
  constant-time and returns `.missing`/`.mismatch`/`.authenticated`; every `/dev` route's
  `isAuthenticated` guard collapses the first two to the same bare
  `Response(status: .unauthorized)`, with no body and no differentiating header.
- `ServerConfiguration.fromEnvironment` refuses a weak `HEVY_WEBHOOK_SECRET` at boot
  (`WebhookAuthenticator.validateSecretStrength`), and `QAServerConfiguration.fromEnvironment`
  delegates to it unmodified (`Sources/IronroadQA/QAServerConfiguration.swift`), so the
  dev/QA server inherits the same refusal.
- Public binding is opt-in only (`QA_HOSTED_BIND`; `HOST` alone cannot do it) — `HostedModeTests`.
- The destructive `reset` is a CLI-only command (`Sources/ironroad-qa/ResetCommand.swift`,
  invoked from `Entrypoint`) that talks straight to the filesystem and a `QAServerClient`
  health probe; nothing under `Sources/IronroadQA`'s `mount` functions reaches it, and no
  route path contains anything resembling "reset".

What is missing, and what this plan builds:

1. **A test that enumerates every current `/dev` route** (not the doc's stale "seven") and
   proves a missing key and a wrong key get byte-identical 401 responses, and that a correct
   key is not refused.
2. **A test that proves no `/dev` route can reach `reset`.**
3. **The doc correction**: `docs/operations/dev-server.md` still says "seven"; the actual
   count, read from `QADevRoutes.mount` and `QAProjectionRoutes.mount`, is ten. Record the
   reset-is-CLI-only decision there too.

## Where the routes actually live

`QADevRoutes.mount` (`Sources/IronroadQA/QADevRoutes.swift`) registers eight routes directly
(`POST /dev/sync`, `GET /dev/clock`, `POST /dev/clock/advance`, `POST /dev/clock/set`,
`POST /dev/hevy/workouts`, `PUT /dev/hevy/exercise-templates`, `GET /dev/ingest/:workoutID`,
`POST /dev/fights/replay`) and calls `QAProjectionRoutes.mount` for two more
(`POST /dev/projection/replay`, `POST /dev/projection/revision`) — ten in total. This matches
`ProductionRouterDevRoutesTests`' own parametrised list (`Tests/IronroadServerTests/ProductionRouterDevRoutesTests.swift`),
arrived at independently by reading the same two `mount` functions.

Every one of the ten route closures starts with the identical
`guard isAuthenticated(request) else { return Response(status: .unauthorized) }` (or the
inlined equivalent in `QAProjectionRoutes`) before touching the body or any path parameter —
so the auth guard runs first, uniformly, everywhere.

## Deriving the list from the router, not a hand-typed copy

Hummingbird 2.26.0 (pinned in `Package.resolved`) exposes
`Router<Context>.routes: [RouteDescription]` (`Router+validation.swift`) — a public property
that reads the trie itself, giving `(method, path)` for every route actually registered. The
new test builds the exact router `QADevRoutes.mount` builds (same pattern as
`QADevClockRouteTests.makeFixture()`), then iterates `router.routes` instead of a literal
array. A route added to either `mount` function without a matching test update still shows up
here automatically; nothing needs hand-editing when a new route is added. `RouterPath`'s own
`Element.description` renders a captured segment (`:workoutID`) as `"{workoutID}"`, which the
test substitutes with a literal placeholder to build a concrete URI — no Hummingbird internals
touched, no `@testable import Hummingbird`, no production code changed.

(No production route-mounting code is touched by this — this was evaluated and rejected: a
table-driven rewrite of `QADevRoutes.mount`/`QAProjectionRoutes.mount` so the router is built
*from* a public catalog would be an equally valid way to guarantee no drift, but it is a much
larger diff through a file with many prior, carefully-reasoned review rounds, for an S-sized
hardening task, and `Router.routes` already gives the same guarantee for free.)

## Files to touch

- `Tests/IronroadQATests/QADevRouteAuthParityTests.swift` — new. Two tests:
  1. `missingAndWrongKeyAreIndistinguishable` — derives the route list from `router.routes`,
     and for each one asserts: no header ⇒ 401; wrong header ⇒ 401; the two responses'
     status, headers and body are byte-identical; the correct header is never 401.
  2. `noResetRouteExists` — asserts no route path in `router.routes` contains "reset"
     (case-insensitive), so the destructive command has structurally no HTTP path in.
- `docs/operations/dev-server.md` — correct "seven" to "ten"; add the reset-is-CLI-only
  decision, naming the test that proves it.

## Tests (each able to fail for a real bug)

- `missingAndWrongKeyAreIndistinguishable` fails today if a route's refusal ever starts
  distinguishing missing from wrong (different status, an extra header, a body) — proven by
  temporarily weakening `isAuthenticated`'s uniformity during development, watching this test
  fail, then reverting (not committed).
- `noResetRouteExists` fails the moment anyone mounts an HTTP route that reaches
  `ResetCommand.run` or anything under `QAResetPlan`.
- Both read the *executed* test count from `./scripts/test.sh --filter QADevRouteAuthParityTests`
  output, per `docs/lessons-learned.md`'s "`swift test --filter` that matches nothing exits 0".

## `[ASSUMPTION]`s

- **[ASSUMPTION]** The dev credential stays the existing `HEVY_WEBHOOK_SECRET` / webhook
  authorization header rather than a new, separate credential. The brief calls this out
  explicitly; no code in `ServerConfiguration.swift` or `QAServerConfiguration.swift` is
  touched.
- **[ASSUMPTION]** "Byte-identical" is checked as status + sorted header name/value pairs +
  body bytes, from `HummingbirdTesting`'s in-memory `TestResponse` — not a raw wire capture.
  The two code paths are identical Swift (`Response(status: .unauthorized)`, no headers, no
  body set) reached from the same guard, so this level of comparison is what actually proves
  parity; a wire-level diff would only add transport-layer headers (`Date`, `Content-Length`)
  that are already identical between the two calls in an in-memory test client.

## Steps

- [x] Claim the node, publish the roadmap preview.
- [x] Read the design spec, the dev-server doc, `QADevRoutes.swift`, `QAProjectionRoutes.swift`,
      `WebhookAuthenticator.swift`, `ServerConfiguration.swift`, `QAServerConfiguration.swift`,
      `ResetCommand.swift`, and the three existing test files the survey named.
- [x] Confirm `Router.routes` exists in the pinned Hummingbird revision (55bc9025, 2.26.0).
- [ ] Write `QADevRouteAuthParityTests.swift`; watch it fail for the right reason by
      temporarily weakening the auth guard, then restore.
- [ ] Write the `noResetRouteExists` test.
- [ ] Correct `docs/operations/dev-server.md`'s route count and add the reset decision.
- [ ] Run `./scripts/test.sh --filter QADevRouteAuthParityTests`, read the executed count.
- [ ] Run `./scripts/test.sh --filter QADevClockRouteTests` and `--filter QADevFixtureRouteTests`
      (the two suites the survey named as already covering parts of this) to confirm no
      regression.
- [ ] Run the full Swift suite; report the final pass/fail line.
- [ ] Push, open the draft PR, mark ready, report back.
