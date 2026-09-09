# [Size M] Independent Watch workouts, Stats and recovery

**Node:** `sh-watch-independent-workouts`. **Branch:** `codex/watch-progression-receipts`.
**Date:** 2026-09-09. **State:** source implemented; final native qualification pending.

Ollie requires Ironroad on Watch to work without the iPhone. The Watch already
runs independently and makes authenticated HTTPS reads; its current Settings and
notification fallback still direct the user to the phone. This change gives it
native setup, a workout-first entry point, source status, Stats, workout history,
recoverable results and local retry. Optional phone settings transfer remains.

The existing [message-only celebration](2026-09-09-watch-level-up-notifications.md)
is unchanged: one parchment card per actually raised skill, final level only,
native dismissal, complete frozen receipt facts beneath it. Preview text is never
current Stats or proof that a canonical result was seen.

## Ownership and dependencies

Tesla owns Watch views, scoped read/recovery models, coordinator amendments and
Watch tests. Lovelace owns only `Apps/Shared/ConnectionSettings.swift` and its
Shared tests for the explicit connection ownership boundary. Root integrates the
shared checkpoint, registers new files in the generated project, publishes the
roadmap, maintains the overall release packet and handles the PR.

No backend/account/pairing protocol is added. Watch uses `SkillsAPIClient`,
`WorkoutOutcomeClient`, `ReadRequestIdentity`, `ReadSnapshotCache` and the existing
atomic device-only Keychain save. Watch receives only the server URL, read key and
optional notification-write key. APP_WRITE, Hevy and provider credentials have no
Watch setup or transfer path.

## Observable contract

- [ ] First launch offers a native connection form; existing configured Watches
  enter Workouts. Settings and failed result screens can open the same form.
- [ ] The form uses draft HTTPS address/read/notification-key values. Save commits
  only after existing validation and Keychain success. Connection testing uses a
  real `/skills` read and does not manufacture a successful Hevy check.
- [ ] Native save selects Watch-local ownership. Automatic phone contexts cannot
  replace or clear it, even with a larger generation. Explicit Use iPhone settings
  accepts a valid available phone profile and resumes follow mode. Legacy Watch
  profiles retain their prior follow-phone behavior.
- [ ] Workouts provides Stats, recent workout history, Results, source status,
  Settings and Refresh. It reads the server without WatchConnectivity or a phone
  process. Empty history distinguishes no imported workouts from connection failure.
  Journey remains reachable from Settings with native Back navigation. Its Stats
  and history reuse the foreground hub; it does not start another refresh owner.
- [ ] Server source status comes only from `/sync`. A successful `/skills` read
  means the Watch reached Ironroad, not that Hevy was successfully checked.
- [ ] Last successful Stats/history/status remain available offline in their
  existing read scope. Offline copy identifies saved data. A different connection
  immediately clears visible old data; late completion cannot restore it.
- [ ] Launch, active foreground and pull refresh recover unseen Results without
  a push. Results are bounded and list-backed; discovery does not mark seen or
  interrupt the visible canonical receipt. A tapped result uses the existing
  canonical fetch and render identity.
- [ ] Workout history has no canonical event ID in its wire payload. Link it to a
  result only when an actually fetched result provides that workout ID; otherwise
  its row opens the real history detail. Never infer or construct a receipt ID.
- [ ] Failed notification fetch offers native Retry and Connection. Retry retains
  the original event ID and validated preview art, but cannot cross an intervening
  connection/presentation retirement. Not-found and transport/auth failures remain
  truthful; none creates a seen receipt.
- [ ] Accepted canonical results refresh current Stats/history. If an older read
  is already in flight, a later pass must run so that old data cannot remain the
  last accepted state. Only active Watch UI schedules periodic network work.
- [ ] Actual canonical render persists scoped seen intent before its POST. Lost
  responses retry the same event ID on relaunch; key rotation retires old network
  ownership without assigning another scope's receipts to the new connection.

## Safety and action matrix

| State / trigger | Required transition and durable boundary | Proof |
|---|---|---|
| Native Save, valid draft | Atomic existing Keychain save; local ownership; refresh after committed configurationVersion | Native form save and no-phone reload |
| Native Save, invalid URL/key or failed Keychain | Keep previous active profile and ownership; display local error | Shared validation/failure tests + form draft test |
| Automatic phone context, local ownership | Ignore profile and clearing context; no generation/data change | Shared transfer ownership regression |
| Explicit Use iPhone, valid context | Atomic profile+follow ownership; replace only after success | Shared explicit-follow/relaunch test |
| Explicit Use iPhone, absent/invalid context | Keep active local profile; native unavailability message | Shared unavailable/failure tests |
| Refresh while unconfigured | No request; visible Connect action | Mounted native root test |
| Refresh while configured, offline | Retain scoped saved data and label its freshness | Held read / offline relaunch fixture |
| Saved connection changes with old success/error pending | Retire request and immediately clear old-scope UI/cache ownership | History/detail/status/results matrix |
| Canonical result arrives during older read | One coalesced follow-up pass after the old pass | Held read + accepted result regression |
| Result list discovery | Read only; no haptic, seen or fake current Stats | No-push list test |
| Retry pressed on current fallback | Fetch exact original event; canonical only after validation | Native recovery test |
| Retry pressed on retired fallback | No request or presentation change | Held fallback identity test |
| Canonical render, current UUID/content/scope | Persist `(readScope,eventID)` before idempotent `/outcomes/<id>/seen` | Lost-response/relaunch receipt test |
| Receipt POST unknown/failed | Keep intent; retry same scoped ID, no optimistic server success | Receipt persistence and key-rotation tests |
| Receipt response held through another scope | Discard old response; never remove or mark new-scope intent | Scoped old-completion regression |
| Native preview only / not found | Frozen preview display only; no seen or Stats mutation | Existing preview boundary plus recovery tests |

There is no XP, gameplay, workout-import or broad app-write mutation on Watch.
Receipt POST and device registration retain existing server idempotency/revision
boundaries. Local profile/cache/receipt writes are not batch actions; failures are
reported without overwriting an already committed connection.

## Mini tasks and commit points

- [x] Claim before implementation; inspect actual direct client/profile boundaries.
- [x] Write failing meaningful native setup/recovery and scoped history tests;
  record an actual behavioral RED rather than a missing-symbol build error.
- [x] Integrate the independent Shared profile ownership checkpoint and qualify
  the native draft/save/use-phone composition through its public boundary.
- [x] Add scoped history/detail/status/results reads with cancellation, validated
  cache persistence and bounded result recovery; prove old-profile and old-read races.
- [x] Add Watch-native Workouts root and connection/recovery form. Reuse current
  Stats/history/receipt UI, preserve actual result route and stored View levels.
- [x] Persist seen retry intent on Watch and prove unknown response plus relaunch.
- [ ] Run full signed Watch tests, inspect real 40 mm setup/root/Stats/recovery
  screens, then generic Watch Release. Record failures and successful counts below.
- [ ] Root independently reviews source and integrates; repeat any gate whose
  actual build inputs change after integration.
- [ ] RUNBOOK DELTA: document Watch-only credential setup and optional follow-phone
  ownership in the release packet; no phone app-write/provider key transferred.
- [ ] OPERATOR TODO: physical Watch HTTPS/cellular or Wi-Fi, notification permission,
  APNs and real-workout receipt proof; Simulator evidence does not satisfy this.

## Gates

Use the existing dedicated 40 mm Watch pair and derived data, maximum one compiler
job. Coordinate the compiler interval with the phone/root agents. No personal
Simulator, production credential or live workout is used in tests.

```sh
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch -configuration Debug -destination 'platform=watchOS Simulator,id=68EED94E-0457-4AC3-9851-90FACB9EA0A0' -derivedDataPath /tmp/ironroad-watch-progression-derived-data -jobs 1 -parallel-testing-enabled NO test
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch -configuration Release -destination 'generic/platform=watchOS Simulator' -derivedDataPath /tmp/ironroad-watch-progression-derived-data -jobs 1 CODE_SIGNING_ALLOWED=NO build
scripts/regenerate-project.sh --check
git diff --check
```

Record actual logs, suite/test counts and result bundles. A zero-test filter is
never a pass. Root owns the broader integrated iOS, server and release gates.

## HANDOFF NOTES

Shared profile checkpoint `157edfa` is integrated as `a39601a`. Its 25 tests in
two signed iOS suites pass; Watch's actual conditional adapter is exercised by
the native tests. Source `d1e363c` passed 52 Watch tests in four suites
(`/tmp/ironroad-watch-independent-green.log`). That is intermediate evidence,
not the final integration gate.

The first three scoped-read regressions failed with five issues against the
mechanically extracted old models (`a649231`), then passed after repair. Independent
review found an unread-journal overwrite and stale fallback actions that could
revive across profile rotation or same-value reopening. Test-only `0b1cc10`
reproduced 11 issues in 17 tests. The repair merges the old scoped journal before
any write/POST and captures a UUID plus connection generation for Retry,
Connection and Workouts actions. The same 17-test suite now passes:
`/tmp/ironroad-watch-independent-review-green.log`, result bundle
`/tmp/ironroad-watch-progression-derived-data/Logs/Test/Test-IronroadWatch-2026.09.09_16-32-13-+0100.xcresult`.

Root also required Journey to remain reachable and failed initial Results reads
to differ from successful empty reads; both source corrections are implemented.
Final full signed tests, generic Release, actual 40 mm native setup/direct-server
proof and independent follow-up review remain pending. No production changes
made. Physical Watch HTTPS/Wi-Fi/cellular and APNs remain operator evidence.
