# Completed Workout Outcomes and Notifications — Product and Technical Design

**Date:** 2026-09-02

**Status:** Canonical product and architecture contract, rebased onto the
two-phase Recovery Energy flow and dispatch-ready against committed baseline
`be84ebf18921d168000850bfb90b4ea3ad41e6f4`. Reward reveal, HealthKit
ingestion, and active workout tracking remain separate later workstreams.

**Implementation branch:** `codex/live-workout-notifications`, created from
`be84ebf18921d168000850bfb90b4ea3ad41e6f4`.

**Companion plan:** `docs/superpowers/plans/2026-09-02-live-workout-notifications.md`

**Binding product sources:** `ironroad-app-spec.md`, especially Notifications, Drops, Screens, and Architecture; `design/Ironroad Mockups.dc.html` sections `4a`–`4c`, `5c`, and `5e`.
**Platform references:** [APNs registration](https://developer.apple.com/documentation/usernotifications/registering-your-app-with-apns), [watchOS notification delivery](https://developer.apple.com/documentation/watchos-apps/enabling-and-receiving-notifications), [iPhone/Watch forwarding](https://developer.apple.com/documentation/watchos-apps/taking-advantage-of-notification-forwarding), [Watch presentation](https://developer.apple.com/documentation/watchos-apps/presenting-notifications-on-apple-watch), [APNs requests](https://developer.apple.com/documentation/usernotifications/sending-notification-requests-to-apns), [remote payloads](https://developer.apple.com/documentation/usernotifications/generating-a-remote-notification), and [HealthKit observer delivery](https://developer.apple.com/documentation/healthkit/executing-observer-queries).

## Plain-English outcome

Finishing a workout should feel like finishing a RuneScape activity, not like refreshing a spreadsheet.

For lifting, Hevy tells the Fly server that the workout is complete. The server
scores the immutable base trace once, then waits for Recovery Energy evidence
from the iPhone or for the bounded server deadline. Only that terminal step
knows awarded XP and exact before/after levels. In the same SQLite transaction,
it freezes one outcome plus one versioned presentation snapshot and creates any
eligible delivery intents. That single snapshot drives native push, the
foreground RuneScape-style banner, the outcome inbox, and Apple Watch.

Scoring never owns prose. An injected `WorkoutOutcomeContentProviding`
catalogue maps typed outcome facts to title, body, safe icon token, and action
label; the canonical presenter owns category and route. A new catalogue version
changes content for future outcomes without changing XP, Energy finalisation,
persistence ordering, APNs transport, or view code.

For Apple Health workouts, Ironroad listens for new completed workouts through HealthKit. Apple does not expose a guaranteed “ring closed” webhook to third-party apps. HealthKit background delivery is a best-effort wake-up signal, so these outcomes use the same reveal system but are allowed to arrive later. Raw heart-rate, route, and HealthKit samples remain on the phone.

The durable outcome ledger, not APNs, is the source of truth. If a push is delayed, coalesced, or missed, the XP, level-up card, and unopened loot remain waiting in the app.

## Problem

The current product can score a Hevy workout through a webhook and can read the resulting skill and workout data on iPhone and watchOS. It cannot tell the user that anything happened unless they open the app and refresh it. That makes the most emotionally useful moment—the seconds after tapping “Finish” in the gym—feel dead.

A naive implementation would send APNs after the initial score commit. Besides
the permanent-loss window, that commit contains only base XP while Recovery
Energy is pending. Such a notification could state the wrong awarded XP and
wrong level transition. A second naive implementation would let each surface
write its own prose, causing push, banner, inbox, and Watch to drift as copy is
changed.

## Goal

Create one durable, replayable terminal “workout outcome” model that drives:

- one system notification after the workout becomes terminal, at the best
  available device;
- a foreground in-app banner when Ironroad is already open;
- a persistent queue of unseen outcomes;
- an iPhone and Apple Watch XP/level-up reveal;
- a versioned, frozen presentation snapshot whose catalogue can be replaced
  independently of scoring and delivery;
- a sealed loot-box entry point that later reward work can populate without changing notification transport;
- the same eventual experience for supported HealthKit workouts without sending raw health data to the server.

## What “alive” means

The finished experience must satisfy all of these observable properties:

1. The user finishes a Hevy workout with Ironroad closed and receives a
   notification after its Recovery Energy outcome terminalises, without opening
   Ironroad merely to poll Hevy.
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
- Persist a stable pending event shell with the initial base trace, then persist
  the final outcome, receipt, presentation snapshot, and delivery intents inside
  the same SQLite transaction that terminalises Recovery Energy.
- Treat APNs as an at-least-once delivery channel and the server event feed as the durable queue.
- Register both the independent watch app and iPhone app with APNs and send the same logical notification to both topics, allowing the operating system to choose the best visible destination.
- Give the app exact server-computed before/after levels; clients do not reconstruct historical transitions from current totals.
- Keep lock-screen content small, private, and within normal system chrome.
- Keep all ordinary outcome animation under a few seconds and make every animation skippable.
- Add global, per-type notification preferences without pretending they override the operating system's permission state.
- Make every write and retry idempotent.
- Keep all user-facing wording behind one injected, versioned content provider;
  channel renderers consume data and never choose copy.

## Non-goals

- No mid-set or mid-workout XP. Hevy completion remains the lifting trigger.
- No app-side Hevy polling, background refresh loop, or direct Hevy credential on either device.
- No Live Activity. The current Hevy path supplies completion only, not a
  trustworthy start or changing live state. A future Live Activity requires a
  separately designed Ironroad-owned `HKWorkoutSession` or equivalent tracker.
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
| Initial score write | `SQLiteWorkoutScoreStore.commit(...recoveryEnergyDebit:equipmentDrop:)` writes the base award, history, bests, Energy debit/pending challenge, and possible pending equipment drop inside one `database.writer.write` | This transaction may create only a stable event shell; it cannot freeze awarded XP, levels, copy, receipt, or deliveries |
| Terminal Energy write | `SQLiteRecoveryEnergyXPStore.apply` and `finalizeExpired` are the two paths that move a pending Energy row to a terminal multiplier | Both paths must call one shared terminal outcome writer inside their existing GRDB writer transaction |
| Progression projection | `recoveryEnergyXPProgressionProjectionSQL` contributes zero earned XP while Energy is pending | Before/after totals must be read and final outcome created only at terminalisation |
| Crash recovery | `WebhookIngestService.process` treats `DuplicateXPAppend` as already processed after a crash between score commit and ingest completion | A shell inserted atomically with the base trace closes the legacy missing-event window; APNs still occurs only from a durable outbox |
| Read API | `WebhookRouter.build` exposes authenticated `GET /skills`, `GET /workouts`, and `GET /workouts/:workoutID` | Outcomes can follow the established server-owned read path |
| Client refresh | `PhoneRootScreen` and `SkillGridViewModel` refresh on task/foreground; `SkillsAPIClient` supports reads plus the existing iPhone-only Energy/equipment writes | There is no server-to-device wake-up, token registration, event feed, or acknowledgement |
| Watch sync | `ConnectionSettings` transfers only the URL/read-key profile through `WCSession.updateApplicationContext`; it intentionally withholds `APP_WRITE_API_KEY` | WatchConnectivity is not a Fly-to-Watch push channel, and notification writes need a separate least-privilege credential rather than weakening the existing iPhone-only key boundary |
| Project capabilities | `project.yml` already has the iPhone HealthKit entitlement and `IronroadUITests`, but neither Apple target has Push Notifications capability, the Watch has no entitlement file, and there are no app unit-test targets | Add push capability without removing HealthKit, create the Watch entitlement file, and add generated app unit-test targets before registration can be proved |
| App lifecycle | `IronroadApp` adapts an existing `IronroadAppDelegate` declared inside `HealthKitSleepClient.swift` for sleep-observer launch work; `IronroadWatchApp` has no delegate, and neither has notification callbacks | Preserve the HealthKit launch call while extracting/extending the phone delegate; add a distinct Watch delegate for token and notification routing |
| Preferences | `SettingsScreen` already stores server URL, read key, and the iPhone-only app-write key | Add a notification-scoped write key plus OS status and category-preference UI without sending the broader app-write key to Watch |
| Rewards | `equipment_drop` and `SQLiteEquipmentStore` already persist and reveal the unique Ironbound Barbell after terminal Energy; Inventory and Worn Equipment are live | Phase 1 outcomes still persist `reward: null`; notification transport must not leak or reinterpret the existing hidden drop |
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
| Live workout data is exposed through an `HKWorkoutSession` created and owned by the app running it | There is no current public, general-purpose “Apple Workout just started” feed for Ironroad to subscribe to; an active-workout Live Activity is a separate tracking product |

## Delivery latency boundary

The current privacy model keeps Recovery Energy authority on iPhone. Its
challenge reconciliation runs on app launch/foreground and after relevant
best-effort HealthKit reconciliation; the Hevy webhook does not itself wake the
phone. If no complete claim arrives, the current server policy keeps the award
pending until its 86,400-second neutral fallback deadline. Phase 1 therefore
promises correctness and eventual delivery after terminality, not a
seconds-after-Hevy-finish SLA.

If prompt delivery while the app remains closed becomes a product requirement,
it needs a separate design. The narrowest candidate is a content-available APNs
hint that asks the iPhone to run the existing bounded Energy reconciliation,
while retaining the deadline because background wakes are best-effort. That
work requires a background-mode/capability change, a distinct durable wake
intent, power/throttling tests, and a user-visible fallback policy. It is not a
Live Activity and is not silently included in this phase.

## Binding decisions

### 1. One canonical terminal workout outcome

Every scored session creates exactly one stable pending event shell. It becomes
exactly one `WorkoutOutcomePayload` only when Recovery Energy reaches
`applied` or `neutralUnavailable`. The payload contains the immutable effective
score result, exact level transitions, a frozen presentation snapshot, and a
reference to a sealed reward when the reward system exists. System notification
copy, the in-app banner, the outcome inbox, and Watch consume this same stored
snapshot.

The shared source of truth is `IronroadCore.WorkoutOutcomePayload` plus its
embedded `WorkoutOutcomePresentationPayload`. `validateWorkoutOutcome(_:)`
rejects malformed or internally inconsistent values at persistence and decoding
boundaries. No UI maintains its own list of level-ups or copy ladder.

Transitions use terminalisation order, not workout timestamps: `before` is the
current effective total of already-terminal workouts with the target excluded;
`after` adds the target's stored rational award. Pending workouts contribute
zero. This gives late webhooks and out-of-order phone evidence one monotonic,
reproducible result.

### 2. XP after Energy finality; loot remains sealed

XP and level transitions become visible only after Energy finality. Phase 1
always publishes `reward: null`, even if the current equipment code has a
pending Ironbound Barbell drop. Later reward work may say “A loot box is
waiting,” but never includes item name, pet name, rarity, sprite, stats, or roll
before an explicit open.

When reward work lands, the server decides the drop during the same authoritative workout transaction and stores the result before any notification exists. `POST /drops/:dropID/open` changes only reveal/ownership state and returns the stored result. It never invokes randomness.

### 3. At most one notification per workout

One workout can cross many levels and earn a box, but it produces one logical alert. A deterministic precedence function chooses its headline:

1. milestone level-up;
2. ordinary level-up;
3. sealed loot ready;
4. ordinary XP summary;
5. zero-XP diagnostic.

Preferences can remove a candidate from this ladder. The first enabled candidate wins. If none is enabled, the outcome stays in the event feed with no APNs delivery rows.

An eligible Phase 1 delivery exists only when that selected category is enabled,
server push creation is enabled, and the target registration is enabled with a
supported platform, server-derived exact topic, recognised APNs environment,
valid token, and current revision. The terminal writer inserts one intent per
such installation/platform/revision and none for any other row.

### 4. The event feed is durable; APNs is a hint

An APNs `200` means Apple accepted the request, not that the user saw it. `seenAt` changes only when an app explicitly acknowledges a rendered outcome. APNs failure never rolls back XP, reruns scoring, or hides the outcome from the app.

### 5. One best device, two registrations

The server creates a delivery for every active, compatible iOS and watchOS installation. Both requests carry identical alert text and logical identifiers. Apple then chooses where to present the paired notification. If only one target is installed or registered, that target still works independently.

### 6. No background push dependency in Phase 1

The visible alert carries enough metadata to route after a tap. Detail is fetched after launch. The app also fetches unseen outcomes on foreground. Silent push is neither required nor enabled for Phase 1 because it is throttled and not a reliable queue.

### 7. Preserve the app-write boundary and add a notification-write credential

`READ_API_KEY` remains read-only. The existing `APP_WRITE_API_KEY` remains
iPhone-only and continues to authorise Energy finalisation, equipment writes,
notification-preference replacement, future HealthKit submissions, and later
loot opening. It is never copied to Apple Watch.

A new `NOTIFICATION_WRITE_API_KEY`, distinct from every existing credential,
authorises only device push registration/disable and outcome-seen
acknowledgement. The iPhone stores it in the same atomic device-only Keychain
profile and copies only the read key plus this least-privilege notification key
to the paired Watch through the versioned configuration path. All credentials
are sent only to the configured HTTPS origin. This keeps a compromised Watch
credential unable to finalise Energy or mutate equipment/preferences.

### 8. Fifteen skills are canonical

`Skill.allCases` is the boundary authority: Chest, Back, Shoulders, Biceps, Triceps, Forearms, Quads, Hamstrings, Glutes, Calves, Core, Endurance, Conditioning, Flexibility, and Prayer. Outcome validation accepts each at most once and sorts by this order.

Future reward work therefore has fifteen possible skill pets, including Forearms. It must update stale fourteen-skill prose in `ironroad-app-spec.md` as part of its own workstream.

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

### 11. Copy is injected, versioned, and frozen per outcome

`WorkoutOutcomeContentProviding` is a pure `IronroadCore` boundary. It accepts
typed presentation facts and returns bounded plain text plus closed icon/action
tokens. The canonical presenter combines that with its category/route rules to
produce `WorkoutOutcomePresentationPayload`. The production server injects an
explicit catalogue such as `EnglishWorkoutOutcomeContentV1`; tests inject
fixtures.

The terminal writer stores both `contentVersion` and the resulting category,
title, body, icon token, action, and route. All clients render those stored
fields. They do not rerun the current catalogue for historical events. Replacing
the production catalogue therefore affects future outcomes only and can be
rolled back without rewriting existing events. Runtime remote-configured prose
and arbitrary HTML/Markdown are out of scope for Phase 1.

## End-to-end data flow

```text
LIFTING
Hevy Finish
    -> Hevy webhook to Fly
    -> fetch workout detail
    -> score immutable base trace once
    -> initial SQLite transaction:
         base XP + workout drill-down + rolling bests
         + Energy debit/challenge + pending event shell
         + optional pending equipment drop
    -> iPhone Energy evidence OR server grace deadline
    -> one shared terminal writer inside that Energy transaction:
         choose effective rational multiplier
         + read serial before totals / compute exact after totals
         + freeze outcome + content catalogue snapshot
         + create unseen receipt + eligible push intents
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
    -> a later-phase finalisation path using the same terminal outcome contract
       and APNs outbox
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
  "finalizedAt": "2026-09-01T10:00:09Z",
  "energyXP": {
    "status": "applied",
    "tier": "freshLegs",
    "multiplierNumerator": 11,
    "multiplierDenominator": 10
  },
  "totalXP": 497.5621736206198,
  "totalLevelBefore": 15,
  "totalLevelAfter": 19,
  "skillAwards": [
    {
      "skill": "chest",
      "xpAwarded": 374.10689745911264,
      "totalXPBefore": 0,
      "totalXPAfter": 374.10689745911264,
      "levelBefore": 1,
      "levelAfter": 4
    },
    {
      "skill": "triceps",
      "xpAwarded": 123.45527616150717,
      "totalXPBefore": 0,
      "totalXPAfter": 123.45527616150717,
      "levelBefore": 1,
      "levelAfter": 2
    }
  ],
  "reward": null,
  "presentation": {
    "contentVersion": 1,
    "category": "levelUp",
    "categoryIdentifier": "IRONROAD_LEVEL_UP_V1",
    "title": "4 levels gained!",
    "body": "Chest 1 → 4 · Triceps 1 → 2 · +497 XP.",
    "iconToken": "skill.chest",
    "actionIdentifier": "VIEW_LEVELS",
    "actionTitle": "View levels",
    "route": "workout_outcome"
  },
  "seenAt": null
}
```

Rules:

- `id` is an opaque stable event identifier. Clients never derive it.
- `(source, sourceWorkoutID, schemaVersion)` creates the pending shell and is
  the outcome identity/idempotency key across both phases.
- `occurredAt` is workout completion; `finalizedAt` is the Energy terminal time
  and defines transition ordering.
- `workoutID` is present when an Adventure Log detail route exists.
- `skillAwards` contains only positive awarded skills, in `Skill.allCases` order.
- Levels derive from floored cumulative XP exactly as `SkillTotals.level` does.
- `totalXP` must reconcile with `sum(skillAwards.xpAwarded)` using `WorkoutHistoryConstants` tolerance.
- `totalLevelBefore` and `totalLevelAfter` cover all fifteen skills, including unaffected skills.
- `energyXP` repeats the stored terminal rational and must reconcile every
  effective award with the immutable base trace; a pending Energy status can
  never be encoded as a public outcome.
- `reward == null` means the reward system was not active for this outcome; it does not mean the client should invent an empty box.
- `presentation` is a bounded immutable snapshot created by the named content
  catalogue version. Its route/category/action tokens are validated against the
  outcome; clients display its prose but never treat prose as authority.
- When reward work lands, an unopened outcome exposes only `{"state":"sealed","dropID":"…"}`. The opened representation is returned only after the open endpoint succeeds.
- Unknown `schemaVersion`, source, skill, reward state, duplicate skill, non-finite/negative XP, reversed timestamps, invalid level, or inconsistent transition is a hard decode/validation failure.

## Canonical presentation and swappable content contract

`WorkoutOutcomePresenter.make(facts:preferences:content:)` in `IronroadCore`
is the only function allowed to choose precedence and construct a
`WorkoutOutcomePresentationPayload`. Its inputs are terminal typed facts, the
transaction-snapshot preferences, and an injected
`WorkoutOutcomeContentProviding` catalogue. The production catalogue is
selected explicitly at server composition; views and APNs never instantiate a
catalogue or contain prose-selection branches.

The terminal writer freezes the returned payload beside the outcome. The APNs
provider, iPhone, watchOS, foreground banner, and inbox all consume that stored
snapshot. Presentation code may adapt typography, truncation, motion, and
layout to its surface, but it may not replace title/body or infer a different
category. Existing events therefore never change when a new catalogue ships.

The provider API is deliberately data-only and synchronous:

```swift
public protocol WorkoutOutcomeContentProviding: Sendable {
    var contentVersion: Int { get }
    func content(
        for key: WorkoutOutcomeContentKey,
        arguments: WorkoutOutcomeContentArguments
    ) throws -> WorkoutOutcomeContent
}
```

`WorkoutOutcomeContentKey` is a closed enum (`summary`, `zeroXP`,
`singleLevel`, `multiLevel`, and the explicitly reserved later keys).
`WorkoutOutcomeContentArguments` contains typed, preformatted-safe facts rather
than a string dictionary. `WorkoutOutcomeContent` contains plain text plus
closed icon/action enum values; Markdown, HTML, format-string evaluation,
remote code, and arbitrary route/category/action identifiers are rejected.
Phase 1 ships one compile-time
`EnglishWorkoutOutcomeContentV1`. A later localisation/remote-content project
may implement the same protocol only after adding signed-document, fallback,
and rollout semantics.

V1 bounds encoded UTF-8 title to `1...128` bytes, body to `1...512`, and action
label to `1...64`; line breaks and C0 controls are invalid. Icons and actions
are closed core enums. Phase 1 permits `adventureLog` or a canonical skill icon,
`viewWorkout` or `viewLevels`, the summary/level-up categories, and only the
workout-outcome route.

Whole notification XP is `floor(totalXP)`. The v1 catalogue uses `en_GB`
grouping. Fractional XP remains intact in the payload and ledger.

| Outcome and enabled preference | APNs title | APNs body | Opened-app treatment |
|---|---|---|---|
| XP > 0; no level; no sealed reward; summaries on | `Workout scored` | `+497 XP from Workout.` | Compact XP count, skill split, View workout |
| XP > 0; no level; sealed reward; loot on (later) | `Loot found` | `+497 XP from Workout. A loot box is waiting.` | XP count, then closed box |
| One affected skill levels; level-ups on | `Level up!` | `Chest is now level 4. +497 XP from Workout.` | Skill icon, `1 / 4` stack, all crossed levels retained in detail |
| Several skills level; level-ups on | `4 levels gained!` | `Chest 1 → 4 · Triceps 1 → 2 · +497 XP.` | Ordered per-skill cards, then total-level change |
| A crossed destination is 10, 20, …, 90, 92, or 99 | `<N> levels gained!` or `Level up!` | Same factual form as above | Milestone dialog after ordinary counter; 92 and 99 get distinct copy |
| XP == 0; zero-XP diagnostics on | `Workout checked` | `No XP was awarded for Workout. Open the log to see why.` | Skipped-set explanations; no celebration haptic |
| Sealed reward exists but loot preference off; summaries on | `Workout scored` | XP summary only; no loot hint | Outcome screen may still show its sealed box |
| All eligible preferences off | no APNs delivery | no APNs delivery | Outcome remains available in Adventure Log/inbox |
| Later pet result while still sealed | never names pet or rarity | uses the generic `A loot box is waiting.` wording | Pet identity appears only after successful open |

If more than two skills level, the APNs body names the two with the largest `levelAfter - levelBefore`, breaking ties by `Skill.allCases`, then appends `+N more`. The opened-app view lists all affected skills.

## Notification categories and routes

| Category identifier | First non-destructive action | Default tap route | Used for |
|---|---|---|---|
| `IRONROAD_WORKOUT_SUMMARY_V1` | `VIEW_WORKOUT` / `View workout` | `.workoutOutcome(eventID)` | XP summary or zero-XP diagnostic |
| `IRONROAD_LEVEL_UP_V1` | `VIEW_LEVELS` / `View levels` | `.workoutOutcome(eventID)` | Any level transition |
| `IRONROAD_REWARD_READY_V1` | `OPEN_LOOT` / `Open loot` | `.workoutOutcome(eventID)` | Sealed reward without an enabled level-up headline |
| `IRONROAD_DECAY_WARNING_V1` | `VIEW_SKILL` / `View skill` | `.skill(skill)` | Later decay work, reserved now but not emitted by Phase 1 |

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

Each target queries its own `UNUserNotificationCenter` status; the phone never
copies or assumes Watch authorisation. The same matrix applies to the Watch's
compact Settings surface, with Watch-native system-settings wording. Neither
target shows the permission prompt on first cold launch without context. The
user triggers it from that target's Settings or from an explanatory card after
the first successfully loaded workout.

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

`NotificationPreferenceSet` in `IronroadCore` owns the key set, defaults, labels, and ordering. Its decoder rejects missing, duplicate, or unknown keys rather than silently choosing defaults for a newer schema. Settings renders this model; the server persists it as columns or validated JSON but never carries a second handwritten list.

OS permission is per device. Product preferences are account-global for this single-user server and therefore apply to both phone and watch deliveries.

## API contract

All routes use JSON, HTTPS in production, an 8 KiB request-body cap for registration/preferences/acknowledgement, and the existing 15-second client timeout. `READ_API_KEY` authorises GET routes. `NOTIFICATION_WRITE_API_KEY` authorises device registration/disable and outcome-seen acknowledgement; `APP_WRITE_API_KEY` authorises preference replacement and the existing/future broader product writes. The companion plan binds exact identifier grammar, request/response JSON, revision semantics, ordering, limits, and the shared RFC 3339 codec; implementations may not fall back to Foundation's default numeric `Date` coding.

| Method and route | Auth | Success | Error contract | Purpose |
|---|---|---|---|---|
| `GET /outcomes?state=unseen&limit=20` | read | `200 OutcomeListPayload` | `400` invalid query, `401`, `503` store | Durable unseen queue, oldest first |
| `GET /outcomes/:eventID` | read | `200 WorkoutOutcomePayload` | `400` invalid ID, `401`, `404`, `503` | Exact notification/deep-link fetch |
| `POST /outcomes/:eventID/seen` | notification-write | `200 WorkoutOutcomePayload` | `400`, `401`, `404`, `503` | Idempotent factual-render acknowledgement |
| `PUT /devices/:installationID/push` | notification-write | `200 DeviceRegistrationPayload` | `400` invalid body/topic/token, `401`, `409` stale revision, `503` | Token registration/rotation |
| `DELETE /devices/:installationID/push` | notification-write | `204` | `400`, `401`, `409` token/revision mismatch, `503` | Conditional soft-disable |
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
  "topic": "uk.co.ollie.ironroad.watch",
  "token": "<lowercase hexadecimal token>",
  "expectedRevision": 3,
  "appVersion": "0.1.0"
}
```

The server maps `ios` to `uk.co.ollie.ironroad` and `watchos` to `uk.co.ollie.ironroad.watch`; it rejects any caller-supplied mismatch. It validates token syntax and a bounded length but never assumes Apple's token has a fixed byte length. The response supplies the new monotonically increasing revision. Token bytes and all read/write credentials are redacted from all logs.

## Persistence contract

Committed baseline `be84ebf18921d168000850bfb90b4ea3ad41e6f4` ends at
`v8-equipment-drops`, so the next additive migration is
`v9-workout-outcomes-and-push`.

That migration adds nullable checked
`recovery_energy_xp_outcome.event_schema_version`. Existing rows remain null
and terminalise under the existing Energy rules without an event. New initial
scores atomically set `1` and create a schema-v1 shell. This explicit generation
marker prevents both retroactive notifications and timestamp-based guessing.

| Table | Mutable? | Key/constraint | Purpose |
|---|---|---|---|
| `game_event` | pending shell becomes terminal once; immutable thereafter | primary `event_id`; unique `(source, source_workout_id, schema_version)`; state shape check | Stable identity at base scoring, then canonical terminal outcome header |
| `game_event_skill_award` | terminal insert only; immutable | `(event_id, skill)`; known skill check | Effective XP and exact serial before/after transition |
| `game_event_presentation` | terminal insert only; immutable | one row per `event_id`; positive content version; closed category/action/route/icon tokens; bounded plain text | Frozen cross-channel copy snapshot |
| `event_receipt` | monotonic timestamps only | one row per `event_id`; `seen_at` may move only null → time | Durable queue state |
| `notification_preference` | replace-by-revision | singleton row; exact schema/version | Global preference source |
| `device_push_registration` | token rotates; soft-disabled | primary `(installation_id, platform)`; unique active `(environment, topic, token)`; monotonic revision | Current target address without token history leakage |
| `push_delivery` | state machine | unique `(event_id, installation_id, registration_revision)`; stable APNs/collapse IDs | Transactional outbox and retry ledger pinned to the exact token revision |
| `loot_drop` | later phase; hidden immutable result | unique `(source, source_workout_id, roll_index, table_version)` | Decide reward once |
| `loot_reveal` | later phase; create once | unique `drop_id` | Record opened result without reroll |

Initial scoring inserts only the pending `game_event` shell in the transaction
that writes `xp_award`, immutable base `xp_event` rows, workout history, rolling
bests, the Energy debit/challenge marked `event_schema_version=1`, and any
hidden pending equipment drop. It must leave effective totals, skill
transitions, presentation, receipt, and delivery absent.

`game_event` terminal fields, skill rows, `game_event_presentation`,
`event_receipt`, and initial `push_delivery` rows are committed by one shared
terminal writer in the same transaction that changes Recovery Energy from
pending to `applied` or `neutralUnavailable`. APNs network calls never occur
inside SQLite transactions.

## Recovery Energy outcome state matrix

| Stored Energy state | Public outcome/presentation | Receipt/delivery | User-visible XP |
|---|---|---|---|
| `pending` | none; internal shell only | none | none |
| `applied/freshLegs` (`11/10`) | one frozen terminal payload | one unseen receipt; zero or more exactly eligible intents | final effective XP |
| `applied/normal` (`1/1`) | same | same | final effective XP |
| `applied/lowEnergy` (`3/4`) | same | same | final effective XP |
| `applied/exhausted` (`1/4`) | same | same | final effective XP |
| `neutralUnavailable` (`1/1`) | same; detail retains the neutral diagnostic | same | final effective XP; alert copy need not expose diagnostic |
| legacy row with `event_schema_version = NULL` | none, even when Energy terminalises | none | existing progression surfaces update; no retroactive outcome or alert |
| exact retry of terminal state | byte-equivalent existing payload and content version | unchanged | unchanged |
| stale/invalid/conflicting claim | none while pending; existing payload if already terminal | unchanged | nothing newly emitted |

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
| Hevy scorer commits base workout | no `xp_award(workoutID, earned)` | none; this state is intentionally invisible | `ScoredWorkoutCommit` through `SQLiteWorkoutScoreStore.commit` creates base XP/history/Energy pending state/equipment pending drop/event shell only | Primary `(workoutID, earned)`; event `(hevy, workoutID, v1)` | Existing serial score gate; event shell state must be `pending` with all terminal columns null | Any SQLite error, including shell failpoint, rolls every score row back; exact retry succeeds once | One workout per commit | `testInitialScoreCommitsPendingShellWithoutOutcomeReceiptOrDelivery` and `testEventShellFailureRollsBackEntireInitialScore` |
| Complete Energy evidence before deadline | pending Energy and matching shell | none beyond configured notification preferences | `SQLiteRecoveryEnergyXPStore.apply` updates Energy then calls `finalizeWorkoutOutcome` in the same writer transaction | Energy challenge/version/fingerprint CAS; event ID; unique receipt; delivery `(eventID, installationID, registrationRevision)` | Read current effective terminal totals excluding target, apply stored rational once, snapshot preferences/registrations/content v1 | Any failure after Energy update rolls Energy and every outcome write back to pending; exact request retries | No | `testCompleteEvidenceAtomicallyFinalizesEnergyOutcomePresentationReceiptAndDeliveries` |
| Phone evidence at/after deadline | pending Energy, server clock at boundary | same | Same shared writer with neutral fallback facts; no phone fingerprint replaces timeout | pending-to-neutral CAS plus stable event key | Server clock owns `>= deadline`; serial totals read in transaction | Full rollback to pending on any failpoint | No | `testClaimAtDeadlineUsesNeutralOutcomeAndSharedTerminalWriter` |
| Timeout sweep | pending Energy with `deadline_at <= now` | same | `finalizeExpired` processes deterministic oldest-first IDs; each uses the same terminal writer | pending-to-neutral CAS; stable event key | Bounded limit; one workout terminal transaction at a time | A failing workout stays pending and cannot fabricate receipt/delivery; later sweep retries | Bounded IDs, independently atomic | `testTimeoutFinalizesSameOutcomeShapeAndRestartsAfterFailure` |
| Exact terminal retry | terminal Energy and event | existing frozen copy | Return existing Energy/outcome; perform no presentation or delivery write | stored fingerprint/terminal status and uniqueness constraints | Never rerun current content catalogue | Database reopen yields byte-equivalent stored outcome | No | `testTerminalRetryAfterReopenPreservesFrozenPresentationAndSingleDelivery` |
| Stale/invalid/conflicting Energy claim | pending or terminal | none newly generated | Existing explicit result; zero event mutation | challenge/version/cursor/fingerprint validation | Existing terminal winner cannot be replaced | No partial event state | No | `testRejectedEnergyClaimsCannotMutateEventShellOrTerminalOutcome` |
| Duplicate/recovered Hevy webhook | existing award and pending or terminal event | none | Return duplicate handling path; do not recreate shell/outcome/copy/delivery | Same stable keys as original | Unique constraints plus existing duplicate recovery | A pre-v9 award with no shell is legacy and is never backfilled or notified | No | `testRecoveredDuplicateHasOneAwardAndOneEventIdentity` |
| APNs token callback | matching or absent installation registration | User previously tapped `Enable workout notifications` and accepted OS prompt | `PUT /devices/:installationID/push` upserts registration | Primary `(installationID, platform)`; secondary unique active `(environment, topic, token)` | `expectedRevision`; exact platform/topic validator; no allocation | Local client retains token and retries if request fails; server keeps prior revision | No | `testTokenRotationRequiresCurrentRevisionAndNeverDuplicatesToken` |
| User turns system notification permission off | current matching token/revision | OS Settings is the authority; app shows `Notifications off in iOS Settings` | Conditional `DELETE /devices/:installationID/push` soft-disables | `(installationID, platform, expectedRevision, tokenHash)` | Disable only matching current revision/token | Failure leaves registration active until APNs rejection or next retry; UI shows attention state | No | `testStaleDisableCannotDisableRotatedToken` |
| User saves category toggles | loaded preference revision | Toggle labels show all six affected categories before Save | `PUT /notification-preferences` replaces exact set | Primary singleton schema version; secondary monotonic revision | Compare-and-swap `expectedRevision`; exact keyset validator | `409` returns current document; UI reloads and asks user to apply again | Whole set only | `testPreferenceCASRejectsStaleAndUnknownKeys` |
| Worker claims due pushes | pending/retry rows due now, active registration, enabled selected category | N/A; covered by notification permission/preferences | `NotificationOutbox.claimDue` writes lease ID/expiry | `(eventID, installationID, platform)` plus fresh stored `leaseID` | Re-read registration revision and preferences; bounded configured batch | Crash leaves expiring lease; later worker reclaims | Yes, bounded due batch | `testExpiredLeaseReclaimsAndActiveLeaseDoesNot` |
| APNs returns success | exact active lease | System displays canonical alert copy | `markAccepted(deliveryID, leaseID, apnsID)` | delivery unique key; APNs ID stored once | CAS exact lease; no allocation | Crash-before-mark may resend stable event; outcome dedupes | Per claimed batch | `testStaleWorkerCannotMarkReclaimedDeliveryAccepted` |
| APNs transient failure | exact active lease | none | `reschedule(deliveryID, leaseID, dueAt, reason)` | same delivery row; attempt increments once per lease | CAS exact lease; due time from injected policy | Restart reads persisted retry row | Per claimed batch | `testTransientFailureUsesPinnedBackoffAndSurvivesRestart` |
| APNs invalid token/410 | delivery registration revision still current | none | Dead-letter delivery and conditional soft-disable registration | delivery key; `(installationID, platform, tokenRevision)` | CAS token bytes/revision from claim | Rotated token remains active; old delivery terminates | Per claimed batch | `testOld410CannotDisableNewTokenRevision` |
| Outcome screen renders facts | unseen receipt | No separate prompt; rendering is the action described by notification tap | `POST /outcomes/:eventID/seen` sets `seen_at` | event ID; monotonic null → timestamp | Event must exist; later timestamps cannot erase/rewind | Client retries; duplicate response returns same event | No | `testSeenAcknowledgementIsIdempotentAndMonotonic` |
| User taps sealed box (later) | stored hidden drop; not opened; bag/quest destination valid | Button says `Open loot`; item is not named | `POST /drops/:dropID/open` creates reveal and ownership/effect records | drop ID; ownership/effect source drop ID | Re-read current bag capacity and ownership; exact future allocation rule | Transaction rolls all reveal/ownership/effects back; retry returns stored result | No | `testOpenRetryReturnsStoredDropWithoutReroll` |
| HealthKit derived submission (later) | source UUID unseen | Health access and Ironroad progression consent were granted in-app | `POST /health-outcomes` appends derived XP/outcome/deliveries | `(healthkit, sampleUUID, scoringVersion)` plus event/delivery keys | Exact skill/source validator; exclude strength activities; raw samples prohibited | Durable local queue retries; contradictory duplicate is `409`, byte-equivalent retry returns original | Submission batch may contain bounded independent items only when later plan specifies it | `testHealthRetryCreatesOneAwardAndNoRawHealthFields` |

## Safety invariants

| Concrete state | Required behaviour | Bound test |
|---|---|---|
| Initial base rows are written but pending event-shell insert fails | No XP, history, best, Energy, equipment drop, or event row commits | `testEventShellFailureRollsBackEntireInitialScore` |
| Energy state update succeeds but a terminal outcome/presentation/receipt/delivery insert fails | The transaction rolls back to Energy `pending`; no partial public outcome exists | `testTerminalWriterFailpointsRollBackEnergyAndOutcomeTogether` |
| Pre-migration pending Energy later terminalises | Energy/progression complete normally; no event, copy, receipt, or push is synthesised | `testLegacyPendingEnergyTerminalizesWithoutRetroactiveEvent` |
| A row marked event schema 1 has no shell | Treat as corruption and roll the Energy winner back; do not silently downgrade it to legacy | `testMarkedEnergyWithoutEventShellRollsBackAsCorruption` |
| An unmarked Energy row unexpectedly has a shell | Treat as corruption and roll back; legacy means both marker and shell are absent | `testUnmarkedEnergyWithEventShellRollsBackAsCorruption` |
| Terminal outcome commits and process crashes before APNs | On restart, pending delivery remains claimable; XP is not rescored and copy is not regenerated | `testPendingDeliverySurvivesDatabaseReopenWithFrozenPresentation` |
| APNs unavailable for hours | XP and Adventure Log remain committed and readable; delivery retries until expiry | `testAPNsOutageCannotFailCommittedIngest` |
| Same Hevy webhook delivered or recovered repeatedly | Exactly one earned award and stable event identity; terminalisation creates one outcome and at most one delivery per eligible registration revision | `testRecoveredDuplicateHasOneAwardAndOneEventIdentity` |
| Content catalogue changes after an event terminalises | Existing API, push retry, inbox, banner, and Watch retain stored version/title/body/action/route | `testStoredPresentationDoesNotChangeWhenCatalogueChanges` |
| Same event reaches iPhone twice | One inbox row/banner/reveal keyed by event ID | `testInboxDeduplicatesRepeatedRemoteEvent` |
| Both phone and watch tokens exist | Two APNs transport rows with identical logical payload, at most one in-product unseen event | `testPairedDevicesShareOneEventAndPayload` |
| Watch configuration is encoded or transferred | It contains server URL, read key, and notification-write key only; `APP_WRITE_API_KEY`, workout events, and APNs tokens are absent | `testWatchNotificationProfileExcludesAppWriteKeyAndTokens` |
| Token rotates while old delivery is leased | Old 410/rejection cannot disable or overwrite new registration revision | `testOld410CannotDisableNewTokenRevision` |
| User denies notification permission | No repeat prompt; progression and event feed continue | `testDeniedPermissionStillFetchesOutcomes` |
| App is foreground | System banner is suppressed and exactly one in-app banner is queued | `testForegroundDeliveryUsesGameBannerOnly` |
| Push metadata malformed or has unknown schema | No arbitrary route, no acknowledgement; open safe Outcome Inbox fallback | `testMalformedPushNeverRoutesOrAcknowledges` |
| APNs payload serializes above 4,096 bytes | Provider refuses locally before network send and delivery dead-letters visibly | `testProviderRejectsOversizePayloadBeforeSend` |
| Logs include registration/provider failure | Device token, notification-write key, app-write key, read key, Hevy key, and private signing key are absent/redacted | `testPushLogsRedactCredentialsAndTokens` |
| Sealed drop is queried before opening | Exact item/pet/rarity/stat fields are absent | `testSealedOutcomeCannotLeakRewardIdentity` |
| Open request is repeated across devices | Byte-equivalent stored reward; no second inventory/pet/effect write | `testOpenRetryReturnsStoredDropWithoutReroll` |
| Reduce Motion is enabled | Final facts render immediately; particles/count-up/parallax do not run | `testReduceMotionRevealUsesFinalState` |
| HealthKit strength workout mirrors a Hevy session | HealthKit adapter excludes it from XP submission | `testHealthKitStrengthWorkoutIsNotSubmitted` |
| HealthKit callback repeats same sample UUID | One local queued submission and one server award/outcome | `testHealthAnchorAndServerKeysDeduplicateSample` |
| HealthKit upload model is encoded | No heart-rate samples, route, body mass, raw energy samples, or HealthKit metadata dictionary | `testHealthSubmissionContainsOnlyDerivedFields` |

## Error and edge contract

| Condition | Server action | User-visible result |
|---|---|---|
| Recovery Energy is `pending` | Keep the event shell internal; `GET /outcomes` excludes it and direct event fetch behaves as not found | No push, banner, unseen badge, or provisional XP/level copy |
| No registered devices | Create outcome and receipt, no delivery rows | Outcome appears next app open; Settings offers notifications |
| Preferences disable all candidates | Create outcome, no delivery rows | Outcome remains in log/inbox without interruption |
| Workout scores fractional positive XP below 1 | Store exact XP; headline whole XP is `+0 XP` only if no clearer copy exists | Outcome detail shows fractional XP; zero-XP diagnostic is reserved for exact score 0 |
| Workout scores zero | Store outcome with empty awards; optional diagnostic notification | Log explains skipped/unrecognised sets; no celebration |
| One session crosses multiple levels in one skill | Persist before and final levels plus all implied crossings | Push names final level; reveal can animate or list each crossed level |
| One session crosses levels in more than two skills | Payload contains all; push names two plus count | Full reveal lists all in canonical order |
| Skill already level 99 gains XP | XP persists, no level transition | Summary may notify; never claim level 100 |
| APNs accepts then worker crashes | Retry may be transported again with stable identifiers | App/event inbox displays once |
| Notification tapped without network | Render cached alert facts and connection message | Event remains unseen and sealed; retry button available |
| Read credential missing on Watch | Do not mark seen or invent detail | `Open Ironroad on iPhone to finish setup.` |
| Notification-write credential missing | Reads and existing iPhone Energy/equipment writes still work; token and seen writes do not | iPhone Settings names the missing notification key; Watch says `Open Ironroad on iPhone to finish setup.` |
| App-write credential missing on iPhone | Reads and notification registration/seen writes still work; Energy/equipment/preference writes do not | Settings names the missing app-write key without exposing it |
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
- `apns-expiration`: terminal outcome creation plus 24 hours.
- `apns-id`: stable UUID stored on `push_delivery` before first send.
- `apns-collapse-id`: stable event digest no longer than 64 bytes; reused only for retries of that event/device notification.
- JSON payload under 4,096 bytes before calling the client; `aps.alert` title
  and body come verbatim from the frozen presentation snapshot.
- No token, credential, full workout drill-down, raw Hevy body, or hidden reward in the payload.

The provider authentication key is held only as a Fly secret. `APNS_PRIVATE_KEY_BASE64` decodes in memory at boot; it is never written to the volume. Configuration also requires `APNS_TEAM_ID` and `APNS_KEY_ID`. Provider client lifecycle belongs to `Entrypoint`; graceful shutdown waits for in-flight outbox calls without tying them to the webhook's five-second acknowledgement.

## HealthKit completion contract (later phase)

### Observation

The iPhone app registers observer queries during launch for:

- `HKWorkoutType.workoutType()` for cardio and flexibility activities;
- mindful-session category samples for Prayer;
- supporting types already authorised by the scoring adapter, such as heart rate and active energy, queried only after a candidate workout is found.

An observer callback is only a wake-up signal after matching HealthKit data is
saved; it is not a general live-workout-start event. The app runs an anchored
query, processes added samples in stable `(endDate, UUID)` order, records the
returned anchor only after every derived submission is durably enqueued
locally, and always calls HealthKit's completion handler.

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

HealthKit background delivery is explicitly not promised to be instant. When the observer wakes promptly and network submission succeeds, the server may push the outcome to phone/watch. Otherwise the app retries the derived submission on foreground and the outcome appears later. Copy never implies Ironroad closed an Apple Fitness ring; it only describes the Ironroad award.

## Visual and motion direction

- Lock screen and Watch short look stay native Apple chrome. The stone app icon and RuneScape-style copy provide identity.
- In-app banner follows `design/Ironroad Mockups.dc.html#4b`: stone slab, gold reserved for level-up, correct skill art, stacked level treatment, and four-second maximum auto-dismiss.
- Milestones follow `#4c`: inset black well, restrained gold glow, mirrored pixel sparks, and “tap to continue.” Milestones are destination levels 10, 20, …, 90, 92, and 99.
- Common eventual loot uses a quiet reveal. The pet moment follows `#5c`: unique art, gold ring, short spark burst, and `You have a funny feeling you're being followed…` only after open succeeds.
- Watch adapts the same grammar to one fact per screen. It does not miniaturise the entire phone panel.
- Any exact item or pet art comes from the future reward design library, not placeholder SF Symbols.

## Worked fixture: the current bench test

The contract is pinned to the existing `benchWorkout()` fixture in `Tests/IronroadServerTests/ScoringWorkoutProcessorTests.swift`:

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
base XP      = 452.32924874601795 (stored reconciliation tolerance applies)

LevelCurve thresholds: L2 83, L3 174, L4 276, L5 388.
Chest: 0 -> 340.097… XP, level 1 -> 4 (three levels)
Triceps: 0 -> 112.232… XP, level 1 -> 2 (one level)
Total level: 15 -> 19
```

The terminal payload uses the one stored rational projection:

| Terminal tier | Chest | Triceps | Outcome total | Whole alert XP |
|---|---:|---:|---:|---:|
| Fresh legs `11/10` | `374.10689745911264` | `123.45527616150717` | `497.5621736206198` | `497` |
| Normal `1/1` | `340.09717950828417` | `112.23206923773378` | `452.3292487460179` | `452` |
| Low Energy `3/4` | `255.07288463121313` | `84.17405192830034` | `339.2469365595134` | `339` |
| Exhausted `1/4` | `85.02429487707104` | `28.058017309433446` | `113.08231218650448` | `113` |

Expected canonical alert for fresh legs under content catalogue v1:

```text
Title: 4 levels gained!
Body: Chest 1 → 4 · Triceps 1 → 2 · +497 XP.
Category: IRONROAD_LEVEL_UP_V1
Route: workout_outcome / evt_…
Content version: 1
```

This fixture must drive content-provider, presentation-freeze, Energy
terminalisation, atomic persistence, APNs payload, and app fallback-card tests.
Live production totals are never used as fixtures.

## Architecture ownership

| Module/file area | Owns | Must not own |
|---|---|---|
| `IronroadCore` | Outcome/preference wire models, validation, typed content-provider boundary, v1 English catalogue, canonical presentation selection, route parsing, pure inbox reducer | APNs, SQLite, UserNotifications, HealthKit, channel layout |
| `IronroadServer` | Store/provider protocols, selection policy, outbox service, route semantics, redacted errors | GRDB SQL or platform UI |
| `IronroadPersistence` | next-baseline migration, initial event shell, shared terminal outcome writer, frozen presentation storage, registration/preference/event/outbox stores, lease CAS | Network calls, prose selection, or channel layout |
| `APNsKit` | APNSwift adapter and response mapping | Retry/state/product preference decisions |
| `ironroad-server/Entrypoint` | Environment parsing/wiring, service lifecycle | Business logic |
| `Apps/Shared` | API client write/read calls, installation identity, notification coordinator abstractions | Hevy access, score reconstruction, reward randomness |
| `Apps/iOS` | Permission explanation, APNs callbacks, settings, data-driven banner/inbox, deep-link navigation, phone reveal | Copy selection, catalogue lookup, or level maths |
| `Apps/watchOS` | Watch APNs callbacks, long-look configuration, data-driven compact reveal, haptics | Copy selection, iPhone-token reuse, or WatchConnectivity-as-push |
| Later HealthKit adapter | Observer/anchor/sample reads, local pure scoring, derived submission queue | Raw health upload or Hevy lifting scoring |

## Testing strategy

### Automated

- SwiftPM unit tests for outcome validation, presentation precedence/copy, preference exact-key decoding, route parsing, retry policy, and redaction.
- GRDB tests for additive migration, pending-shell shape, initial-score rollback,
  all-or-nothing Energy/outcome/presentation/outbox terminalisation,
  registration revisions, preference CAS, lease/restart behaviour, and
  monotonic receipts.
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
xcodegen generate
git diff --exit-code -- Ironroad.xcodeproj
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
  -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
swift build -c release --product ironroad-server
git diff --check
```

The implementation plan adds focused app-test commands if it creates runnable app test targets. Code signing and real APNs delivery remain separate device gates.

## Delivery phases

### Phase 1 — Notification foundation and Hevy outcomes

Covered by `2026-09-02-live-workout-notifications.md`:

- shared terminal outcome, versioned content-provider, frozen presentation, and
  route contracts;
- next-baseline event-shell, outcome, presentation, receipt, registration,
  preference, and delivery persistence;
- pending event identity alongside the initial Hevy base score;
- one shared outcome/outbox terminal writer called by complete evidence and
  neutral timeout paths;
- authenticated registration/preference/outcome APIs;
- APNSwift provider and durable retry worker;
- iPhone and independent Watch registration;
- system notification, foreground banner, unseen queue, tap routing, and XP/level reveal;
- Fly and real-device operator setup.

This phase emits `reward: null`. It does not show a fake loot box.

### Phase 2 — Sealed reward notification and reveal

The Energy/equipment baseline already decides and persists its first hidden
equipment drop. Phase 1 deliberately exposes none of that state in an outcome.
A separate dispatchable plan must bind:

- 28-slot bag/full-bag behaviour;
- item instance and lamp stacking semantics;
- fifteen pet identities and art assets.

It then maps an already-finalised hidden drop into a sealed outcome reference,
implements idempotent open/reveal semantics, and activates the fourth reveal
beat. It must never reroll an existing equipment result. Transport, event
identity, Energy finality, frozen content, and notification preferences do not
change.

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
- required `NOTIFICATION_WRITE_API_KEY` generation, Watch transfer boundary,
  and independent rotation;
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

The architecture is resolved around completed-workout input, Recovery Energy
terminalisation, and swappable versioned content. Live Activity, reward reveal,
and HealthKit ingestion are intentionally separate workstreams.

Phase 1 is dispatch-ready against immutable baseline
`be84ebf18921d168000850bfb90b4ea3ad41e6f4`; its migration sequence has been
verified to end at `v8-equipment-drops`, making
`v9-workout-outcomes-and-push` the next additive migration. It has no unmerged
code dependency and therefore needs no wave tag. The companion plan is the
binding task-by-task work order; implementation must start from the named SHA
so later unrelated commits cannot silently change this contract.
