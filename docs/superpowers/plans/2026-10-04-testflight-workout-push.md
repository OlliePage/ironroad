# TestFlight workout push notifications stopped arriving

> Plan only. The cause is an Apple-portal and Fly-secret condition outside the code, which this branch
> must not change (no keys, signing or credentials). The code change in step 4 is optional and waits for Ollie.

## Symptom and intended behaviour

A TestFlight tester on an iPhone reports (4 Oct 2026): "no longer getting push notifications for workouts".
The workout itself was scored (the result screen in the screenshot shows per-skill XP for a Full Body
workout at 13:39), so Hevy detection and scoring work; only the banner is missing. The same submission
also reports the loot box being hidden at the bottom of the result screen. That half is a separate item
handled by another worker and is not addressed here.

Intended: every scored workout produces its per-skill level-up and result push on the TestFlight build,
as it did on development-signed installs from 9 Sep.

## Status

Plan only. Root cause established from source and from the recorded live observation in PR #279; the
fix is an operator action on the APNs key. Not verified against live Fly state (no read of production
secrets was attempted).

## App and inspected commit

Iron Road, App Store Connect app 6817876444, repo OlliePage/ironroad, master `d6588b896`.

## Evidence

Marker: `testflight:local-apple:6817876444:AJmkrUGez9BSgr5Mg0176Q8`
evidence_sha256: `a8b2657c84f91dd9f8c44868138156309ef42052d1846dcf4ae259aa5d3501d6`

Redacted: iPhone, iOS 27.0.1, 4 Oct 2026; one screenshot of a workout result screen scoring seven skills.

## Investigation

1. The phone derives its push environment from its signed `aps-environment`
   (`Apps/Shared/WorkoutOutcomeClient.swift:57-68`, `Apps/iOS/PhoneNotificationCoordinator.swift:105-120`).
   Direct installs are `development` (sandbox). TestFlight builds are `production`;
   `scripts/prepare_testflight.py:151` refuses a distribution archive that is not `production`.
2. The registration is stored with that environment, and the server sends through a per-environment
   connection pool (`Sources/APNsKit/APNsProviderPool.swift:35-72`) built from one shared token key
   (`Sources/APNsKit/APNsConfiguration.swift:56-67`, Fly secrets `APNS_TEAM_ID`, `APNS_KEY_ID`,
   `APNS_PRIVATE_KEY_BASE64`). The production pool therefore signs with the same `.p8` as sandbox.
3. The documented key was provisioned for the sandbox proof. `docs/operations/push-notifications.md:90-97`
   says to create a key authorised for sandbox and both topics for the device proof and to "replace it
   with one explicitly authorised for the production environment" before a production-signed rollout.
   The release record shows only sandbox registrations (`docs/operations/2026-09-09-workout-slice-release.md:330`).
   No document records that replacement happening.
4. PR #275 recorded on 2 Oct that the live iPhone installation had re-registered as `production` after
   the move to TestFlight. PR #279 recorded that api.push.apple.com answered a production-host send with
   403 `BadEnvironmentKeyInToken`, which is Apple's reply when the signing key is not enabled for that
   environment. That is the sandbox-only key being used against production.
5. The server's reaction makes it worse. `BadEnvironmentKeyInToken` classifies as a permanent failure
   (`Sources/APNsKit/APNsPushProvider.swift:293-295`), and a permanent failure moves the delivery to
   dead letter with no retry (`Sources/IronroadPersistence/SQLiteNotificationOutbox.swift:374-382`).
   So every workout push since the phone switched to production is dead-lettered, and fixing the key will
   not resend them. They remain recoverable on the device because APNs is transport only: the phone
   fetches outcomes by event ID on open (`docs/operations/push-notifications.md`, "APNs is transport, not authority").
6. The Watch app: the 2 Oct listing had the Watch registered as `sandbox`, so a TestFlight Watch install
   will register `production` too and hit the same condition once it re-registers.

Assumption `[ASSUMPTION]`: that the key on Fly today is still the sandbox-only one. Nothing in the repo
shows otherwise and #279's live 403 supports it; confirm with step 1 before acting.

## Change steps

1. Operator (Ollie, Apple Developer portal, outside code): Keys, open the key matching `APNS_KEY_ID` and
   read its Environment. If it says Sandbox only, create a new APNs key with Environment "Sandbox &
   Production" (one key serves both environments and both topics `uk.co.ollie.ironroad` and
   `uk.co.ollie.ironroad.watch`). Apple shows the `.p8` once.
2. Operator: stage the new Key ID and `.p8` as the Fly secrets `APNS_KEY_ID` and `APNS_PRIVATE_KEY_BASE64`
   by the stdin method in `docs/operations/push-notifications.md` section 2, then let Fly restart the
   machine. `APNS_TEAM_ID` is unchanged. Nothing in the repo changes for this step.
3. Prove it: complete one workout on the TestFlight build and confirm an accepted (200) delivery row for
   the production registration, then the banner on the phone. Record the result in the release record.
4. Optional code change, needs Ollie's go-ahead because it changes dispatch behaviour: classify
   `apns_provider_configuration` as retryable with a long backoff and the same APNs identity, rather than
   dead-lettering, so a wrong key stops losing banners and the next correct key delivers the backlog (within
   each delivery's expiry). Tests: a response of 403 `BadEnvironmentKeyInToken` leaves the delivery pending
   with a due time; accepted on the retry after the transport succeeds. Replay against the real state
   directory is not applicable (this repo, not Fleet Foundry).

## Acceptance

- After steps 1-3, a new TestFlight workout yields a 200 from api.push.apple.com and a visible banner.
- No `apns_provider_configuration` dead letters for new deliveries.
- If step 4 is taken: the retry test above fails on master and passes on the branch, and `./scripts/test.sh` passes.

## Open questions

- Is the Fly key actually sandbox-only today? Step 1 answers it in one portal look.
- Do we want step 4 (retry a configuration failure) or prefer the failure to stay loud and dead-lettered?
- Loot-box placement is tracked by the other worker on this submission.
