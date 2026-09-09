# Watch progression receipts

Work order for `ou-watch-progression-receipts`, following the
[first-slice contract](../../product/2026-09-08-workout-only-first-slice.md) and
[phone inbox work order](2026-09-08-reliable-phone-outcome-inbox.md).

## Contract

The Watch reads the same canonical `ProgressionInboxItem` as the phone. A schema-1
workout keeps its frozen copy, XP, level transitions and compact reveal. A schema-2
workout shows its raw workout XP separately from effective Stats at the receipt's
`progression.asOf`: signed changes and collateral skills remain visible. Those
snapshots describe the saved transaction, not a new live Stats fetch.

A correction opens immediately as neutral stored facts, without a workout reveal,
XP award, loot or celebration haptic. A workout's level-up haptic depends on actual
level increases in its authoritative snapshot, including collateral skills. The
correction category uses the canonical workout-outcome route and View levels action.

Only a successfully validated, exact-ID canonical response can supply result facts.
Notification text remains bounded fallback copy. Only an accepted presentation
that actually renders may enqueue its seen receipt. Its captured connection and
presentation identity must survive through the real SwiftUI render callback.
Configuration changes retire pending reads and receipt completions; an old response
must not overwrite a new connection or acknowledge its same-ID event. The actual
`configure(settings:)` observer must watch saved configuration generations.

## Mini tasks

- [x] Reproduce missing correction category, collateral level-up selection and a
  held old fetch crossing a connection change with signed Watch tests.
- [x] Consume the shared strict union client; validate exact canonical identity;
  scope deduplication and seen retries; reject cancelled or replaced work.
- [x] Render schema-2 raw XP and signed Stats separately; render corrections
  immediately; reset reveal state for every accepted presentation.
- [x] Prove schema-1 compatibility, correction neutrality, negative/collateral
  Stats, captured render identity, retry and real Settings retirement.
- [x] Run signed Watch-hosted tests and a generic Release Watch build; inspect a
  Simulator rendering when the local runtime supports it.

## Ownership and gates

This branch owns the Watch outcome/coordinator files, the small stored-action
integration in `IronroadWatchApp.swift`, related Watch tests and this work order.
The phone builder owns the shared union client. Root owns
integration, roadmap publication and PRs. Use dedicated DerivedData
`/tmp/ironroad-watch-progression-derived-data`, at most two build jobs, and the
session-owned Watch Simulator `E385D653-4B76-40F6-9B32-D8F33E027828` paired with
`70022992-3D9F-495C-AAA2-BA56C80E8CA5`.

```sh
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
  -destination 'platform=watchOS Simulator,id=E385D653-4B76-40F6-9B32-D8F33E027828' \
  -derivedDataPath /tmp/ironroad-watch-progression-derived-data -jobs 2 \
  -parallel-testing-enabled NO \
  -maximum-concurrent-test-simulator-destinations 1 test

xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
  -configuration Release -destination 'generic/platform=watchOS Simulator' \
  -derivedDataPath /tmp/ironroad-watch-progression-derived-data -jobs 2 \
  CODE_SIGNING_ALLOWED=NO build
```

## HANDOFF NOTES

Source baseline `4d52d6b`, claim `f476e47`, shared client integrated at `fe3aaa2`.
The Watch baseline predates the phone's
connection ownership fixes: its receipt/foreground sets were unscoped, Settings
was configured once, and an old awaited fetch could replace a new connection's
screen. This work includes the bounded Watch guards needed for the union consumer.

Implemented behavior:

- The actual Settings observer retires reads, presentations and in-flight receipt
  ownership synchronously when a saved configuration generation changes.
- Reads are owned by the coordinator. An atomic cancellation/join decision lets a
  live duplicate keep its request, and lets a new request replace a cancelled old
  one before the old client completes. Retired completions cannot clear successors.
- The real SwiftUI sheet carries its accepted UUID/generation through rendering
  and stored actions. View levels opens the existing Watch Skills screen and its
  current-settings refresh. Repeated View levels keeps that destination selected.
  View workout/Open loot retain their existing dismiss behavior.
- Failed seen intent retries in memory on the Watch's foreground refresh, saved
  connection update or Retry sync action. Same-read-scope notification-key rotation
  preserves pending intent; another read scope cannot acknowledge it. This does not
  introduce a durable Watch receipt queue: server `seenAt` remains authoritative
  across relaunch, and the phone's durable inbox is unchanged.

Runtime evidence (owned Simulator, no bundled world credentials, synthetic test
settings only):

| Gate | Result |
| --- | --- |
| Baseline category/collateral haptic/old connection regression | **RED**, 14 tests / 2 suites, 4 assertions; `/tmp/ironroad-watch-progression-red.log` |
| Cancelled old read, immediate same-ID foreground replacement | **RED**, 17 tests / 1 suite, 3 assertions; `/tmp/ironroad-watch-progression-cancellation-red2.log` |
| Actual sheet render callback deliberately omitted | **RED**, 18 tests / 1 suite, 1 assertion; `/tmp/ironroad-watch-progression-render-red2.log` |
| Live duplicate joined before original caller cancellation | **RED**, 28 tests / 2 suites, 2 assertions; `/tmp/ironroad-watch-progression-joined-red.log` |
| Final signed Watch-hosted suite | **GREEN**, 29 tests / 2 suites, exit 0; `/tmp/ironroad-watch-progression-final-green.log` |
| Generic Release Watch compilation | **GREEN**, exit 0; `/tmp/ironroad-watch-progression-release.log` |

The final suite includes the real app-sheet acknowledgement, exact-ID validation,
captured same-ID actions across scopes, held receipt completion through read/key
rotation, foreground retry after the sheet is dismissed, and native Stats component
exports that assert visible pixels. The initial ImageRenderer export of a Watch
ScrollView was blank despite valid dimensions; it is not visual evidence. The
repaired exports render the actual reusable Stats component and reject blank images.
Final tested source is `87a3a61`; the signed result bundle is
`/tmp/ironroad-watch-progression-derived-data/Logs/Test/Test-IronroadWatch-2026.09.09_12-12-01-+0100.xcresult`.

The actual correction sheet was captured from the Simulator during the hosted
test at `/tmp/ironroad-watch-correction-runtime.png` and inspected. Native component
exports show +5 Chest current XP separately from the raw 250 workout XP fixture,
collateral +100 Endurance and −100 Prayer; correction rows remain neutral. These
are Simulator/component observations. Physical APNs/haptics and VoiceOver remain
operator proof and must not be reported as completed from these results.
The inspected component exports are also copied to
`/tmp/ironroad-watch-current-stats-component.png` and
`/tmp/ironroad-watch-correction-component.png` for integration review.

Final integration at `9ad9049373998aa65cc79800e222bccf41b0034b` reran the full
signed Watch scheme after Shared/Core/project changes: **29 tests / 2 suites**,
30 parameterized executions, no skips or failures. Result:
`/tmp/ironroad-w7-watch-integrated.xcresult`; log:
`/tmp/ironroad-w7-watch-integrated-tests.log`. The generic Watch Simulator
Release build also passed (`/tmp/ironroad-w7-watch-integrated-release.log`).
Root independently inspected the correction runtime and signed Stats component.
The dedicated pair was shut down after these runs. Later iPhone-only parchment
changes must preserve the Watch input contents before reusing this evidence.
