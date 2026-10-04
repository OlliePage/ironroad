# TestFlight workout push notifications stopped arriving

> **Revised 4 Oct 2026 (evening).** The first version of this plan blamed a sandbox-only APNs key. That is
> disproved (see Investigation, "Disproved theory"). The corrected diagnosis is a best-supported hypothesis,
> not a proof: production state cannot be read from the repo, and this branch may not query the production
> database. The code change here makes the next workout settle it.

## Symptom and intended behaviour

A TestFlight tester on an iPhone reports (4 Oct 2026): "no longer getting push notifications for workouts".
The workout itself was scored (the result screen in the screenshot shows per-skill XP for a Full Body
workout at 13:39), so Hevy detection and scoring work; only the banner is missing. The same submission
also reports the loot box being hidden at the bottom of the result screen. That half is a separate item
handled by another worker and is not addressed here.

Intended: every scored workout produces its per-skill level-up and result push on the TestFlight build,
as it did on development-signed installs from 9 Sep.

## Status

Diagnosis revised; diagnostic logging and the self-healing client change are both implemented on this
branch. Nothing deployed. Needs a server deploy, a TestFlight build, and one real workout to confirm.

## App and inspected commit

Iron Road, App Store Connect app 6817876444, repo OlliePage/ironroad, master `d6588b896`.

## Evidence

Marker: `testflight:local-apple:6817876444:AJmkrUGez9BSgr5Mg0176Q8`
evidence_sha256: `a8b2657c84f91dd9f8c44868138156309ef42052d1846dcf4ae259aa5d3501d6`

Redacted: iPhone, iOS 27.0.1, 4 Oct 2026; one screenshot of a workout result screen scoring seven skills.

## Investigation

### Disproved theory: sandbox-only key

Apple portal key UL25DPYGP5 "Ironroad Push" (created 2 Oct 2026) is team-scoped with environment
"Sandbox & Production". Re-importing its ID and .p8 to Fly on 4 Oct (~18:30 BST) produced identical
digests (APNS_KEY_ID `536588857f324e05`, APNS_PRIVATE_KEY_BASE64 `db625c4e6f13e1ad`, abbreviated) to what
was already deployed, so the server has used this key since Fly release v24 (2 Oct 18:29). The tester still
had no workout push at 13:18 UTC on 4 Oct. The earlier `BadEnvironmentKeyInToken` of #279 was the previous
key, before v24. (v24 deployed 11 minutes before #279 merged, so it did not contain that classifier change;
that only renamed a failure reason and is not the cause.)

### Read-only checks made (no secrets, no database)

- `fly config show`: `PUSH_ENABLED=true`, `DIARY_PUSH_ENABLED=true`, batch 20, poll 2 s, max attempts 20. Push
  is on. The server starts the delivery service only after building the APNs pool, and exits 78 if that
  fails (`Sources/ironroad-server/Entrypoint.swift:274-306`); the 17:06 UTC restart logged a normal
  start, so the service is running.
- `fly logs`: the one workout since v24 was ingested and scored at 12:39:35 UTC (13:39 BST, the workout in
  the tester's screenshot). There is no "Push delivery was permanently rejected" line for it
  (`PushDeliveryService.swift:262`, error level). So that delivery did not die of a provider
  configuration failure. The log also has nothing to say it was accepted: successful sends and token
  rejections both logged nothing before this branch.
- Hevy webhooks are being rejected with "header mismatch" (6 lines at 12:39-12:57 UTC). The workout was
  still picked up by the 5-minute discovery pass, so scoring is not affected, but the webhook secret in
  Hevy no longer matches Fly's `HEVY_WEBHOOK_SECRET`. Not the push cause; recorded as a separate finding.
- Dead letters from before v24 do not touch the registration: a permanent failure leaves
  `device_push_registration` alone (`SQLiteNotificationOutbox.swift:374-382`); only an invalid-token
  result disables it (lines 346-371).
- Delivery intents are created only for registrations with `enabled = 1`
  (`SQLiteWorkoutOutcomeFinalizer.swift:409-421`) and only when the preference allows it. All six
  preferences default to on (`Database.swift:843-847`), so a missing registration is the way to get zero
  intents without any log line.

### Best-supported hypothesis

The iPhone's server-side registration is disabled or absent, so workouts create no delivery intent at all.
Two facts make this fit better than anything else in the code:

1. The server disables a registration silently whenever Apple answers BadDeviceToken, Unregistered,
   ExpiredToken, DeviceTokenNotForTopic or any 410 (`APNsPushProvider.swift:277-278, 300-301`), and logs
   nothing for it.
2. The phone never finds out. It registers only when its own saved state says so: a new token or a pending
   action (`NotificationInstallation.swift`, `PhoneNotificationCoordinator.swift:522-545`). Once
   `markRegistered` has run, every launch sees `pendingAction == .none` and does nothing, whatever the
   server holds. The only server round trip left is the time-zone report, which sends only when the zone
   differs from the last reported one (`PhoneNotificationCoordinator.swift:502-520`). Its 404 for a
   disabled row (`SQLiteDevicePushRegistrationStore.swift:188`) is swallowed.

A plausible trigger is a TestFlight token sent to the wrong Apple host while the registration environment
or key was in flux on 1-2 Oct (the phone flipped from sandbox to production in that window, per #275), or a
stale token after the reinstall. This is `[ASSUMPTION]`: nothing in the repo shows that a BadDeviceToken
occurred.

Alternatives still open, in order of likelihood: (b) the push was accepted by Apple and not shown on the
device (notification permission, Focus, or the app being open); (c) the registration is enabled but its
environment is wrong. The logging below separates all three on the next workout.

## Change steps

1. Done on this branch: every finished delivery now logs one line (`Sources/IronroadServer/PushDeliveryService.swift`,
   `outcomeLog`): accepted at info, retryable at warning, and invalid-token (registration disabled) and
   permanent failures at error, each with platform, environment, attempt and the fixed reason string. Test:
   `PushDeliveryServiceTests.outcomeLogsNameTheResult`.
2. Operator: deploy this branch's server, then complete a workout on the TestFlight phone and run
   `fly logs --app ironroad --no-tail`. Read the result:
   - no push-delivery line for the workout: no delivery intent, so the registration is disabled or missing
     (hypothesis confirmed). Go to step 3 and the workaround below.
   - "accepted" with `environment=production`: Apple took it; look at the phone (notification permission,
     Focus, quiet hours).
   - "rejected as an invalid token": the token is stale or sent to the wrong host; the line names the
     environment.
3. Implemented (4 Oct): the phone and the Watch (`PhoneNotificationCoordinator.reportTimeZoneIfNeeded`, and
   its mirror in `WatchNotificationCoordinator`) now send the time-zone PUT once per launch even when the zone
   is unchanged. A 404 means the server has no enabled row, so the installation forgets its registration
   (`markDisabled`, the existing path) and the existing register pass runs with no revision; a disabled row
   answers 409 with its revision, the retry then re-enables it (`register` upserts `enabled = 1`, so no server
   change was needed; pinned by `disabledRowIsRevivedByReRegistration`). Recovery happens at most once per
   launch. Original plan text follows. If the registration is the problem, the phone must prove its registration is live. Change (needs an Xcode
   test run, not done here): on each launch, when the phone believes it is registered, send the existing
   time-zone PUT once per launch regardless of the stored zone; on 404 mark the installation as needing
   registration (`requiresRegistration = true`) so the existing register and 409-retry path re-enables the
   row. Test: a coordinator test where the PUT returns 404 and the next pass registers again.
4. Immediate workaround without code: reinstall the TestFlight build (or toggle the iOS notification
   permission off and on in Settings). A new APNs token makes the phone register again, which sets
   `enabled = 1` on the server row.

## Acceptance

- Next workout on the TestFlight build produces a delivery log line (accepted or a named rejection), so the
  cause is no longer a guess.
- After step 3 (if needed) a phone whose server row was disabled re-registers on its next launch and
  receives the next workout push.
- `swift test --filter PushDeliveryServiceTests` passes.

## Open questions

- Does the live registration row show `enabled = 0` or a wrong environment? Only the production database
  can say; this branch did not read it. The logging answers it without touching the database.
- Hevy webhooks are rejected with "header mismatch": should the Hevy webhook secret be re-synced? Separate
  from push, and credential-related, so left to Ollie.
- Loot-box placement is tracked by the other worker on this submission.
