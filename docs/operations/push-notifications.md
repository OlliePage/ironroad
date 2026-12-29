# Completed-workout notification operations

This runbook operates Ironroad's completed-workout notifications on the
single-user Fly deployment. It does **not** authorise a deployment, Apple
Developer account change, secret rotation, or physical-device installation.
Those steps are labelled **OPERATOR TODO** and require a separate authorised
maintenance window.

**Current release, 2026-09-09 21:32 UTC:** PR #60 is merged at `8beeed06` and Fly
**v7** is live on the same canonical Ironroad Machine/volume. The exact image and
health/configuration receipt are recorded in
[that day's release record](2026-09-09-workout-slice-release.md)
and `/tmp/ironroad-physical-rollout/fly-deployment.json`. Immediate neutral XP and
300-second discovery are selected; **push remains disabled**. The APNs key is
deployed with push disabled, and both physical apps are installed. Registrations,
key scope and actual delivery remain unproved. Hevy recovery and
post-deploy readback are still being checked. Follow the
[current release record](2026-09-09-workout-slice-release.md), not historical
Simulator or pre-deploy observations, for those results. Configure the connection
only on iPhone; saves, changes and clears transfer automatically to Watch, which
then reads the server directly.

**Subsequent v8 release:** delivery is now enabled after both corrected physical
apps registered in sandbox on their exact topics. The image, volume and stored
September 4 result are retained. Real fresh-workout APNs delivery remains pending;
no historical delivery rows were fabricated. Use the release record for evidence.

The production boundary is deliberate:

- Completed Hevy workouts arrive by webhook or the workout slice's durable
  missed-workout discovery. There is no active-workout Live Activity.
- Each workout retains its saved XP policy. `immediateNeutral` finalizes on
  scoring; `energyEvidence` remains private while evidence is pending. The
  terminal transaction freezes one canonical receipt and, for each skill that
  actually increased, one final-level congratulations notice. When enabled, each
  notice has its own delivery per active registration. A 1→30 jump produces only
  the level-30 message; another skill gets a distinct notification.
- An Apple Health result made a day or more after the session ended is
  finished in full but never creates a delivery (`WorkoutOutcomeNotices`), so
  a missing push for an old one is not a fault. It waits unread in the inbox,
  and `GET /outcomes` hands it over after newer results.
- A Hevy workout's sentence counts the runs, rides and rows that came with it, as
  its row in the Log does. One that Apple Health sent first was paid and announced
  then, so the sentence leaves it out. A workout of nothing else gets a result that
  says so and no delivery, so a missing push for it is not a fault either. A
  level or a loot box that it brings is still announced.
- Schema-2 workout receipts distinguish raw XP from signed current Stats
  changes. Corrections from edits, deletions, dated mass or named rescoring
  share the existing inbox and seen boundary, with neutral “Stats updated”
  copy. They obey the level-notification preference and delivery-creation gate.
- APNs is transport, not authority. iPhone and Watch fetch the outcome by its
  event ID, deduplicate that ID, and acknowledge it only after canonical facts
  render.
- Initial migration ran with `PUSH_ENABLED=false`. After the two physical
  registrations passed, the canonical `game/deploy/fly.toml` was changed to `true` for the
  authorised delivery release. New/local server configuration still defaults
  to off; follow the release record for the actual live state.

Apple's current token-auth overview is
[Establishing a token-based connection to APNs](https://developer.apple.com/documentation/usernotifications/establishing-a-token-based-connection-to-apns).
Fly's stdin-based secret command is documented at
[`fly secrets import`](https://fly.io/docs/flyctl/secrets-import/).

## The rest alert, which no server sends

While a workout is logged in Ironroad, the iPhone or iPad sets one notification of its own
for the end of a rest: request `train.rest`, category `TRAIN_REST_OVER` (`RestAlert`,
`LocalRestAlert`). It needs no signal, no registration and no server, so it never appears in
the delivery tables, and a missing one is not an APNs fault.

- `LiveWorkoutStore` sets it as the app goes to the background with rest left, moves it with
  the rest, and takes it away when the app is back or the rest is gone. With the app in front
  there is none.
- The first rest asks for permission, by the same `requestPermissionFromUser()` as Settings, so
  a yes there also registers the device for the pushes below. After a no, the rest bar says so
  once and no alert is set.
- A tap opens the workout. The category is handled before every other: read as a push it would
  be looked up as a workout result and open the bell.

## Secrets and topics

The server requires three mutually distinct application credentials even when
push delivery is disabled:

| Name | Holder | Scope |
|---|---|---|
| `READ_API_KEY` | iPhone and Watch | Authenticated reads only |
| `APP_WRITE_API_KEY` | iPhone only | Body-mass readings, Energy finalisation, equipment, and notification preferences |
| `NOTIFICATION_WRITE_API_KEY` | iPhone and Watch | Push registration/disable, reading that registration back, the device's time zone, and seen receipts only |

Each player's Watch also has a key of its own (`irw1_…`). It is not a Fly secret: the server
makes it when the iPhone asks, and keeps only its fingerprint. It opens a short list of game
actions ([the design](../superpowers/specs/2026-12-26-watch-key-design.md)).

Of these three, only `NOTIFICATION_WRITE_API_KEY` may accompany `READ_API_KEY` in the
WatchConnectivity configuration. Never copy `APP_WRITE_API_KEY`, an APNs
device token, `HEVY_API_KEY`, `HEVY_WEBHOOK_SECRET`, or Apple signing material
to Watch.

The APNs provider uses these exact Fly secret names:

- `APNS_TEAM_ID`
- `APNS_KEY_ID`
- `APNS_PRIVATE_KEY_BASE64`

The application and provider must agree on both environment and topic:

| Build/registration | APNs host | Topic |
|---|---|---|
| Debug, `aps-environment=development` | sandbox | `uk.co.ollie.ironroad` (iPhone) |
| Debug, `aps-environment=development` | sandbox | `uk.co.ollie.ironroad.watch` (Watch) |
| Release, `aps-environment=production` | production | `uk.co.ollie.ironroad` (iPhone) |
| Release, `aps-environment=production` | production | `uk.co.ollie.ironroad.watch` (Watch) |

The client derives `sandbox` or `production` from its signed
`aps-environment`; operators never type that value into Settings. A token from
one environment is invalid in the other.

New Apple APNs keys may be environment-scoped. For the initial device proof,
create one key that the Apple portal explicitly shows as authorised for the
**sandbox environment and both topics**. Before a production-signed rollout,
replace it with one explicitly authorised for the **production environment and
both topics**. If the portal cannot grant one key access to both topics, stop:
the current single-key server configuration does not support that account
shape. Do not mix sandbox and production registrations while an
environment-scoped key is installed.

## 1. OPERATOR TODO — enable both App IDs and sign real devices

1. In Apple Developer Certificates, Identifiers & Profiles, select each
   explicit App ID and enable Push Notifications:

   - `uk.co.ollie.ironroad`
   - `uk.co.ollie.ironroad.watch`

2. Open the generated Xcode project. For the `Ironroad` and `IronroadWatch`
   targets, choose the intended team and keep automatic signing enabled. The
   repo already declares the Push Notifications entitlement independently for
   each target; the iPhone target's existing HealthKit entitlements must remain
   present.
   Include the phone's embedded `IronroadNotificationService` and
   `IronroadNotificationContent` products with matching team, version and
   provisioning. They bundle the fifteen skill icons; the content extension also
   carries the pixel font. Neither extension holds connection credentials.
3. Connect and trust a physical iPhone and its paired Apple Watch. Select the
   phone as the run destination and allow Xcode to create/install fresh
   automatic development profiles after the capability change. A profile
   created before Push Notifications was enabled is not sufficient.
4. Install a normal Debug build and its embedded Watch app. Do not use a
   `CODE_SIGNING_ALLOWED=NO` artifact: unsigned compile gates cannot prove
   Keychain or push entitlements.
   After installation, configure Ironroad on iPhone and verify automatic Watch
   transfer below. Apple controls provisioning and notification routing between
   paired devices; later Watch server reads do not require a nearby iPhone.
5. Inspect the final signed products locally; do not retain the full profile
   output in tickets or logs:

   ```sh
   codesign -d --entitlements :- '<path-to-built-Ironroad.app>' 2>/dev/null \
     | plutil -extract aps-environment raw -o - -
   codesign -d --entitlements :- '<path-to-built-Watch/Ironroad.app>' 2>/dev/null \
     | plutil -extract aps-environment raw -o - -
   ```

   Both values must be `development` for the sandbox proof. Also confirm the
   phone output still contains the existing HealthKit entitlements, and that the
   Watch output has `com.apple.developer.healthkit` and no background delivery.

## 2. OPERATOR TODO — create and stage credentials without echo

For the September 9 workout-slice candidate, all six existing application secret
names are already deployed. Preserve those credentials; stage only the three
missing APNs values unless a separate rotation is authorised. The full bootstrap
recipe below is for a deployment that still needs its application write keys.

Create or download one APNs token-auth `.p8` key only through the Apple
Developer portal. Record its Key ID and the Team ID in the password manager.
Apple shows the `.p8` private key once; never paste it into a shell command,
terminal output, issue, screenshot, or repository.

The following preparation keeps values out of shell history and process
arguments. It generates distinct 256-bit app credentials, reads Apple IDs
silently, and base64-encodes the key from a file without printing it. Use an
absolute `.p8` path in the prompt.

```sh
set +x
umask 077
ops_notification_dir="$(mktemp -d "${TMPDIR:-/tmp}/ironroad-push.XXXXXX")"
chmod 700 "$ops_notification_dir"
ops_secret_file="$ops_notification_dir/fly-secrets.env"
ops_app_key_file="$ops_notification_dir/app-write.key"
ops_notification_key_file="$ops_notification_dir/notification-write.key"

openssl rand -hex 32 > "$ops_app_key_file"
openssl rand -hex 32 > "$ops_notification_key_file"
read -rsp 'APNS_TEAM_ID: ' ops_team_id; printf '\n'
read -rsp 'APNS_KEY_ID: ' ops_key_id; printf '\n'
read -rp 'Absolute path to AuthKey_*.p8: ' ops_p8_path
test -f "$ops_p8_path"

printf 'APP_WRITE_API_KEY=' > "$ops_secret_file"
tr -d '\n' < "$ops_app_key_file" >> "$ops_secret_file"
printf '\nNOTIFICATION_WRITE_API_KEY=' >> "$ops_secret_file"
tr -d '\n' < "$ops_notification_key_file" >> "$ops_secret_file"
printf '\nAPNS_TEAM_ID=%s\nAPNS_KEY_ID=%s\n' \
  "$ops_team_id" "$ops_key_id" >> "$ops_secret_file"
printf 'APNS_PRIVATE_KEY_BASE64=' >> "$ops_secret_file"
base64 < "$ops_p8_path" | tr -d '\n' >> "$ops_secret_file"
printf '\n' >> "$ops_secret_file"
unset ops_team_id ops_key_id ops_p8_path
```

Confirm the file has exactly the five **names** below without printing its
values. This check emits only field names:

```sh
cut -d= -f1 "$ops_secret_file"
```

Expected:

```text
APP_WRITE_API_KEY
NOTIFICATION_WRITE_API_KEY
APNS_TEAM_ID
APNS_KEY_ID
APNS_PRIVATE_KEY_BASE64
```

Stage from stdin. Staging defers the Machine update until the authorised
deploy; omit `--stage` only during the maintenance window described below.

```sh
fly secrets import --app ironroad --stage < "$ops_secret_file"
fly secrets list --app ironroad
```

`fly secrets list` must show names/digests only. After the new values have been
saved in the password manager, remove the temporary files by their resolved
paths and clear the variables:

```sh
rm -f -- "$ops_secret_file" "$ops_app_key_file" "$ops_notification_key_file"
rmdir -- "$ops_notification_dir"
unset ops_secret_file ops_app_key_file ops_notification_key_file ops_notification_dir
```

Never run `fly secrets set NAME=<secret>` for these values: shell history and
the process list are the wrong transport.

## 3. Automated preflight and API verification

Run the repository gates from a clean reviewed commit before an authorised
deployment:

```sh
swift test --package-path game
xcodegen generate
git diff --exit-code -- app/Ironroad.xcodeproj
make -C tools app-check-full
xcodebuild -project app/Ironroad.xcodeproj -scheme Ironroad \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project app/Ironroad.xcodeproj -scheme IronroadWatch \
  -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
swift build --package-path game -c release --product ironroad-server
docker build -t ironroad-server:local .
git diff --check
```

After deploying the routes with push disabled, load the four verification
values silently. The script stores authentication headers only in a temporary
mode-600 directory, never prints them, performs no successful mutation, and
never sends a fake token to APNs. On a Mac, type `bash` first: in zsh these
prompts fail and leave the keys empty.

```sh
export IRONROAD_SERVER_URL='https://ironroad.fly.dev'
read -rsp 'READ_API_KEY: ' READ_API_KEY; printf '\n'; export READ_API_KEY
read -rsp 'APP_WRITE_API_KEY: ' APP_WRITE_API_KEY; printf '\n'; export APP_WRITE_API_KEY
read -rsp 'NOTIFICATION_WRITE_API_KEY: ' NOTIFICATION_WRITE_API_KEY; printf '\n'; export NOTIFICATION_WRITE_API_KEY
./tools/scripts/verify-notifications.sh
unset READ_API_KEY APP_WRITE_API_KEY NOTIFICATION_WRITE_API_KEY IRONROAD_SERVER_URL
```

On a fresh migration the verifier requires revision-1 all-enabled default
preferences. After the user has deliberately changed preferences, set
`EXPECT_DEFAULT_NOTIFICATION_PREFERENCES=0`; the shape and auth checks still
run.

## 4. Simulator fixture routing

Simulator injection proves system category/route handling and safe fallback;
it does not contact APNs and is not evidence of provider delivery. Install and
launch the app first, resolve each booted device's literal UDID with
`xcrun simctl list devices booted`, then run:

```sh
xcrun simctl push '<iphone-udid>' uk.co.ollie.ironroad \
  app/sources/Fixtures/Notifications/workout-summary.apns
xcrun simctl push '<iphone-udid>' uk.co.ollie.ironroad \
  app/sources/Fixtures/Notifications/chest-level-30.apns
xcrun simctl push '<iphone-udid>' uk.co.ollie.ironroad \
  app/sources/Fixtures/Notifications/triceps-level-2.apns
xcrun simctl push '<iphone-udid>' uk.co.ollie.ironroad \
  app/sources/Fixtures/Notifications/zero-xp.apns
xcrun simctl push '<iphone-udid>' uk.co.ollie.ironroad \
  app/sources/Fixtures/Notifications/malformed-metadata.apns
xcrun simctl push '<iphone-udid>' uk.co.ollie.ironroad \
  app/sources/Fixtures/Notifications/unknown-event.apns
```

The Watch fixtures omit the iPhone-only mutable-content flag:

```sh
xcrun simctl push '<watch-udid>' uk.co.ollie.ironroad.watch \
  app/sources/Fixtures/Notifications/chest-level-30-watch.apns
xcrun simctl push '<watch-udid>' uk.co.ollie.ironroad.watch \
  app/sources/Fixtures/Notifications/triceps-level-2-watch.apns
xcrun simctl push '<watch-udid>' uk.co.ollie.ironroad.watch \
  app/sources/Fixtures/Notifications/malformed-metadata.apns
```

One screen test of the Watch waits for such a message:
`WatchCelebrationHostAcceptanceTests/testNativeNotificationHostRetainsItsFrozenCopyWhileScrolling`,
on a 40 or 45 mm Watch, and only when `TEST_RUNNER_IRONROAD_WATCH_PUSH=1` is set for
`xcodebuild`. When its log says `WATCH_CELEBRATION_NATIVE_PUSH_READY`, send it
within 45 seconds a copy of `chest-level-30-watch.apns` with event
`evt_00000000000000000000000000000051`, icon `skill.conditioning`, notification
`evt_00000000000000000000000000000051.level.conditioning`, level 61 and the text "Your
Conditioning level is now 61." Without it the test fails with
`NATIVE_IRONROAD_LONG_LOOK_MISSING`. It keeps a picture of the notification's foot: look
at that for the text. Do not save the copy in `app/sources/Fixtures/Notifications`: the server's
image is made from that folder too, and the next upload would ask for a new server first.

Capture Chest and Triceps as separate messages. Both route to the same canonical
workout event, while their notification/collapse identities differ. The old
`multi-level-bench` fixtures remain legacy plain-text fallback controls. Malformed
metadata must open the safe inbox without acknowledging an injected event ID.

Valid metadata routes by event ID and fetches canonical server facts when the
fixture ID exists. Unknown or offline events show bounded fallback copy.
Malformed metadata opens the safe inbox and must not write a seen receipt.
With iPhone foregrounded, the system banner is suppressed and canonical skill
messages queue in parchment banners. Dismissing the current banner exposes the
next skill. There are no Continue/Skip/action rows on notification cards, and the
native level-up category registers no custom action. Ordinary system tap opens
the canonical result; ordinary dismissal cannot create a receipt. The Watch app
shows separate scrollable cards above the complete receipt, with native sheet X.

The strict native preview requires `level_up_version: 1`, a whitelisted
`icon_token`, integer `final_level` in 1…99 and
`notification_id = event_id + ".level." + skill`. It never updates Stats or seen
state. iOS adds local attachment art in its service extension and parchment in its
content extension; Watch uses its category notification scene. Apple owns compact
chrome and paired-device routing, so inspect actual screenshots rather than
counting a successful `simctl push` as proof that art appeared.

### Phone inbox recovery (W2 client)

Launch, resume and an explicit inbox refresh can discover terminal outcomes even
when push is disabled or notification permission is denied. The W2 client queues
canonical results without replacing a visible banner or detail. A new canonical
result also refreshes the current root's Stats. The integrated single app owns
the active refresh cadence and shared Stats/history services in its existing shell.

The client records a pending seen receipt on disk after canonical content
renders, before sending its acknowledgement. If the request fails, a later
refresh retries it even after the view disappears or the app restarts. This
does not award XP again or require another celebration. The inbox reports receipt
sync failures separately from outcome-read failures, including when rows are
already visible. A full first page whose receipts cannot be sent is a backlog,
not evidence that there are no later outcomes.

Pending receipt IDs belong to the saved endpoint/read-key scope. Repairing only
the notification-write key keeps that scope and retries through the new client
on refresh. Changing the endpoint or read key clears visible state and isolates
the old scope's pending receipts; they must never be sent to the new connection.
Late requests and old view callbacks cannot acknowledge the new scope's events.

If local receipt storage is unreadable or cannot be written, retain the file and
report the error. Do not delete it as a routine retry step. An unpersisted render
may be shown again after a crash; the server still retains its unseen result.
These are client recovery semantics, with no new key, entitlement or deployment
step. Simulator evidence does not replace the physical APNs proof below.

#### Repeatable local QA outcome acceptance

`IronroadWorkoutOutcomeAcceptanceTests.testRealWorkoutSkipAndStoredLevelActionReachStats`
exercises the real Settings setup-code flow, webhook, canonical outcome, the way
from the result to Stats and the server seen receipt. A workout that wins something
leads to its chest first, so only a run without one presses that result's stored View
levels action. The correction's, after the workout is deleted, is pressed in every run.
[The QA rig](qa-rig.md) describes the whole run; the test's name is older than the
screens it drives. One command does it all:
`python3 tools/qa/check_train.py journeys testRealWorkoutSkipAndStoredLevelActionReachStats`. By hand:

1. Use a **dedicated disposable iPhone Simulator with no personal Ironroad
   profile**, and build from a checkout without `Secrets/worlds.json` (the built
   app must contain no `BundledWorlds.json`). The test launches the normal app
   before saving its QA connection.
   Follow the [QA rig walkthrough](qa-rig.md#walkthrough) for fresh credentials,
   localhost TLS and trusting the certificate on that Simulator's literal UDID.
   Use a fresh disposable `QA_DATA_DIR`; keep its `qa.env` private instead of
   printing it. Set `QA_SERVER_URL` to its HTTPS loopback address and start
   `ironroad-qa-server` with `WORKOUT_XP_FINALIZATION_POLICY=immediateNeutral`
   and `PUSH_ENABLED=false`. No personal or Fly server belongs in this test.
2. Prepare the committed `tools/qa/fixtures/full-body-a.json` through the existing
   [QA stash routes](qa-rig.md#the-dev-routes). Read `GET /dev/clock`; copy the
   workout with a fresh lowercase UUID, set `end_time` to that QA instant in
   whole-second ISO 8601, and shift `start_time` to preserve its duration. Keep
   every other field unchanged, as `FixtureReplay.rewrite` does. Save the new
   ID as `W2_WORKOUT_ID`. `PUT /dev/hevy/exercise-templates` with the committed
   `tools/qa/fixtures/exercise-templates.json` array, then `POST /dev/hevy/workouts`
   with the copied workout document; both must return 200. These routes use
   `Authorization: <HEVY_WEBHOOK_SECRET>` verbatim. Stash only: `ironroad-qa send`
   also fires the webhook, which this test must fire itself after Settings saves.
3. With the read key, confirm `/skills` starts at total level 15 and
   `/outcomes?state=unseen&limit=20` returns no rows and `unseenCount: 0`.
   A previous accepted workout needs a fresh disposable database and fixture
   before another run; acknowledging its outcome does not restore this baseline.

Set `W2_PHONE_UDID` to the dedicated Simulator and run the following from the
repository root, using that rig's generated `qa.env` without key overrides.
The existing production [setup-code generator](../../tools/connection/setup_code.py)
produces the same `IRONROAD1.` format the app accepts; its output is captured
directly into the runner environment. All seven variables below are required.
Xcode forwards them after removing `TEST_RUNNER_`; an unconfigured test skips,
and partial configuration fails.

```sh
set +x
umask 077
. "$QA_DATA_DIR/qa.env"
export TEST_RUNNER_IRONROAD_OUTCOME_ACCEPTANCE_URL="$QA_SERVER_URL"
export TEST_RUNNER_IRONROAD_OUTCOME_ACCEPTANCE_READ_KEY="$READ_API_KEY"
export TEST_RUNNER_IRONROAD_OUTCOME_ACCEPTANCE_WRITE_KEY="$APP_WRITE_API_KEY"
export TEST_RUNNER_IRONROAD_OUTCOME_ACCEPTANCE_NOTIFICATION_WRITE_KEY="$NOTIFICATION_WRITE_API_KEY"
export TEST_RUNNER_IRONROAD_OUTCOME_ACCEPTANCE_WEBHOOK_SECRET="$HEVY_WEBHOOK_SECRET"
export TEST_RUNNER_IRONROAD_OUTCOME_ACCEPTANCE_WORKOUT_ID="$W2_WORKOUT_ID"
export TEST_RUNNER_IRONROAD_OUTCOME_ACCEPTANCE_SETUP_CODE="$(python3 tools/connection/setup_code.py \
  --env "$QA_DATA_DIR/qa.env" --url "$QA_SERVER_URL")"
W2_ACCEPTANCE_ARTIFACTS="$(mktemp -d /tmp/ironroad-outcome-acceptance.XXXXXX)"
xcodebuild -project app/Ironroad.xcodeproj -scheme Ironroad -configuration Debug \
  -destination "platform=iOS Simulator,id=$W2_PHONE_UDID" \
  -derivedDataPath "$W2_ACCEPTANCE_ARTIFACTS/DerivedData" \
  -resultBundlePath "$W2_ACCEPTANCE_ARTIFACTS/Outcome.xcresult" \
  -parallel-testing-enabled NO -jobs 2 \
  -only-testing:IronroadUITests/IronroadWorkoutOutcomeAcceptanceTests/testRealWorkoutSkipAndStoredLevelActionReachStats \
  test > "$W2_ACCEPTANCE_ARTIFACTS/runner.log" 2>&1
```

Use the signed Simulator test build; an unsigned compile is not this proof.
Require an executed pass, not a skipped test. The test sends
`POST /webhooks/hevy` with `{"workoutId":"<stashed-id>"}`, checks one terminal
outcome with positive XP and stored `VIEW_LEVELS`, resumes the app, opens the
result and goes on to Stats, which must be in front and match the canonical total,
and waits for `seenAt`. It attaches the outcome and Stats screens plus redacted
hierarchies; the picture of Stats is named after the way it was opened.

Keep the runner log and result bundle inside the private directory. XCTest's
`Type` events can contain the entire setup code even though Settings screenshot
and hierarchy attachments are suppressed. Do not print raw logs or share the
bundle; extract reviewed, credential-free evidence only. This local pass proves
the actual screen interactions. W9 owns physical APNs delivery.

## 5. Additive migration with push disabled; verify live results

The v7 deployment is complete with push disabled; its authenticated data checks
are still being recorded. Do not redeploy just to repeat this checklist. For a
future update, follow `docs/operations/production-runbook.md` for snapshot,
migration rehearsal, one-Machine topology, deploy and rollback discipline.
For an initial migration or deliberately muted maintenance window, deploy with
`PUSH_ENABLED=false` explicitly; do not assume the canonical configuration is
still muted after the successful registration gate. Preserve the required
`APP_WRITE_API_KEY` and `NOTIFICATION_WRITE_API_KEY` secrets.

After the authorised deployment, keep all APNs delivery off while verifying:

1. `/health` is 200 and `tools/scripts/verify-notifications.sh` passes.
2. Existing total level, workout history, Energy, and equipment match the
   pre-deploy snapshot.
3. Under `immediateNeutral`, a controlled new webhook commits one terminal
   outcome and unseen receipt in the scoring transaction. Under `energyEvidence`,
   the pending shell stays private until matching evidence or its deadline.
4. Each raised skill has one frozen `workout_level_up_notice`; XP and the parent
   `game_event`/`event_receipt` remain singular. Zero-level outcomes keep their
   ordinary summary behavior. v36 preserves existing legacy deliveries without
   retroactively expanding them.
5. Push disabled produces no new rows in `push_delivery`,
   `level_up_push_delivery` or `correction_push_delivery`.

Do not enable push until these assertions and the snapshot-backed rollback
point are recorded.

## 6. OPERATOR TODO — enable sandbox APNs and register both devices

### Connect the Watch before enabling delivery

Automatic iPhone configuration and independent Watch reads have passed signed
Simulator checks. Physical proof remains separately recorded in the release
record. The [current parity contract](../superpowers/plans/2026-09-09-watch-phone-parity.md)
supersedes manual Watch entry and optional configuration ownership.
Saving a production client credential remains a **PRODUCTION MUTATION** under
the authorised maintenance window in `production-runbook.md`; a disposable local
QA profile can exercise the same controls without changing production.

1. On iPhone, open Ironroad **Settings**, enter or paste the intended connection
   and save it. The permanent origin for this release is
   `https://ironroad.fly.dev`. Preserve the deployed read, app-write and
   notification-write keys; never place Hevy or APNs provider keys in the app.
2. Open the paired Watch app. Verify automatic adoption of the iPhone connection
   and successful direct Stats/history reads. No manual Watch strings, setup code
   or opt-in transfer action is required. Read and notification-write access cross
   to Watch, with the Watch's own narrow key; app-write access stays on iPhone.
3. Verify phone changes and clears transfer automatically when connectivity is
   available. A temporary transport outage retains the last delivered saved
   connection; it is not evidence that a new change has arrived.
4. With the iPhone away, refresh on Watch and reopen a stored workout result.
   Confirm fresh direct reads and canonical facts. Initial configuration transfer
   requires the pair; ordinary Watch use does not require a nearby phone.

### Allow alerts and verify registration

Apply the APNs secrets from section 2, then set `PUSH_ENABLED=true` only in the
authorised window. Confirm the installed Debug builds report sandbox and these
two exact topics. On Watch, open **Settings → Notifications**, tap **Enable
alerts** and allow the system request. If registration needs attention, check the
iPhone connection and its automatic Watch transfer, then use **Retry
registration**. Permission is user-initiated; after denial, change it in system notification settings instead of repeatedly
prompting. Server reads remain usable with alerts disabled. The iPhone follows
its own Settings permission and registration flow.

The server machine has no `sqlite3` program. List the registrations with the
read-only helper instead, from the Mac that has the
[one-time setup for update notices](app-updates.md#one-time-setup-for-update-acknowledgements):

```sh
python3 tools/scripts/update_push.py --list-installations
```

The list never reads or prints a token. The devices that are on come first,
each as platform, installation ID and environment. Expect one `ios` line and one
`watchos` line, both `sandbox`. A row is listed only when its topic is exactly
`uk.co.ollie.ironroad` (iPhone) or `uk.co.ollie.ironroad.watch` (Watch). A
Watch-only proof requires its own row; a phone registration is not a
prerequisite for Watch server reads or registration. The automatic iPhone
configuration context's credential fields are `serverURL`, `readKey`, and
`notificationWriteKey`. Inspect field presence locally (or stop at a debugger
before decode); record only the names. Prove `appWriteKey` and any token field
are absent. The automated boundary is also pinned by
`NotificationInstallationTests.testWatchNotificationProfileExcludesAppWriteKeyAndTokens`.

If a device is missing from those lines, look further down the same list, where
each line that begins with `off` says when and why a device was switched off, the
latest first:

```text
off ios 01234567-89ab-cdef-0123-456789abcdef production revision=6 reason=apns_invalid_token since=2026-10-02T18:00:05Z
```

The time is UTC. The reason is `apns_invalid_token` (Apple rejected the token),
`token_reassigned` (another installation registered the same token, for this
player or another), `app_request` (the app asked, because notifications are off on
that device) or `signed_out` (the player signed in or out; a device they still use
registers again by itself).
`not-recorded` means it was switched off before migration v80 began recording
the reason. If the server has not had v80 yet, the list ends with a note that
says so.

`GET /devices/{installationID}/push?platform=ios|watchos` gives one device its
own state, environment, revision and reason, under the notification-write key
and never with its token. The iPhone and Watch apps ask when they come to the
foreground, not in the background, and stop once the server has answered or has
just accepted a registration. Retry in Settings asks again. They register again
when the answer is not what they believe.

The server's log shows both, so it tells whether the check has worked since an
update. `A device asked about its push registration` gives the installation ID,
the platform and what the server holds for it: `held` is `on`, `off` or `none`,
with the revision, and the reason if the device was switched off. `Device push
registration updated` follows when an app has registered. Neither line has a
token in it.

## 7. Redacted delivery and dead-letter inspection

Provider logs deliberately contain event/delivery IDs but no credentials,
device token, request path/body, APNs private key, or raw provider error.

```sh
fly logs --app ironroad --no-tail \
  | rg 'push-delivery|Push delivery|deliveryID|eventID'
```

Read the queues themselves only on a copy of the database restored from a
snapshot, as in [the snapshot rehearsal](production-runbook.md#rehearsal-using-the-fly-snapshot).
The server machine has no `sqlite3` program, and its live database file must not
be copied. A copy shows the queues as they were when the snapshot was taken.
Select only allowlisted columns. Never use `SELECT *` on
`device_push_registration`, because its `token` column is secret.

There are nine queues, one for each kind of notification
(`SQLiteNotificationEventKind.deliveryTable`), and monitoring's dead-letter
signal counts all of them. The notices lost when Apple refuses a device's
address count as one for each registration of that device; every other failure
counts singly. Inspect the ones the failure could be in:
`push_delivery` contains ordinary/legacy workout messages,
`level_up_push_delivery` contains new per-skill congratulations, and
`correction_push_delivery` contains neutral corrections. The per-skill queue freezes its independent APNs ID,
collapse ID and preview at creation; retries do not recalculate copy from current
Stats. Disabling level-up preferences preserves independently enabled summary
fallback; it never sends both paths for the same new workout.

An `accepted` row means APNs took the push, not that a phone showed it. APNs
stores only one undelivered notification per app per device, so of several
level-ups sent while a phone is out of reach, usually only the last arrives.
Each iPhone level-up alert therefore lists every notice of its workout
(`level_ups`), and the notification service extension schedules the others ten
seconds later under their own `apns-collapse-id` values, cancelling each one
whose push arrives first. Copies due between 22:00 and 06:00 wait until 06:00.
The Watch app has no such extension, so it can still lose siblings this way.

```sh
# The restored copy on your own machine, never the live file.
copy=/absolute/path/to/the-copy.rehearsal.sqlite

sqlite3 -readonly "$copy" \
  "SELECT event_id, platform, state, attempts, provider_status, failure_kind, failure_reason, datetime(created_at, 'unixepoch') AS created_utc, datetime(completed_at, 'unixepoch') AS completed_utc FROM push_delivery ORDER BY created_at DESC LIMIT 20;"

sqlite3 -readonly "$copy" \
  "SELECT event_id, platform, attempts, provider_status, failure_kind, failure_reason, datetime(completed_at, 'unixepoch') AS completed_utc FROM push_delivery WHERE state = 'dead_letter' ORDER BY completed_at DESC LIMIT 20;"

sqlite3 -readonly "$copy" \
  "SELECT notification_id, platform, state, attempts, provider_status, failure_kind, failure_reason, datetime(created_at, 'unixepoch') AS created_utc FROM level_up_push_delivery ORDER BY created_at DESC LIMIT 20;"
```

`failure_reason` is a bounded internal classification such as
`apns_invalid_token`, never Apple's raw body. Stop and disable push if any log
or selected field contains a credential-shaped value or token-like hex.

## 8. OPERATOR TODO — real closed-app workout proof

With normally signed builds on the physical pair and both apps closed:

1. Finish one real workout in Hevy and record its workout ID privately.
2. Confirm the stored XP policy: immediate neutral finalises without a phone;
   evidence-policy workouts remain private until evidence or their deadline.
3. Compare stored notices to the actually raised skills: one final-level message
   each, even when one skill crosses many levels, with distinct notification IDs.
4. Observe each delivered skill message on the device Apple chooses. Check both
   registrations separately; visual timing and paired routing belong to the OS.
5. Inspect compact/expanded phone and Watch art at their actual sizes. Cards show
   only that skill's icon, congratulations and final level, without custom controls.
6. Use ordinary dismissal, then tap another notice and confirm the exact canonical
   outcome and workout drill-down. Dismissal alone must not mark an unseen result.
7. Confirm the receipt becomes seen once on both clients.
8. Replay both Hevy webhook and Energy submission; prove no second award,
   event, presentation, receipt, or per-registration delivery appears.
9. Block provider networking for one controlled terminal fixture, restore it,
   and prove the queued delivery resumes without rescoring or regenerated copy.

Record the Fly release/migration, device and OS versions, event ID, redacted
delivery states, before/after total level, and screenshots of the system alert,
iPhone reveal, and Watch reveal. Never capture keys or tokens.

### Additional OPERATOR TODO — Watch without the iPhone connection

After the authorised installation/setup above, give Watch its own working Wi-Fi
or cellular connection and turn the iPhone off for this proof. Do not unpair or
change Apple provisioning. Record the network and phone-power conditions.

1. First save the connection in normal iPhone Settings and verify automatic
   Watch adoption while the pair can communicate. Then turn the phone off and
   open Stats, Workouts and Results on Watch. Relaunch Watch and repeat; never
   enter a setup code, URL or credential on Watch.
2. With alerts disabled, verify Refresh still discovers a newly imported workout
   and its actual Stats. Distinguish the Watch's successful read from the displayed
   server Hevy-check/import times.
3. Briefly disconnect Watch networking: saved Stats/workouts must remain labelled
   as saved data. Restore its connection and retry successfully.
4. After enabling/registering Watch alerts in section 6, finish a controlled real
   workout and inspect the separate skill messages. Use ordinary system tap to
   open the canonical result; if a connection fails, use its native **Connection**
   or **Retry** action and recover on Watch.

Keep read/relaunch/offline evidence separate from physical APNs evidence. Apple
owns routing and delivery timing; neither a Simulator push nor a successful read
proves physical delivery. All four checks remain pending for this candidate.

## 9. Rotation and invalidation

### Application credentials

Generate `APP_WRITE_API_KEY` and `NOTIFICATION_WRITE_API_KEY` independently with
`openssl rand -hex 32`; never reuse or derive one from the other.

- Rotate `APP_WRITE_API_KEY` on Fly, restart, then update the iPhone promptly.
  This also ends every Watch key made with the old value. The iPhone asks for a new
  one by itself and passes it on; until then the Watch still reads, and keeps
  whatever it has not sent.
- Rotate `NOTIFICATION_WRITE_API_KEY` on Fly, restart, and save the new value
  only in iPhone Settings. Verify its versioned configuration arrives
  automatically on Watch. The older local-owned/opt-in setup policy is
  superseded; there is no native Watch key-edit flow.
  Registration and seen writes will fail safely during the short handoff;
  outcome reads and XP continue.
- Run `tools/scripts/verify-notifications.sh` with the new values. Do not retire the
  password-manager record until phone and Watch have both re-registered.

There is currently no dual-key overlap. Treat each rotation as a brief
maintenance window, not a transparent change.

### APNs signing key

Create the replacement key first. Stage `APNS_KEY_ID` and
`APNS_PRIVATE_KEY_BASE64` together, restart the server so both APNs pools are
recreated, and prove an accepted delivery in the intended environment. Revoke
the old key in Apple Developer only after that proof. If compromise is
suspected, disable push first, revoke immediately, then install a replacement.

### Device token invalidation

APNs invalid-token responses disable only the exact registration revision that
failed; a stale leased failure cannot disable a rotated token. Never copy,
query, or manually repair token blobs. Open the affected app and confirm OS
permission remains allowed: the app asks the server what it holds and registers
its current token again. The Settings retry action does the same at once. If the
user has denied permission, do not prompt again: outcomes remain in the
authenticated inbox and progression continues.

## 10. Emergency rollback — delivery off, data intact

The fastest rollback is to override the non-secret flag through stdin:

```sh
printf 'PUSH_ENABLED=false\n' | fly secrets import --app ironroad
```

This restarts the Machine with no APNs worker and prevents new terminal
transactions from creating delivery intents. It does **not** roll back schema,
XP, Energy, events, presentations, receipts, registrations, or preferences.
Already queued deliveries remain durable but paused. Outcomes terminalised
while the flag is false remain readable in the inbox but intentionally receive
no retroactive delivery row.

Confirm `/health`, outcome reads, XP totals, Energy, and equipment after the
restart. Leave the override in place until the fault is understood. To restore
delivery, deploy a reviewed configuration with `PUSH_ENABLED=true`, remove the
override deliberately, and repeat the sandbox/production topic and redacted
delivery checks. Do not downgrade the database or deploy a pre-v9 binary.
