# Live Workout Outcomes and Notifications — Product and Technical Design

**Date:** 2026-09-02

**Status:** Approved product/technical direction. The Phase 1 companion is ready on committed MVP baseline `e163c3d`. Reward reveal and HealthKit ingestion remain later workstreams with explicit prerequisites below.

**Implementation branch:** create `codex/live-workout-notifications` from a primary branch containing `e163c3d` when work begins.

**Companion plan:** `docs/superpowers/plans/2026-09-02-live-workout-notifications.md`

**Binding product sources:** `fitness-xp-app-spec.md`, especially Notifications, Drops, Screens, and Architecture; `design/Fitness XP Mockups.dc.html` sections `4a`–`4c`, `5c`, and `5e`.
**Platform references:** [APNs registration](https://developer.apple.com/documentation/usernotifications/registering-your-app-with-apns), [watchOS notification delivery](https://developer.apple.com/documentation/watchos-apps/enabling-and-receiving-notifications), [iPhone/Watch forwarding](https://developer.apple.com/documentation/watchos-apps/taking-advantage-of-notification-forwarding), [Watch presentation](https://developer.apple.com/documentation/watchos-apps/presenting-notifications-on-apple-watch), [APNs requests](https://developer.apple.com/documentation/usernotifications/sending-notification-requests-to-apns), [remote payloads](https://developer.apple.com/documentation/usernotifications/generating-a-remote-notification), and [HealthKit observer delivery](https://developer.apple.com/documentation/healthkit/executing-observer-queries).

## Plain-English outcome

Finishing a workout should feel like finishing a RuneScape activity, not like refreshing a spreadsheet.

For lifting, Hevy tells the Fly server that the workout is complete. The server scores it once, records the result, and sends one logical notification to the user's iPhone and Apple Watch. The notification says how much XP was earned and whether any skills levelled up. If the workout produced loot, it says that a sealed box is waiting but does not spoil what is inside. Opening the notification takes the user to a short, skippable reveal sequence: XP, level-ups, then the loot box. A pet is the rare climax of that sequence.

For Apple Health workouts, Fitness XP listens for new completed workouts through HealthKit. Apple does not expose a guaranteed “ring closed” webhook to third-party apps. HealthKit background delivery is a best-effort wake-up signal, so these outcomes use the same reveal system but are allowed to arrive later. Raw heart-rate, route, and HealthKit samples remain on the phone.

The durable outcome ledger, not APNs, is the source of truth. If a push is delayed, coalesced, or missed, the XP, level-up card, and unopened loot remain waiting in the app.

## Problem

The current product can score a Hevy workout through a webhook and can read the resulting skill and workout data on iPhone and watchOS. It cannot tell the user that anything happened unless they open the app and refresh it. That makes the most emotionally useful moment—the seconds after tapping “Finish” in the gym—feel dead.

A naive implementation would send APNs after the existing XP commit. That has a permanent-loss window: XP can commit, the process can crash before the push is recorded, and webhook recovery can then hit `DuplicateXPAppend` without recreating the missing notification. A second naive implementation would put the loot item in the push payload, defeating the established “drops are opened, not revealed” design.

## Goal

Create one durable, replayable “workout outcome” model that drives:

- one timely system notification at the best available device;
- a foreground in-app banner when Fitness XP is already open;
- a persistent queue of unseen outcomes;
- an iPhone and Apple Watch XP/level-up reveal;
- a sealed loot-box entry point that later reward work can populate without changing notification transport;
- the same eventual experience for supported HealthKit workouts without sending raw health data to the server.

## What “alive” means

The finished experience must satisfy all of these observable properties:

1. The user finishes a Hevy workout with Fitness XP closed and receives a notification without opening Fitness XP or asking it to poll Hevy.
2. The notification names the workout, whole XP earned, and the most important level-up state in concise system-native copy.
3. The user receives at most one visible notification for one workout, even when several skills level and both paired devices have tokens.
4. The same outcome is waiting inside the app even if APNs never displays the alert.
5. Tapping the notification opens that exact workout outcome, not merely the app's default tab.
6. An open app shows a game-styled banner rather than a second system banner.
7. Apple Watch shows a glanceable system notification. Opening it launches a native, short, skippable reveal sequence with appropriate haptics.
8. Loot is announced but remains sealed. Retrying, reopening, changing devices, or crashing can never reroll it.
9. A pet reveal is distinctive and memorable, but respects Reduce Motion and never blocks access to the ordinary workout log.
10. Denying notifications disables interruptions, not progression. XP and unseen outcomes continue to record.

## Goals

- Build on the existing Hevy webhook rather than introducing device-side Hevy polling.
- Persist outcome creation in the same SQLite transaction as append-only XP and workout history.
- Treat APNs as an at-least-once delivery channel and the server event feed as the durable queue.
- Register both the independent watch app and iPhone app with APNs and send the same logical notification to both topics, allowing the operating system to choose the best visible destination.
- Give the app exact server-computed before/after levels; clients do not reconstruct historical transitions from current totals.
- Keep lock-screen content small, private, and within normal system chrome.
- Keep all ordinary outcome animation under a few seconds and make every animation skippable.
- Add global, per-type notification preferences without pretending they override the operating system's permission state.
- Make every write and retry idempotent.

## Non-goals

- No mid-set or mid-workout XP. Hevy completion remains the lifting trigger.
- No app-side Hevy polling, background refresh loop, or direct Hevy credential on either device.
- No Live Activity. A completed workout is an event, not an ongoing activity.
- No critical-alert or time-sensitive-notification entitlement.
- No arbitrary custom animation in Apple's short-look notification. The system owns that surface.
- No loot-table probabilities, item balance, equipment bonuses, luck formula, lamp stacking rule, bag implementation, or pet art in Phase 1.
- No reveal of the exact loot item in a push payload.
- No retroactive notifications for workouts scored before the event-ledger migration.
- No revocation or recomputation of append-only XP when a HealthKit sample or Hevy workout is later edited or deleted.
- No social, account, or multi-user notification model. This remains a single-user deployment.

## Current-state evidence

| Area | Evidence in the current repository | Consequence |
|---|---|---|
| Hevy completion | `WebhookIngestService.receive` durably claims the workout and schedules `ScoringWorkoutProcessor.process` | The correct lifting trigger already exists and must remain server-side |
| Atomic score write | `SQLiteWorkoutScoreStore.commit(...workout:)` in `Sources/FitnessXPPersistence/SQLiteStores.swift` writes the award, XP rows, drill-down, and rolling bests inside one `database.writer.write` | Outcome and push intent belong inside this transaction |
| Crash recovery | `WebhookIngestService.process` treats `DuplicateXPAppend` as already processed after a crash between score commit and ingest completion | Sending APNs only after the commit can permanently lose the notification |
| Read API | `WebhookRouter.build` exposes authenticated `GET /skills`, `GET /workouts`, and `GET /workouts/:workoutID` | Outcomes can follow the established server-owned read path |
| Client refresh | `PhoneRootScreen` and `SkillGridViewModel` refresh on task/foreground; `SkillsAPIClient` only supports GET | There is no server-to-device wake-up, token registration, event feed, or acknowledgement |
| Watch sync | `ConnectionSettings` transfers only URL/key latest-state through `WCSession.updateApplicationContext` | WatchConnectivity is not a Fly-to-Watch push channel and is not a queued event ledger |
| Project capabilities | `project.yml` has no push capabilities, entitlements, background modes, or app test targets | Remote notification registration cannot currently succeed |
| App lifecycle | `FitnessXPApp` and `FitnessXPWatchApp` have no notification delegates | Foreground presentation and tap routing do not exist |
| Preferences | `SettingsScreen` only contains the server URL and access key | OS status and category preferences need explicit UI |
| Rewards | Inventory and Worn Equipment are honest empty-state shells; no drop table or persisted ownership exists | Notification transport must not invent loot |
| Skill count | `Skill.allCases` contains fifteen skills, including Forearms, while old prose still says fourteen in places | New contracts use the code's canonical fifteen-skill set |

## Platform facts that bind the design

| Platform fact | Product consequence |
|---|---|
| An iOS and watchOS app each receive their own device token and topic | Store each registration separately; never copy the iPhone token to the watch row |
| The watch target is independent (`WKRunsIndependentlyOfCompanionApp = true`) | Register both targets and send the same logical alert to both when both registrations exist |
| Apple normally presents a paired notification at the device most likely to have the user's attention | “One logical notification” can require two APNs requests but must share event identity and content |
| Visible remote notifications do not require the background-notification mode | Phase 1 does not enable silent/background push merely as a precaution |
| APNs delivery is not exactly once and can be delayed or coalesced | Never use delivery as the read/seen ledger; deduplicate on `eventID` in the app |
| Ordinary APNs payloads are limited to 4,096 bytes | Payload contains alert copy, schema version, event ID, and route only; detail is fetched |
| Apple Watch's short look is system-owned | Put character in the app icon, copy, long look, and opened-app reveal—not a fake custom lock-screen shell |
| HealthKit observer delivery wakes an app as a signal, then the app must query changes | Pair `HKObserverQuery` with an anchored query and persist the anchor; do not assume the callback contains the workout |
| HealthKit background server queries do not work in Simulator | HealthKit completion timing has a required real-device gate |

## Binding decisions

### 1. One canonical workout outcome

Every scored session may create exactly one `WorkoutOutcomePayload`. It contains the immutable score result, exact level transitions, and a reference to a sealed reward when the reward system exists. System notification copy, the in-app banner, the outcome inbox, and watch reveal all consume this same payload.

The shared source of truth is `FitnessXPCore.WorkoutOutcomePayload`. `validateWorkoutOutcome(_:)` rejects malformed or internally inconsistent values at the persistence and decoding boundaries. No UI maintains its own list of level-ups.

### 2. XP now; loot later and sealed

XP and level transitions are visible immediately. The notification may say “A loot box is waiting,” but it never contains the item name, pet name, rarity, sprite, equipment stats, or roll.

When reward work lands, the server decides the drop during the same authoritative workout transaction and stores the result before any notification exists. `POST /drops/:dropID/open` changes only reveal/ownership state and returns the stored result. It never invokes randomness.

### 3. At most one notification per workout

One workout can cross many levels and earn a box, but it produces one logical alert. A deterministic precedence function chooses its headline:

1. milestone level-up;
2. ordinary level-up;
3. sealed loot ready;
4. ordinary XP summary;
5. zero-XP diagnostic.

Preferences can remove a candidate from this ladder. The first enabled candidate wins. If none is enabled, the outcome stays in the event feed with no APNs delivery rows.

### 4. The event feed is durable; APNs is a hint

An APNs `200` means Apple accepted the request, not that the user saw it. `seenAt` changes only when an app explicitly acknowledges a rendered outcome. APNs failure never rolls back XP, reruns scoring, or hides the outcome from the app.

### 5. One best device, two registrations

The server creates a delivery for every active, compatible iOS and watchOS installation. Both requests carry identical alert text and logical identifiers. Apple then chooses where to present the paired notification. If only one target is installed or registered, that target still works independently.

### 6. No background push dependency in Phase 1

The visible alert carries enough metadata to route after a tap. Detail is fetched after launch. The app also fetches unseen outcomes on foreground. Silent push is neither required nor enabled for Phase 1 because it is throttled and not a reliable queue.

### 7. A separate app-write credential

`READ_API_KEY` remains read-only. Device registration, preference writes, outcome acknowledgements, HealthKit submissions, and later loot-opening calls use a distinct `APP_WRITE_API_KEY`. Neither credential is ever the Hevy API key or Hevy webhook secret.

Both app credentials are stored using Keychain accessibility `AfterFirstUnlockThisDeviceOnly` and sent only to the configured HTTPS origin. The watch receives them through the existing paired-device configuration path.

### 8. Fifteen skills are canonical

`Skill.allCases` is the boundary authority: Chest, Back, Shoulders, Biceps, Triceps, Forearms, Quads, Hamstrings, Glutes, Calves, Core, Endurance, Conditioning, Flexibility, and Prayer. Outcome validation accepts each at most once and sorts by this order.

Future reward work therefore has fifteen possible skill pets, including Forearms. It must update stale fourteen-skill prose in `fitness-xp-app-spec.md` as part of its own workstream.

### 9. HealthKit stays on-device until it becomes a derived award

Raw samples, routes, heart-rate series, energy samples, and body mass do not leave the phone. The app may submit only this derived, bounded record after local scoring:

- stable HealthKit workout/sample UUID;
- source kind and scoring schema version;
- start/end time and user-facing activity label;
- per-skill earned XP result;
- optional non-sensitive diagnostic flags needed to explain skipped scoring.

The server validates and appends that derived award exactly once, then creates the same outcome/outbox rows used by Hevy. Traditional and functional strength workouts from HealthKit are excluded so a Hevy lifting session cannot earn twice merely because Hevy also wrote it to Apple Health.

### 10. Reveal animation is presentation, never state authority

Counters, sparks, tile flashes, haptics, and chest opening render facts already committed on the server. Cancelling or skipping animation changes no XP. `seenAt` means the summary rendered; `openedAt` means the server confirmed the stored reward reveal.

## End-to-end data flow

```text
LIFTING
Hevy Finish
    -> Hevy webhook to Fly
    -> fetch workout detail
    -> score once
    -> one SQLite transaction:
         XP + workout drill-down + rolling bests
         + immutable workout outcome + push intent
    -> retrying APNs outbox
    -> identical logical alert to iPhone topic and Watch topic
    -> Apple presents at the best destination
    -> tap -> GET exact outcome -> play reveal -> POST seen

HEALTHKIT (later phase)
Apple Health stores completed workout/sample
    -> HKObserverQuery wake-up signal
    -> anchored query reads unseen local samples
    -> score locally; raw samples remain on phone
    -> durable local submission queue
    -> POST derived award once
    -> same SQLite outcome + APNs path as lifting
```

## Shared wire contract

The exact Swift spelling can evolve during implementation, but the JSON keys and semantics below are binding for schema version 1.

```json
{
  "schemaVersion": 1,
  "id": "evt_01J7BENCHW1",
  "source": "hevy",
  "sourceWorkoutID": "w1",
  "workoutID": "w1",
  "workoutTitle": "Workout",
  "occurredAt": "2026-09-01T10:00:00Z",
  "totalXP": 452.329248746018,
  "totalLevelBefore": 15,
  "totalLevelAfter": 19,
  "skillAwards": [
    {
      "skill": "chest",
      "xpAwarded": 340.09717950828417,
      "totalXPBefore": 0,
      "totalXPAfter": 340.09717950828417,
      "levelBefore": 1,
      "levelAfter": 4
    },
    {
      "skill": "triceps",
      "xpAwarded": 112.23206923773378,
      "totalXPBefore": 0,
      "totalXPAfter": 112.23206923773378,
      "levelBefore": 1,
      "levelAfter": 2
    }
  ],
  "reward": null,
  "seenAt": null
}
```

Rules:

- `id` is an opaque stable event identifier. Clients never derive it.
- `(source, sourceWorkoutID, schemaVersion)` is the outcome-creation idempotency key.
- `workoutID` is present when an Adventure Log detail route exists.
- `skillAwards` contains only positive awarded skills, in `Skill.allCases` order.
- Levels derive from floored cumulative XP exactly as `SkillTotals.level` does.
- `totalXP` must reconcile with `sum(skillAwards.xpAwarded)` using `WorkoutHistoryConstants` tolerance.
- `totalLevelBefore` and `totalLevelAfter` cover all fifteen skills, including unaffected skills.
- `reward == null` means the reward system was not active for this outcome; it does not mean the client should invent an empty box.
- When reward work lands, an unopened outcome exposes only `{"state":"sealed","dropID":"…"}`. The opened representation is returned only after the open endpoint succeeds.
- Unknown `schemaVersion`, source, skill, reward state, duplicate skill, non-finite/negative XP, reversed timestamps, invalid level, or inconsistent transition is a hard decode/validation failure.

## Canonical presentation contract

`WorkoutOutcomePresentation.make(outcome:preferences:)` in `FitnessXPCore` is the only function allowed to choose notification category, title, body, whole-XP formatting, and deep-link route. The server uses it to create APNs payloads; iPhone and watchOS use it for foreground banners and fallback cards.

Whole notification XP is `floor(totalXP)` and uses locale-aware grouping in the visible app. APNs English copy is generated server-side using `en_GB` grouping. Fractional XP remains intact in the payload and ledger.

| Outcome and enabled preference | APNs title | APNs body | Opened-app treatment |
|---|---|---|---|
| XP > 0; no level; no sealed reward; summaries on | `Workout scored` | `+452 XP from Workout.` | Compact XP count, skill split, View workout |
| XP > 0; no level; sealed reward; loot on | `Loot found` | `+452 XP from Workout. A loot box is waiting.` | XP count, then closed box |
| One affected skill levels; level-ups on | `Level up!` | `Chest is now level 4. +452 XP from Workout.` | Skill icon, `1 / 4` stack, all crossed levels retained in detail |
| Several skills level; level-ups on | `4 levels gained!` | `Chest 1 → 4 · Triceps 1 → 2 · +452 XP.` | Ordered per-skill cards, then total-level change |
| A crossed destination is 10, 20, …, 90, 92, or 99 | `<N> levels gained!` or `Level up!` | Same factual form as above | Milestone dialog after ordinary counter; 92 and 99 get distinct copy |
| XP == 0; zero-XP diagnostics on | `Workout checked` | `No XP was awarded for Workout. Open the log to see why.` | Skipped-set explanations; no celebration haptic |
| Sealed reward exists but loot preference off; summaries on | `Workout scored` | XP summary only; no loot hint | Outcome screen may still show its sealed box |
| All eligible preferences off | no APNs delivery | no APNs delivery | Outcome remains available in Adventure Log/inbox |
| Later pet result while still sealed | never names pet or rarity | uses the generic `A loot box is waiting.` wording | Pet identity appears only after successful open |

If more than two skills level, the APNs body names the two with the largest `levelAfter - levelBefore`, breaking ties by `Skill.allCases`, then appends `+N more`. The opened-app view lists all affected skills.

## Notification categories and routes

| Category identifier | First non-destructive action | Default tap route | Used for |
|---|---|---|---|
| `FITNESS_XP_WORKOUT_SUMMARY_V1` | `VIEW_WORKOUT` / `View workout` | `.workoutOutcome(eventID)` | XP summary or zero-XP diagnostic |
| `FITNESS_XP_LEVEL_UP_V1` | `VIEW_LEVELS` / `View levels` | `.workoutOutcome(eventID)` | Any level transition |
| `FITNESS_XP_REWARD_READY_V1` | `OPEN_LOOT` / `Open loot` | `.workoutOutcome(eventID)` | Sealed reward without an enabled level-up headline |
| `FITNESS_XP_DECAY_WARNING_V1` | `VIEW_SKILL` / `View skill` | `.skill(skill)` | Later decay work, reserved now but not emitted by Phase 1 |

Every category is registered at launch on both targets. The APNs custom dictionary contains only:

```json
{
  "schema_version": 1,
  "event_id": "evt_01J7BENCHW1",
  "route": "workout_outcome"
}
```

The app validates all three fields before routing. Missing or malformed metadata opens the Outcome Inbox without acknowledging any particular event.

## Experience states

### System permission and registration

| OS authorisation status | Settings presentation | App action | Server state |
|---|---|---|---|
| `notDetermined` | `Enable workout notifications` button and one-sentence benefit copy | Tap requests `.alert`, `.sound`, and `.badge`; APNs registration follows only after a granted result | No active registration until token callback |
| `authorized` | `Notifications on` plus category toggles | Register with APNs on each launch; upload every token callback | Active registration for current token revision |
| `provisional` | `Delivered quietly` plus `Open System Settings` | Register and upload token; do not pretend banners are enabled | Active but quiet at OS discretion |
| `ephemeral` | `Temporary permission` | Register and upload while valid | Active until OS/token invalidation |
| `denied` | `Notifications off in iOS Settings` and `Open Settings` | Do not re-prompt; soft-disable this installation when possible | No new delivery rows for disabled installation |
| API registration fails | `Notifications need attention` while OS status stays visible | Persist latest token locally and retry on next launch/foreground | Previous server revision remains active; no fabricated success |

The permission prompt is never shown on first cold launch without context. The user triggers it from Settings or from an explanatory card after the first successfully loaded workout.

### App lifecycle and presentation

| Destination state at arrival | Required behaviour | Seen acknowledgement |
|---|---|---|
| iPhone app terminated/background; OS presents alert | System notification only | None until the outcome screen actually renders |
| iPhone app foreground | `willPresent` suppresses system banner, fetches by event ID, and shows the OSRS-styled in-app banner | After banner or outcome fallback renders factual content |
| Watch app foreground | Suppress duplicate system presentation, fetch outcome, show compact in-app reveal entry | After factual summary renders |
| User taps valid notification | Route to that event ahead of older queued events | After target screen renders |
| User opens app normally; one unseen outcome | Present the oldest unseen outcome after initial server configuration succeeds | After summary renders |
| User opens app normally; two or three unseen outcomes | Show `N outcomes waiting`; opening starts oldest first with Next/Done | Per outcome as rendered |
| User opens app normally; four or more unseen outcomes | Open Outcome Inbox; do not force a long animation chain | Per selected/rendered outcome |
| Event fetch fails | Show cached alert copy plus `Connect to reveal the full result`; retain retry affordance | No acknowledgement |
| Event was already seen on other device | Open normally if explicitly tapped; do not auto-present in the queue | No duplicate write required |
| Event ID is unknown/expired | Show `This workout outcome is no longer available.` and a button to Adventure Log | No acknowledgement |

### Reveal sequence

The sequence consumes one canonical payload and has four optional beats:

1. Workout title and whole XP count.
2. Skill XP fan-out in fixed skill order.
3. Level transitions; ordinary transitions use the compact banner grammar, while any destination level divisible by 10 plus levels 92 and 99 invokes the milestone dialog from design section `4c`.
4. A sealed box, only when `reward.state == sealed`.

The iPhone sequence may animate for at most four seconds before leaving all facts on screen. The user can tap `Skip` immediately. Watch uses a shorter sequence with no auto-scrolling text and one screenful per beat. Reduce Motion bypasses count-up, particles, tile flips, and parallax; it displays the final values and uses at most one restrained haptic.

Ordinary outcome haptic: one success acknowledgement.

Any level-up: one level-up haptic after the final value appears.

Zero-XP diagnostic: no celebratory haptic.

Pet reveal later: one distinctive rare haptic pattern, played only after the server returns the opened pet.

## Outcome Inbox and badges

- The Home and Adventure Log tabs may show one unread-count badge sourced from the unseen event response.
- The badge count is the server's count of unseen outcomes, capped visually at `99+`; it is not the count of APNs deliveries.
- The Adventure Log row for a workout shows one of `Unseen`, `Loot box`, `Opened`, or no outcome marker.
- Opening a workout detail directly can render and acknowledge its linked outcome.
- There is no destructive “mark all seen” in Phase 1. A later button would require its own explicit write contract.
- Seen outcomes remain queryable with their workout; acknowledgement is not deletion.

## Notification preferences

The global server preference document has exactly these schema-v1 keys:

| Key | Default | Controls |
|---|---:|---|
| `workoutSummaries` | `true` | Positive-XP workout summaries when no higher enabled candidate wins |
| `levelUps` | `true` | Ordinary and milestone level-up headlines |
| `lootReady` | `true` | Generic sealed-box hints; never item identity |
| `zeroXPDiagnostics` | `true` | Completed workouts that score zero |
| `decayWarnings` | `true` | Reserved for the later 48-hour decay-warning workstream |
| `bonusEvents` | `true` | Reserved for later bonus-weekend announcements |

`NotificationPreferenceSet` in `FitnessXPCore` owns the key set, defaults, labels, and ordering. Its decoder rejects missing, duplicate, or unknown keys rather than silently choosing defaults for a newer schema. Settings renders this model; the server persists it as columns or validated JSON but never carries a second handwritten list.

OS permission is per device. Product preferences are account-global for this single-user server and therefore apply to both phone and watch deliveries.

## API contract

All routes use JSON, HTTPS in production, an 8 KiB request-body cap for registration/preferences/acknowledgement, and the existing 15-second client timeout. `READ_API_KEY` authorises GET routes. `APP_WRITE_API_KEY` authorises PUT/POST/DELETE routes below. The companion plan binds exact identifier grammar, request/response JSON, revision semantics, ordering, limits, and the shared RFC 3339 codec; implementations may not fall back to Foundation's default numeric `Date` coding.

| Method and route | Auth | Success | Error contract | Purpose |
|---|---|---|---|---|
| `GET /outcomes?state=unseen&limit=20` | read | `200 OutcomeListPayload` | `400` invalid query, `401`, `503` store | Durable unseen queue, oldest first |
| `GET /outcomes/:eventID` | read | `200 WorkoutOutcomePayload` | `400` invalid ID, `401`, `404`, `503` | Exact notification/deep-link fetch |
| `POST /outcomes/:eventID/seen` | app-write | `200 WorkoutOutcomePayload` | `400`, `401`, `404`, `503` | Idempotent factual-render acknowledgement |
| `PUT /devices/:installationID/push` | app-write | `200 DeviceRegistrationPayload` | `400` invalid body/topic/token, `401`, `409` stale revision, `503` | Token registration/rotation |
| `DELETE /devices/:installationID/push` | app-write | `204` | `400`, `401`, `409` token/revision mismatch, `503` | Conditional soft-disable |
| `GET /notification-preferences` | read | `200 NotificationPreferencesPayload` | `401`, `503` | Load global preferences |
| `PUT /notification-preferences` | app-write | `200 NotificationPreferencesPayload` | `400` invalid exact keyset, `401`, `409` stale revision, `503` | Compare-and-swap preference replacement |
| `POST /drops/:dropID/open` | app-write | `200 OpenedRewardPayload` | `400`, `401`, `404`, `409` unavailable/bag state, `503` | Later reward phase; never present in Phase 1 router |
| `POST /health-outcomes` | app-write | `200 WorkoutOutcomePayload` or the byte-equivalent existing outcome on retry | `400`, `401`, `409` contradictory duplicate, `422` invalid score contract, `503` | Later HealthKit phase; never present in Phase 1 router |

### Device registration body

```json
{
  "schemaVersion": 1,
  "platform": "watchos",
  "environment": "sandbox",
  "topic": "uk.co.ollie.fitnessxp.watch",
  "token": "<lowercase hexadecimal token>",
  "expectedRevision": 3,
  "appVersion": "0.1.0"
}
```

The server maps `ios` to `uk.co.ollie.fitnessxp` and `watchos` to `uk.co.ollie.fitnessxp.watch`; it rejects any caller-supplied mismatch. It validates token syntax and a bounded length but never assumes Apple's token has a fixed byte length. The response supplies the new monotonically increasing revision. Token bytes and app-write credentials are redacted from all logs.

## Persistence contract

The proposed additive migration is `v3-workout-outcomes-and-push`.

| Table | Mutable? | Key/constraint | Purpose |
|---|---|---|---|
| `game_event` | immutable payload; mutable receipt is elsewhere | primary `event_id`; unique `(source, source_workout_id, schema_version)` | One canonical workout outcome |
| `game_event_skill_award` | immutable | `(event_id, skill)`; known skill check | Exact before/after XP and level transition |
| `event_receipt` | monotonic timestamps only | one row per `event_id`; `seen_at` may move only null → time | Durable queue state |
| `notification_preference` | replace-by-revision | singleton row; exact schema/version | Global preference source |
| `device_push_registration` | token rotates; soft-disabled | primary `(installation_id, platform)`; unique active `(environment, topic, token)`; monotonic revision | Current target address without token history leakage |
| `push_delivery` | state machine | unique `(event_id, installation_id, platform)`; stable APNs/collapse IDs | Transactional outbox and retry ledger |
| `loot_drop` | later phase; hidden immutable result | unique `(source, source_workout_id, roll_index, table_version)` | Decide reward once |
| `loot_reveal` | later phase; create once | unique `drop_id` | Record opened result without reroll |

`game_event`, its skill rows, `event_receipt`, and initial `push_delivery` rows are committed in the same transaction as `xp_award`, `xp_event`, workout history, and rolling bests. APNs network calls never occur inside SQLite transactions.

## Push delivery state machine

```text
pending -> leased -> accepted
    |        |          (terminal success)
    |        +-> retry_wait -> leased
    |        +-> dead_letter
    |        +-> cancelled (preference/registration disabled)
    +-> cancelled

leased --lease expires after crash--> pending/reclaimable
```

- The worker leases a bounded due batch atomically, commits the lease, then performs network I/O.
- Completion is compare-and-swap on the exact `leaseID`; a stale worker cannot overwrite a reclaimed attempt.
- Retry delay uses equal-jitter exponential backoff: for one-based retry `n`, cap is `min(5 × 2^(n-1), 900)` seconds and delay is in `[cap/2, cap]`, with clock and randomness injected in tests.
- Visible workout pushes expire 24 hours after event creation. The durable app event does not expire with APNs.
- A provider-auth-token error refreshes credentials and retries once immediately before entering normal backoff.
- `410 Unregistered` and device-token/topic mismatch invalidate only the exact registration token revision used by the claimed delivery.
- Payload/configuration 4xx failures dead-letter and log a redacted operator-visible error; they do not disable an otherwise valid device unless APNs identified the token/topic pair as invalid.
- A process crash after APNs accepts but before `accepted` can result in another APNs request. Stable `apns-id`, `apns-collapse-id`, and client `eventID` deduplication make this harmless; exactly-once presentation is not promised.

## Durable write/action contract

| Trigger | Live state/bucket | Visible consent/copy | Model/API action and write endpoint | Primary / secondary idempotency keys | Stale/live guard and allocation | Partial failure/orphan path | Batchable? | Proof test |
|---|---|---|---|---|---|---|---|---|
| Hevy scorer commits workout | no `xp_award(workoutID, earned)` | N/A; automatic consequence of configured Hevy webhook | `ScoredWorkoutCommit` through `SQLiteWorkoutScoreStore.commit` creates XP/history/outcome/receipt/deliveries | Primary `(workoutID, earned)`; event `(hevy, workoutID, v1)`; delivery `(eventID, installationID, platform)` | Read pre-award totals and live preferences/registrations inside same writer transaction; XP cap N/A | Any SQLite error rolls all rows back; ingest retry may safely repeat | One workout per commit; no cross-workout batch | `testScoreCommitRollsBackXPOutcomeAndOutboxTogether` |
| Duplicate/recovered Hevy webhook | existing award and event | none | Return existing committed outcome; do not recreate/reroll | Same stable keys as original | Unique constraints plus existing duplicate recovery | Missing event beside an existing pre-v3 award is treated as legacy, not synthesized | No | `testRecoveredDuplicateHasOneAwardEventAndDelivery` |
| APNs token callback | matching or absent installation registration | User previously tapped `Enable workout notifications` and accepted OS prompt | `PUT /devices/:installationID/push` upserts registration | Primary `(installationID, platform)`; secondary unique active `(environment, topic, token)` | `expectedRevision`; exact platform/topic validator; no allocation | Local client retains token and retries if request fails; server keeps prior revision | No | `testTokenRotationRequiresCurrentRevisionAndNeverDuplicatesToken` |
| User turns system notification permission off | current matching token/revision | OS Settings is the authority; app shows `Notifications off in iOS Settings` | Conditional `DELETE /devices/:installationID/push` soft-disables | `(installationID, platform, expectedRevision, tokenHash)` | Disable only matching current revision/token | Failure leaves registration active until APNs rejection or next retry; UI shows attention state | No | `testStaleDisableCannotDisableRotatedToken` |
| User saves category toggles | loaded preference revision | Toggle labels show all six affected categories before Save | `PUT /notification-preferences` replaces exact set | Primary singleton schema version; secondary monotonic revision | Compare-and-swap `expectedRevision`; exact keyset validator | `409` returns current document; UI reloads and asks user to apply again | Whole set only | `testPreferenceCASRejectsStaleAndUnknownKeys` |
| Worker claims due pushes | pending/retry rows due now, active registration, enabled selected category | N/A; covered by notification permission/preferences | `NotificationOutbox.claimDue` writes lease ID/expiry | `(eventID, installationID, platform)` plus fresh stored `leaseID` | Re-read registration revision and preferences; bounded configured batch | Crash leaves expiring lease; later worker reclaims | Yes, bounded due batch | `testExpiredLeaseReclaimsAndActiveLeaseDoesNot` |
| APNs returns success | exact active lease | System displays canonical alert copy | `markAccepted(deliveryID, leaseID, apnsID)` | delivery unique key; APNs ID stored once | CAS exact lease; no allocation | Crash-before-mark may resend stable event; outcome dedupes | Per claimed batch | `testStaleWorkerCannotMarkReclaimedDeliveryAccepted` |
| APNs transient failure | exact active lease | none | `reschedule(deliveryID, leaseID, dueAt, reason)` | same delivery row; attempt increments once per lease | CAS exact lease; due time from injected policy | Restart reads persisted retry row | Per claimed batch | `testTransientFailureUsesPinnedBackoffAndSurvivesRestart` |
| APNs invalid token/410 | delivery registration revision still current | none | Dead-letter delivery and conditional soft-disable registration | delivery key; `(installationID, platform, tokenRevision)` | CAS token bytes/revision from claim | Rotated token remains active; old delivery terminates | Per claimed batch | `testOld410CannotDisableNewTokenRevision` |
| Outcome screen renders facts | unseen receipt | No separate prompt; rendering is the action described by notification tap | `POST /outcomes/:eventID/seen` sets `seen_at` | event ID; monotonic null → timestamp | Event must exist; later timestamps cannot erase/rewind | Client retries; duplicate response returns same event | No | `testSeenAcknowledgementIsIdempotentAndMonotonic` |
| User taps sealed box (later) | stored hidden drop; not opened; bag/quest destination valid | Button says `Open loot`; item is not named | `POST /drops/:dropID/open` creates reveal and ownership/effect records | drop ID; ownership/effect source drop ID | Re-read current bag capacity and ownership; exact future allocation rule | Transaction rolls all reveal/ownership/effects back; retry returns stored result | No | `testOpenRetryReturnsStoredDropWithoutReroll` |
| HealthKit derived submission (later) | source UUID unseen | Health access and Fitness XP progression consent were granted in-app | `POST /health-outcomes` appends derived XP/outcome/deliveries | `(healthkit, sampleUUID, scoringVersion)` plus event/delivery keys | Exact skill/source validator; exclude strength activities; raw samples prohibited | Durable local queue retries; contradictory duplicate is `409`, byte-equivalent retry returns original | Submission batch may contain bounded independent items only when later plan specifies it | `testHealthRetryCreatesOneAwardAndNoRawHealthFields` |

## Safety invariants

| Concrete state | Required behaviour | Bound test |
|---|---|---|
| XP/history/bests succeed but outcome insert fails inside transaction | No XP, history, best, event, receipt, or delivery row commits | `testScoreCommitRollsBackXPOutcomeAndOutboxTogether` |
| Outcome commits and process crashes before APNs | On restart, pending delivery remains claimable; XP is not rescored | `testPendingDeliverySurvivesDatabaseReopen` |
| APNs unavailable for hours | XP and Adventure Log remain committed and readable; delivery retries until expiry | `testAPNsOutageCannotFailCommittedIngest` |
| Same Hevy webhook delivered or recovered repeatedly | Exactly one earned award, one outcome, and at most one delivery per active installation | `testRecoveredDuplicateHasOneAwardEventAndDelivery` |
| Same event reaches iPhone twice | One inbox row/banner/reveal keyed by event ID | `testInboxDeduplicatesRepeatedRemoteEvent` |
| Both phone and watch tokens exist | Two APNs transport rows with identical logical payload, at most one in-product unseen event | `testPairedDevicesShareOneEventAndPayload` |
| Token rotates while old delivery is leased | Old 410/rejection cannot disable or overwrite new registration revision | `testOld410CannotDisableNewTokenRevision` |
| User denies notification permission | No repeat prompt; progression and event feed continue | `testDeniedPermissionStillFetchesOutcomes` |
| App is foreground | System banner is suppressed and exactly one in-app banner is queued | `testForegroundDeliveryUsesGameBannerOnly` |
| Push metadata malformed or has unknown schema | No arbitrary route, no acknowledgement; open safe Outcome Inbox fallback | `testMalformedPushNeverRoutesOrAcknowledges` |
| APNs payload serializes above 4,096 bytes | Provider refuses locally before network send and delivery dead-letters visibly | `testProviderRejectsOversizePayloadBeforeSend` |
| Logs include registration/provider failure | Device token, app-write key, read key, Hevy key, and private signing key are absent/redacted | `testPushLogsRedactCredentialsAndTokens` |
| Sealed drop is queried before opening | Exact item/pet/rarity/stat fields are absent | `testSealedOutcomeCannotLeakRewardIdentity` |
| Open request is repeated across devices | Byte-equivalent stored reward; no second inventory/pet/effect write | `testOpenRetryReturnsStoredDropWithoutReroll` |
| Reduce Motion is enabled | Final facts render immediately; particles/count-up/parallax do not run | `testReduceMotionRevealUsesFinalState` |
| HealthKit strength workout mirrors a Hevy session | HealthKit adapter excludes it from XP submission | `testHealthKitStrengthWorkoutIsNotSubmitted` |
| HealthKit callback repeats same sample UUID | One local queued submission and one server award/outcome | `testHealthAnchorAndServerKeysDeduplicateSample` |
| HealthKit upload model is encoded | No heart-rate samples, route, body mass, raw energy samples, or HealthKit metadata dictionary | `testHealthSubmissionContainsOnlyDerivedFields` |

## Error and edge contract

| Condition | Server action | User-visible result |
|---|---|---|
| No registered devices | Create outcome and receipt, no delivery rows | Outcome appears next app open; Settings offers notifications |
| Preferences disable all candidates | Create outcome, no delivery rows | Outcome remains in log/inbox without interruption |
| Workout scores fractional positive XP below 1 | Store exact XP; headline whole XP is `+0 XP` only if no clearer copy exists | Outcome detail shows fractional XP; zero-XP diagnostic is reserved for exact score 0 |
| Workout scores zero | Store outcome with empty awards; optional diagnostic notification | Log explains skipped/unrecognised sets; no celebration |
| One session crosses multiple levels in one skill | Persist before and final levels plus all implied crossings | Push names final level; reveal can animate or list each crossed level |
| One session crosses levels in more than two skills | Payload contains all; push names two plus count | Full reveal lists all in canonical order |
| Skill already level 99 gains XP | XP persists, no level transition | Summary may notify; never claim level 100 |
| APNs accepts then worker crashes | Retry may be transported again with stable identifiers | App/event inbox displays once |
| Notification tapped without network | Render cached alert facts and connection message | Event remains unseen and sealed; retry button available |
| Read credential missing on Watch | Do not mark seen or invent detail | `Open Fitness XP on iPhone to finish setup.` |
| Write credential missing | Reads still work; token/seen/open writes do not | Settings shows exact missing-write-key state |
| Preference write conflict | Return `409` plus current revision/document | UI keeps user's draft, labels conflict, requires explicit reapply |
| APNs signing configuration missing while push enabled | Server refuses boot with secret names only | Fly deploy fails visibly; no secret content logged |
| APNs signing configuration missing while push disabled | Server boots, records events, creates no deliveries | Redacted startup log says disabled; app inbox still works |
| Device token permanently rejected | Disable matching revision | Settings re-registers next launch; other device unaffected |
| HealthKit permission denied | No observer/submission | Settings explains that Health workouts cannot be scored; Hevy lifting unaffected |
| HealthKit observer wakes with no new anchored samples | Complete callback, persist unchanged anchor | No event or notification |
| HealthKit upload offline | Keep derived submission in encrypted/device-only durable queue | Outcome arrives when retry succeeds; no duplicate local award |

## APNs payload and transport

Phase 1 uses [APNSwift 7.x](https://github.com/kylebrowning/APNSwift) behind a repository-owned `PushProvider` protocol. APNSwift handles HTTP/2 and token-based APNs authentication; product policy, retries, payload size validation, redaction, and persistence remain ours. Sandbox and production tokens are routed through distinct environment clients/connections, even when they share the same signing key.

Required request properties:

- `apns-topic`: exact registered bundle ID for the target row.
- `apns-push-type`: `alert`.
- `apns-priority`: the normal user-visible alert priority; no critical/time-sensitive entitlement.
- `apns-expiration`: event creation plus 24 hours.
- `apns-id`: stable UUID stored on `push_delivery` before first send.
- `apns-collapse-id`: stable event digest no longer than 64 bytes; reused only for retries of that event/device notification.
- JSON payload under 4,096 bytes before calling the client.
- No token, credential, full workout drill-down, raw Hevy body, or hidden reward in the payload.

The provider authentication key is held only as a Fly secret. `APNS_PRIVATE_KEY_BASE64` decodes in memory at boot; it is never written to the volume. Configuration also requires `APNS_TEAM_ID` and `APNS_KEY_ID`. Provider client lifecycle belongs to `Entrypoint`; graceful shutdown waits for in-flight outbox calls without tying them to the webhook's five-second acknowledgement.

## HealthKit completion contract (later phase)

### Observation

The iPhone app registers observer queries during launch for:

- `HKWorkoutType.workoutType()` for cardio and flexibility activities;
- mindful-session category samples for Prayer;
- supporting types already authorised by the scoring adapter, such as heart rate and active energy, queried only after a candidate workout is found.

An observer callback is only a wake-up signal. The app runs an anchored query, processes added samples in stable `(endDate, UUID)` order, records the returned anchor only after every derived submission is durably enqueued locally, and always calls HealthKit's completion handler.

### Inclusion matrix

| Health input | Submit derived XP? | Reason |
|---|---:|---|
| Running, cycling, rowing, swimming, walking, hiking workout | Yes, through `CardioXP` rules | Endurance/conditioning source |
| Yoga, flexibility, cooldown workout | Yes, through flexibility rule | Flexibility source |
| Mindful session sample | Yes, through Prayer rule | Prayer source |
| Traditional or functional strength workout | No | Lifting belongs to Hevy and may be mirrored into Health |
| Workout missing required scoring samples | No award; persist explainable local diagnostic | Never guess append-only XP |
| Deleted previously awarded sample | No negative/revocation submission | XP is append-only by current product contract |

### Delivery expectation

HealthKit background delivery is explicitly not promised to be instant. When the observer wakes promptly and network submission succeeds, the server may push the outcome to phone/watch. Otherwise the app retries the derived submission on foreground and the outcome appears later. Copy never implies Fitness XP closed an Apple Fitness ring; it only describes the Fitness XP award.

## Visual and motion direction

- Lock screen and Watch short look stay native Apple chrome. The stone app icon and RuneScape-style copy provide identity.
- In-app banner follows `design/Fitness XP Mockups.dc.html#4b`: stone slab, gold reserved for level-up, correct skill art, stacked level treatment, and four-second maximum auto-dismiss.
- Milestones follow `#4c`: inset black well, restrained gold glow, mirrored pixel sparks, and “tap to continue.” Milestones are destination levels 10, 20, …, 90, 92, and 99.
- Common eventual loot uses a quiet reveal. The pet moment follows `#5c`: unique art, gold ring, short spark burst, and `You have a funny feeling you're being followed…` only after open succeeds.
- Watch adapts the same grammar to one fact per screen. It does not miniaturise the entire phone panel.
- Any exact item or pet art comes from the future reward design library, not placeholder SF Symbols.

## Worked fixture: the current bench test

The contract is pinned to the existing `benchWorkout()` fixture in `Tests/FitnessXPServerTests/ScoringWorkoutProcessorTests.swift`:

- one normal Bench Press set;
- 100 kg × 5 reps;
- no previous rolling best;
- primary Chest share `1.0`;
- secondary Triceps share `0.33`;
- all fifteen skills initially at 0 XP / level 1.

Arithmetic from the shipped scoring constants:

```text
session e1RM = 100 × (1 + 5 / 30) = 116.666666…
intensity    = 100 / 116.666666… = 0.857142857…
base set XP  = 5 × 100 × intensity^2.5 = 340.09717950828417
Chest XP     = 340.09717950828417 × 1.00 = 340.09717950828417
Triceps XP   = 340.09717950828417 × 0.33 = 112.23206923773378
workout XP   = 452.32924874601795 (stored reconciliation tolerance applies)
push XP      = floor(workout XP) = 452

LevelCurve thresholds: L2 83, L3 174, L4 276, L5 388.
Chest: 0 -> 340.097… XP, level 1 -> 4 (three levels)
Triceps: 0 -> 112.232… XP, level 1 -> 2 (one level)
Total level: 15 -> 19
```

Expected canonical alert:

```text
Title: 4 levels gained!
Body: Chest 1 → 4 · Triceps 1 → 2 · +452 XP.
Category: FITNESS_XP_LEVEL_UP_V1
Route: workout_outcome / evt_…
```

This fixture must drive core presentation tests, atomic persistence tests, APNs payload tests, and app fallback-card tests. Live production totals are never used as test fixtures.

## Architecture ownership

| Module/file area | Owns | Must not own |
|---|---|---|
| `FitnessXPCore` | Outcome/preference wire models, validation, canonical presentation, route parsing, pure inbox reducer | APNs, SQLite, UserNotifications, HealthKit |
| `FitnessXPServer` | Store/provider protocols, selection policy, outbox service, route semantics, redacted errors | GRDB SQL or platform UI |
| `FitnessXPPersistence` | v3 schema, atomic outcome write, registration/preference/event/outbox stores, lease CAS | Network calls or notification copy |
| `APNsKit` | APNSwift adapter and response mapping | Retry/state/product preference decisions |
| `fitness-xp-server/Entrypoint` | Environment parsing/wiring, service lifecycle | Business logic |
| `Apps/Shared` | API client write/read calls, installation identity, notification coordinator abstractions | Hevy access, score reconstruction, reward randomness |
| `Apps/iOS` | Permission explanation, APNs callbacks, settings, banner, inbox, deep-link navigation, phone reveal | Canonical copy or level maths |
| `Apps/watchOS` | Watch APNs callbacks, long-look configuration, compact reveal, haptics | iPhone-token reuse or WatchConnectivity-as-push |
| Later HealthKit adapter | Observer/anchor/sample reads, local pure scoring, derived submission queue | Raw health upload or Hevy lifting scoring |

## Testing strategy

### Automated

- SwiftPM unit tests for outcome validation, presentation precedence/copy, preference exact-key decoding, route parsing, retry policy, and redaction.
- GRDB tests for additive migration, constraints, all-or-nothing score/outcome/outbox commits, registration revisions, preference CAS, lease/restart behaviour, and monotonic receipts.
- Server route tests for authentication, method/body limits, all named response codes, value-equivalent seen retries after the first stored server timestamp, and byte-equivalent retries only where the underlying immutable payload cannot change.
- Provider tests against a mock HTTP client for headers, environments/topics, response classification, stable IDs, signing refresh, and the 4,096-byte limit.
- App reducer/coordinator tests behind protocols for permission states, token retry, foreground suppression, route fallback, deduplication, queue ordering, and Reduce Motion.

### Manual and real-device

- Simulator `.apns` fixtures exercise iPhone and Watch notification UI and routes.
- Physical iPhone plus paired physical Apple Watch proves sandbox APNs registration and Apple's best-destination behaviour.
- A real HealthKit workout is mandatory for later Phase 3; Simulator is not accepted as evidence.
- Fly outage/restart drill proves a committed pending delivery resumes without rescoring.
- Screenshots at the repository's supported phone/watch sizes are compared with design sections `4a`–`4c` and `5c`.

### Canonical gates

```sh
swift test
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXP \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXPWatch \
  -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

The implementation plan adds focused app-test commands if it creates runnable app test targets. Code signing and real APNs delivery remain separate device gates.

## Delivery phases

### Phase 1 — Notification foundation and Hevy outcomes

Covered by `2026-09-02-live-workout-notifications.md`:

- shared outcome/copy contract;
- v3 event, receipt, registration, preference, and delivery persistence;
- atomic outcome/outbox creation alongside the existing Hevy score;
- authenticated registration/preference/outcome APIs;
- APNSwift provider and durable retry worker;
- iPhone and independent Watch registration;
- system notification, foreground banner, unseen queue, tap routing, and XP/level reveal;
- Fly and real-device operator setup.

This phase emits `reward: null`. It does not show a fake loot box.

### Phase 2 — Sealed rewards, equipment, and pets

Requires a separate dispatchable plan that first binds:

- loot table entries, versions, weights, and session-XP quality bands;
- deterministic server-secret entropy and audit model;
- 28-slot bag/full-bag behaviour;
- equipment slots, equip/unequip writes, XP-efficiency and luck modifiers;
- whether/how modifiers snapshot at workout completion;
- item instance and lamp stacking semantics;
- fifteen pet identities and art assets.

It then extends the existing outcome transaction with hidden `loot_drop`, exposes only a sealed reference, implements open/reveal/ownership, and activates the fourth reveal beat. Transport, event identity, and notification preference semantics do not change.

### Phase 3 — HealthKit-derived outcomes

Requires a separate dispatchable plan for HealthKit permissions, adapters, anchor persistence, a device-side derived-submission queue, write authentication, and double-source exclusion. It reuses the server outcome/outbox and app reveal path from Phase 1.

### Phase 4 — Decay and world-event notifications

Adds the reserved decay and bonus-event preference/category cases only after those mechanics have their own canonical schedulers. Decay must preserve the existing rules: warning 48 hours before, at most once per skill per week, and level-downs batched.

## Operator runbook delta required by Phase 1

The implementation PR must update `README.md` with:

- how to enable Push Notifications for both App IDs in the Apple Developer portal;
- how automatic signing/profiles are expected to work for physical devices;
- how to create one APNs token-auth key and convert/store it as the exact Fly secrets without printing it;
- required `APP_WRITE_API_KEY` generation and rotation;
- `fly secrets set` variable names, never values;
- sandbox vs production token/topic verification;
- how to enable/disable the push worker without losing outcomes;
- how to inspect redacted delivery status and dead letters;
- how to send the checked-in `.apns` fixtures to simulators;
- the physical iPhone/Watch end-to-end checklist and rollback.

## Explicit follow-ups and non-blocking open questions

These do not block Phase 1 because that phase emits no reward and no HealthKit award:

1. Exact drop-table balance and rarity bands.
2. Exact mechanical effects of worn equipment and when those effects snapshot.
3. Lamp stacking representation.
4. Whether a full bag forfeits the already-rolled item or prevents the roll. The old spec says it blocks drops; the reward plan must make the user-visible consequence explicit before code.
5. Names and artwork for the Forearms pet and the other fourteen pets.
6. Whether later HealthKit derived submissions may be batched; Phase 3 must bind a cap and per-item partial-failure contract if so.
7. Whether long-term event retention needs pruning. Phase 1 does not delete outcomes or receipts.

## Readiness verdict

The whole multi-phase programme is intentionally not one Foundry unit: reward generation and HealthKit ingestion each contain unsettled mechanics and deserve their own QA contracts. Phase 1 is independently dispatchable through the companion implementation plan, has no dependency on those future mechanics, and leaves no dead reward or HealthKit production code behind.
