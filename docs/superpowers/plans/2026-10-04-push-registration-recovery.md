# The iPhone re-registers for notifications the server dropped

**Status, 22 December 2026:** steps 2 to 5 are built, and step 1 in part. The
server records why it switched a registration off (migration v80) and answers
`GET /devices/{installationID}/push`. While the iPhone or Watch app is open, it
asks the server what it holds for that device, once per foreground and again on
Retry in Settings. It registers again when the registration is missing,
switched off, at another revision or in another environment. A missing
registration is registered as new, not through `adoptServerRevision` as step 4
says, because that needs a revision. An app running in the background neither
asks nor counts as the answer. If the reply is lost on the way, the next
refresh asks again. If an upload names a revision and the server holds no
registration for the device, the app forgets that revision and registers as
new. If the server holds another revision, the app takes that one. Either way
it retries at most once.

For step 1, `python3 scripts/update_push.py --list-installations` now also
lists switched-off devices with environment, revision, time and reason. A
device switched off before v80 shows `not-recorded`, and the list has no
delivery history. To find the cause of the October report, look on a copy of
the database for that phone's row with `failure_kind = 'invalid_token'`. It is
in whichever queue sent the notice: `push_delivery`, `level_up_push_delivery`,
`correction_push_delivery`, `decay_digest_push_delivery`,
`random_event_push_delivery`, `equipment_discovery_push_delivery`,
`diary_tier_push_delivery`, `xp_forecast_nudge_push_delivery` or
`bonus_weekend_push_delivery`. If none has one, Apple did not cause it.

Still open: regenerating the Xcode project on a Mac with a native build and
tests, running the list on production, and the on-device acceptance below. Also
check on a real Watch: let a notice arrive, look at it, then open the app and
confirm that it asks the server. watchOS may start the app as "inactive" rather
than "background" to show a notice, and looking at one would then use up that
opening's question. The apps' notification tests that can run on Linux pass
there, against stand-ins for Apple's frameworks.

Status, 15 October 2026: this PR delivers the bounded explicit-Retry repair and
reachable Phone/Watch Settings action. Phone 27 native/UI and Watch 41 native
tests passed; actual Watch Settings render was captured, but its simulator tap
was not observed. See the [UI continuation receipt](../../operations/2026-10-15-push-registration-retry-ui.md).
The completed child is `nt-registration-retry-ui`. The parent
`nt-push-registration-recovery` retains diagnosis, server status/disable reasons,
physical/APNs and TestFlight acceptance. Those remain required follow-ups and
release gates, not merge evidence for this bounded source change.
The original architecture and historical source observations below remain a
proposal; no complete-feedback or device-delivery qualification is claimed.
App: Iron Road, App Store Connect app 6817876444, bundle `uk.co.ollie.ironroad`.
Inspected source: master `499e86f5` (4 October 2026); live server release v24 (2 October 2026).
Roadmap node: `nt-push-registration-recovery`.
Related PRs: [#279](https://github.com/OlliePage/ironroad/pull/279) (merged 2 October) classified
the wrong-environment APNs key response; the live server moved to a key valid for both
environments the same evening. Neither touches registration recovery.

## Evidence

Submission marker: `testflight:local-apple:6817876444:AJmkrUGez9BSgr5Mg0176Q8`.
Content hash: `469fbf77b2feb19c4e3f8d65deeffd80dccef239e6fa4e90525cc7defe792452`
(SHA-256 of canonical JSON holding app ID, build, trimmed comment and sorted attachment SHA-256s).

- Build 3569 (TestFlight, uploaded 4 October 2026), iPhone, iOS 27.0.1, reported 4 October 14:18 BST.
- Observed: the tester no longer receives workout notifications. The attached screenshot shows the
  workout result screen and belongs to a separate loot-box report; it does not show the
  notification fault.
- Reproduced against live state, read-only, on 4 October:
  - Server log: workout `123dd0f1…` was ingested and scored at 13:39 BST. No permanent push
    rejection was logged (the server logs only permanent rejections, so silence is not proof of
    delivery).
  - `python3 scripts/update_push.py --list-installations` returned one enabled registration:
    the Watch, production. **There is no enabled iPhone registration**, so the server has no
    iPhone address for workout, level-up or diary notifications.
- Private evidence: TestFlight run `ironroad-20261004-1734` on the operator's SSD scratch area.
- Not established: which event disabled the iPhone row, and when. That needs the
  `push_delivery` history (step 1).

## Investigation

The server sets `device_push_registration.enabled = 0` in three places:

1. APNs reports the token invalid (`BadDeviceToken`, `DeviceTokenNotForTopic`, `ExpiredToken`,
   `Unregistered` or HTTP 410): `Sources/IronroadPersistence/SQLiteNotificationOutbox.swift:346-372`.
2. The same token is registered by a different installation:
   `Sources/IronroadPersistence/SQLiteDevicePushRegistrationStore.swift:50-66`.
3. The app asks to disable: `SQLiteDevicePushRegistrationStore.swift:120-160`.

None of these records why, and the app never learns of the first two.

The app decides whether to register purely from its own Keychain record.
`Apps/Shared/NotificationInstallation.swift:410-424` returns `.none` once the saved registered
token equals the current Apple token and the saved record says enabled.
`Apps/iOS/PhoneNotificationCoordinator.swift:522-531` then reports "registered" without
contacting the server. The Settings retry (`PhoneNotificationCoordinator.swift:354-360`) takes
the same path, so it cannot repair a dropped row either. Apple usually keeps the same token for
an installation, so a server-side disable is permanent until notification permission is toggled
or the token changes. The Watch coordinator has the same logic
(`Apps/watchOS/WatchNotificationCoordinator.swift:860-876`).

Hypothesis for the trigger, unconfirmed: the move between direct installs (sandbox) and TestFlight
builds (production) on 1–2 October, while the server's key worked only for sandbox, left at least
one send to an invalid environment/token pair, which APNs answered as an invalid token.

## Expected behaviour

When notifications are allowed on a device, the server holds an enabled registration for that
device whenever the app has been opened since the last disable. A server-side disable heals itself
on the next launch or foreground without the player doing anything.

## Change steps

1. **Confirm the trigger (diagnosis, read-only).** Extend the read-only registration helper
   (`tools/connection/update_push_target.c`) with a mode that lists, for the owner, the iPhone
   row's `enabled`, `environment`, `revision` and `updated_at`, plus `push_delivery` rows since
   30 September with `failure_kind`, `provider_status` and `completed_at`. No tokens, no writes.
   Record the result in this plan.
2. **Server: say why a registration was disabled.** Add a nullable `disabled_reason` column to
   `device_push_registration` (migration plus rehearsal in `scripts/rehearse-sqlite-migrations.sh`)
   set to `apns_invalid_token`, `token_reassigned` or `app_request` at the three sites above, and
   cleared on re-registration.
3. **Server: let a device read its own registration.** Add
   `GET /devices/:installationID/push?platform=ios|watchos`, authenticated with the notification
   write key, returning `schemaVersion`, `enabled`, `revision`, `environment` and
   `disabledReason`. Never the token. 404 when no row exists.
4. **App: reconcile with the server.** In `synchronizeInstallationPass`, when the local action is
   `.none` and the device believes it is registered, read the server state at most once per
   foreground. If the row is missing, disabled, at another revision or in another environment than
   this build's `aps-environment`, call `adoptServerRevision` and fall into the existing
   `.register` path. Apply to the iPhone and the Watch.
5. **App: make the Settings retry real.** "Retry" forces the server read from step 4.
6. **Release note.** Add one line to `Apps/Shared/releases.json` for the day the fix ships, for
   example "Workout notifications come back by themselves if they stop."

## Acceptance

- Unit (app): with a Keychain record saying registered and a server reply of disabled, missing,
  another revision or another environment, the coordinator re-registers once and ends
  `.registered`; with a matching enabled reply it sends nothing further.
- Unit (server): each of the three disable sites stores its reason; re-registration clears it;
  the GET route never returns a token and returns 404 for an unknown installation.
- Migration rehearsal passes on a copy of the production schema.
- Pending, on device: after the fix ships through TestFlight, `--list-installations` shows an
  enabled iPhone production row after one app launch, and the next Hevy workout produces an
  iPhone notification.

## Open questions

- Whether the trigger in step 1 points to a second fault (for example a wrong environment being
  stored) that also needs fixing. Owner: implementer, after step 1.
- Separate fault seen while investigating, not in scope: on 4 October the server rejected six Hevy
  webhook deliveries between 13:39 and 13:57 BST with "header mismatch" while one delivery
  succeeded, suggesting a second Hevy webhook with an out-of-date secret.
