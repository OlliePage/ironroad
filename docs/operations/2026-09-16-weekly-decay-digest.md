# Weekly decay warnings — implementation and qualification

Draft [PR #114](https://github.com/OlliePage/ironroad/pull/114), roadmap node `nt-decay-warnings`, branch `Codex/weekly-decay-digest`. Digest implementation began at `62709616`; the September 21 continuation adds live skill markers. This continues the preserved September 8 plan with current projection and migration contracts. Stacked on [PR #106](https://github.com/OlliePage/ironroad/pull/106), which repairs legacy account isolation used by the forecast.

> **On since 27 December 2026, 14:25 UTC (Server v43).** Ollie: "Switch them on". What was checked, and how to turn it
> off, is in [the release record](2026-12-27-decay-warnings-on.md). Below is the history from before that.

## Result

After successful nightly decay, compare the same account's current totals with its canonical projection 48 hours ahead. Recorded inputs use their stamped scoring versions; legacy inputs use the same read-only plan as nightly decay. Both respect effective pauses, including the 28-day annual allowance. Forecasting never writes XP or changes a level.

If any skill would drop a level, persist one immutable inbox receipt listing its current and projected level/XP. Push copy names the skill(s) at risk and carries the first at-risk skill's bundled art, never merely a count (`nt-decay-warning-ux`, D1/D2, 22 and 24 September — reverses this section's original "counted, anonymised" design; see `docs/superpowers/specs/2026-09-23-decay-warning-ux-design.md`). The per-account seven-day limit, receipt and delivery intents share one transaction, so restarts and long clock jumps cannot create a catch-up barrage or a partial fan-out. A failed digest retries on the next scan without repeating the day's successful decay.

Migration `v41-decay-digest` adds event and delivery tables without rebuilding existing workout/correction data. Delivery uses the existing leased outbox, retries and registration checks, expires after 24 hours, and is canceled at claim if the player has since disabled decay warnings. Preference-off receipts remain available in the inbox. Seen acknowledgments are scoped and monotonic.

## Compatibility and activation

`DECAY_DIGEST_ENABLED` defaults to false and accepts only true/false/1/0 (case-insensitive). It controls new receipt creation and the opt-in live forecast read; it does not erase receipts or revoke previously queued deliveries. Push delivery additionally requires `PUSH_ENABLED` and the player's decay-warning preference. The QA server accepts the same digest flag but keeps its existing push-isolated behavior.

**`nt-decay-warning-ux` compatibility note (second review, should-fix; corrected third review — the table names below were wrong):** `DecayDigestOutcomePayload` stays `schemaVersion`/`contentVersion` 1, and `validated()` requires the stored `presentation` to equal `DecayDigestContentV1.make(skills:forecastAt:)` recomputed fresh — so a receipt written before D1/D2's copy change (hedged, counted-only wording) now fails that check and reads as corrupt, and a pre-D1/D2 phone or Watch build rejects a post-change receipt as `inconsistentPresentation` the same way. Since the flag has stayed false throughout production (no receipt has ever been delivered to a real installed client), production has no pre-D1/D2 receipts to purge — only a QA rig that ran an earlier `DECAY_DIGEST_ENABLED=true` build needs a reset. If one does, delete in this order, and only these two tables: first every row in `decay_digest_push_delivery` (it holds an `ON DELETE RESTRICT` foreign key into the event table, so it must go first), then the corresponding rows in `decay_digest_event` — never `skill_decay_event`, which is the canonical Atrophy log `SkillTotals.decayed` sums and the new ledger row (D3) reads; deleting it would restore XP that decay already removed. Treat this build (the one carrying D1/D2/D3, 24 September) as the new minimum on both phone and Watch — the "both compatible app versions" gate above means this build or later, not merely "the schema-1 build."

Updated clients send `X-Ironroad-Decay-Digest: 1` on inbox reads, detail reads and seen acknowledgments. Other values and absent headers exclude digests before pagination/counting and return not-found for digest detail/seen. The phone and Watch show forecast detail without reward celebration or workout copy. The View skills action opens Skills.

Updated skills clients separately send `X-Ironroad-Decay-Forecast: 1`. With the flag enabled, `/skills` returns one coherent canonical current snapshot and its 48-hour forecast. The same read transaction supplies both; it writes no XP, receipts or deliveries. Old requests retain their existing materialized totals and response shape. Invalid or mismatched snapshots fail closed.

Phone and Watch tiles showed “Level may fall within 48 hours” for affected skills at the time this section was written; `nt-decay-warning-ux` (D1, 22 September) replaced that hedge with `SkillDecayForecastContent.warning`, "Drops a level within 48 hours unless you practise" — no "may"/"might"/"could", the same definite-copy rule the push and receipt now follow. This describes upcoming risk, not active decay or a countdown. Warnings expire after five minutes and clear on refresh, failure, account/configuration changes and reported XP/pause mutations. In-flight responses are invalidated after mutations. Disk caches strip forecasts, so offline totals cannot restore stale warnings.

Keep the flag false until native compilation/tests, pinned Linux Swift 6.2.4 and SQLite migration rehearsal are qualified and both compatible app versions — this build or later, so the named-and-illustrated push is understood by every installed client (`nt-decay-warning-ux`, D2) — are installed. **D3, the Atrophy XP-history row, is not behind this flag or this gate.** `/skills/{skill}/ledger` checks only the client's own `X-Ironroad-Decay-Ledger: 1` header, not `DECAY_DIGEST_ENABLED`, so as soon as this branch's server deploys, any installed client sending that header — this build or later — starts seeing Atrophy rows, independent of when (or whether) the flag above is switched on. An older client that has never heard of the header simply never sends it and sees nothing new. If Ollie wants the Atrophy rows held back until the same compatible-version gate as D1/D2, the ledger route needs its own flag check added; today it has none. Apply the existing production runbook's snapshot/rehearsal and deployment gates separately. This task does not deploy or change devices.

## Verification

**PASS: 2,393 portable Swift tests in 283 suites** after current-master integration on September 21 (`markers-integrated-full-20260921.log`); the pre-integration marker run passed 2,383 tests in 281 suites (`markers-full-20260921.log`), including the new forecast contract, coherent route and read-only persistence regressions. The focused marker run passed 39 tests in five suites. Independent scoped reviews found no remaining concrete server or client blocker. Native tests were added for freshness, cache removal, account changes, late responses, expiry and tile accessibility. Watch-target tests have compilation evidence only; iOS-only tests still lack compilation and execution evidence. Direct phone pause-hook and Watch canonical-arrival marker integration tests remain an acceptance gap. The previous September 20 run passed 2,369 tests in 279 suites (`full-20260920.log`). The earlier September 16 run had seven issues in new fixtures, all corrected without production changes: valid migration parents, consistent history, actual level thresholds, and a pause calendar that distinguishes yearly allowance renewal. The added cross-year regression covers both recorded and legacy paths. The service retry regression was observed failing against the first implementation, then fixed and independently reviewed. Core, persistence, API compatibility and runtime received scoped reviews; the two findings (player wording and digest retry) were fixed.

Unsigned generic Watch Debug build and Watch build-for-testing passed on Xcode 26.6 (17F113). The marker continuation also passed Watch build-for-testing (`native/markers-watch-tests.log` and its explicit external result bundle). These prove compilation, not test execution or device acceptance. Both generic iOS and iOS Simulator attempts were rejected before compilation: Xcode reports iOS 26.5 is not installed. No SDK install was attempted. The active command-line tools are Swift 6.2.3; the pinned Linux Swift 6.2.4 gate remains pending because the configured Docker daemon is unavailable.

September 21 integration: parent PR #106 is open at `06396d173ba449c88ea0d7bae5763ca696d49cba`, a normal merge of `origin/master` revision `9b4e5d3a` with 2,349 portable tests passing. This branch integrates that parent, including approved Power/receipt and inventory changes. One native receipt-heading conflict was resolved to retain “CURRENT → PROJECTED” for forecasts and “RECORDED SKILL CHANGES” for workout receipts. Generated roadmap conflicts were rebuilt from the merged graph; all 332 master nodes are preserved exactly before the task status update. The integrated portable gate and Watch build-for-testing pass (`native/markers-integrated-watch-tests.log`). Independent staged-merge review found no actionable defect. No other session owns the digest node, and v41 remains available on master.

## Pinned Linux qualification — 22 September 2026

The exact `327e11a057d681f5843e0384ebf7c4f902b60456` source export passes **2,393 tests in 283 suites** using ARM64 Linux Swift 6.2.4 from the Dockerfile's pinned image digest (`194964e01e2d1ad9bb51f547fb7edf91c01c48be6c7a16cd62ec7f1e1ef16b36`). This supersedes the unavailable-daemon hold above. The existing `pr96` Colima VM was recovered through its explicit task endpoint; its root disk, data disk and downloads resolve on the verified external SSD. The global Docker context was not switched.

Evidence lives under the existing scratch directory's `linux-20260922/child-327e11a0/`: `linux-full.log`, `source-receipt.json`, source archive and minimal source provenance. The allowlisted export is 27,079,989 bytes; all 742 source hashes, including `Package.resolved`, were checked. No credentials, live database or agent-state root was copied. The isolated migration regressions pass on Linux SQLite 3.37.2; this is not an exact production-image startup or rehearsal against a retained production snapshot.

Fresh native reconnaissance still finds no eligible iOS destination because iOS 26.5 is missing, and no existing SSD simulator device suitable for native execution. Preserve the prior Watch compilation evidence; do not rerun unchanged gates merely to generate a newer date.

## Apple qualification on the Xcode laptop — 22 September 2026

Ollie's laptop has Xcode 27.0 (27A266a) with the iOS 26.5 (23F77) and watchOS 26.5 Simulator runtimes, which closes the platform hold above. Current master (`5216c7fe`) was merged in first; only the two generated roadmap pages conflicted, and the graph merged identically through `merge_graph.py`.

- **iOS compile: the first real build found a defect.** `AppsTests/Shared/ReadSnapshotCacheTests.swift` did not compile: `#require(cache.load(scope:))` needs an inner `try` because `load` throws. Fixed; no production code changed. Every other iOS target compiled.
- **Portable suite:** 2,407 tests in 285 suites pass on macOS after the master merge.
- **iPhone 17 Pro, iOS 26.5, full scheme:** all unit tests pass (89 XCTest, 351 Swift Testing in 47 suites), including the marker lifecycle, expiry, cache, late-response and accessibility tests. Of 36 UI tests, 5 are skipped (unconfigured acceptance) and 5 fail: inventory drag and zero balance, compact layout, screen tour, and overlay switching. The same five fail identically on clean master `1ad1f979` on the same Simulator, so this branch did not cause them; they are filed as a separate task.
- **Apple Watch Series 11 (46 mm), watchOS 26.5:** 101 tests in 10 suites pass. Two new tests close the Watch canonical-arrival gap. `canonicalArrivalClearsVisibleDecayWarning` uses an inactive hub, so only the arrival hook can clear a visible marker. `canonicalArrivalRetiresInFlightForecast` shows that a forecast read in flight when a result arrives never publishes its warning. Removing `skills.invalidateDecayWarnings()` from `WatchWorkoutHub.canonicalDidChange` makes both fail; the hook was restored.
- **Phone acceptance on the Simulator, closing the phone pause-hook and visual/VoiceOver gap.** `IronroadDecayWarningAcceptanceTests` runs the real app against a disposable QA rig with `DECAY_DIGEST_ENABLED=true` on a dedicated iPhone 17 Pro Max (iOS 26.5). It passes. With a fresh forecast, the Prayer tile shows the down-arrow marker and VoiceOver reads "Prayer, level 5: 10 per cent to next level, Level may fall within 48 hours". No other tile is marked, and nothing reads as active decay. Pausing decay in Settings removes the marker and the spoken warning, and the server forecast becomes empty. Ending the pause lets the next fresh forecast restore the marker.

The acceptance run also exposed a pre-existing server defect outside this branch. When an earlier pause exists that year, `POST /decay/pause` sometimes returns `endsByAllowanceAt` earlier than `startedAt`. It reports the previous pause's end when the new zero-length interval is dropped (`SQLiteDecayPauseStore.state`). The phone correctly rejects the reply and shows "could not confirm the pause state" until its next read. It is filed as its own fix. Run the acceptance on a freshly reset rig, whose first pause is unaffected.

### Running the phone acceptance

Since 28 December 2026 one command does all of this: `python3 tools/qa/check_train.py journeys IronroadDecayWarningAcceptanceTests`. By hand:

The QA clock must stay at offset 0: the phone refuses a forecast stamped ahead of its wall clock. Seed risk with a mindful-minutes award dated 7.5 days ago instead. Prayer's 7-day grace has then just ended, so a 3-minute award (408 XP) is still level 5 now and projects to level 4 within 48 hours; it keeps doing so for about a day. Follow the [QA rig walkthrough](qa-rig.md#walkthrough) for the certificate and a fresh `reset`, then:

```sh
DECAY_DIGEST_ENABLED=true PUSH_ENABLED=false WORKOUT_XP_FINALIZATION_POLICY=immediateNeutral \
  swift run ironroad-qa-server
# POST /awards/derived with the app write key:
# {"awardID":"derived-<lowercase uuid>","source":"healthkit.mindful-minutes","skill":"prayer",
#  "xp":408,"occurredAt":"<now minus 7.5 days, RFC 3339 UTC>","formulaVersion":5}
# GET /skills with the read key and X-Ironroad-Decay-Forecast: 1 must list only prayer.
export TEST_RUNNER_IRONROAD_DECAY_ACCEPTANCE_URL=https://localhost:8443
export TEST_RUNNER_IRONROAD_DECAY_ACCEPTANCE_READ_KEY=<READ_API_KEY>
export TEST_RUNNER_IRONROAD_DECAY_ACCEPTANCE_SKILL=prayer
export TEST_RUNNER_IRONROAD_DECAY_ACCEPTANCE_SETUP_CODE="$(python3 tools/connection/setup_code.py \
  --env qa/data/qa.env --url https://localhost:8443)"
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -configuration Debug \
  -destination "platform=iOS Simulator,id=<dedicated phone>" -parallel-testing-enabled NO \
  -only-testing:IronroadUITests/IronroadDecayWarningAcceptanceTests test
```

Keep the runner log private: XCTest's typing events contain the setup code. The test's own attachments show only Stats and a redacted hierarchy. On Xcode 27, any XCUI call from this async test's teardown after a failure hung the runner. The teardown therefore makes none, and a failed run ends normally.

## Remaining node scope and next session

Weekly digests, immutable inbox detail and live tile markers are implemented. The Apple compile, native execution and Simulator acceptance gates are complete, and so is the pinned Linux gate. Preserve the distinction between upcoming level-drop risk and active decay; historical receipts and cumulative loss cannot establish live state.

Still outside merge, owed before `live`:

- **Deployment gates.** Merging does not deploy. The next production deploy of master carries additive migration `v41-decay-digest` whatever the flag says, so that deploy must follow `production-runbook.md`: a retained snapshot, `rehearse-sqlite-migrations.sh` on a disposable copy, and exact-image startup.
- **Enabling the flag.** Keep `DECAY_DIGEST_ENABLED` false until both compatible app versions are installed on the physical phone and Watch.
- **Physical-device checks.** Physical VoiceOver traversal and on-device push delivery of the weekly digest are unproved.

## Storage and continuation

Source worktree: `/Volumes/2TB SSD_Storage/MacOffload/Development/Worktrees/ironroad/weekly-decay-digest`.

Scratch: `/Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/weekly-decay-digest-20260916`. Shared Swift cache: `/Volumes/2TB SSD_Storage/MacOffload/Development/Cache/swift/decay-account-isolation`. Disposable build directories are excluded from Time Machine; unique source and this report are retained. No live databases are copied or modified.

Native receipt/logs live in scratch `native/`. Native compilation cache briefly reached 25 GiB despite a 6 GiB estimate; it self-truncated after the build. On September 21 the portable build measured 2.7 GiB, all retained native outputs 1.91 GiB and task temporary files 65 MiB. The SSD ended this marker build with 774 GiB free; the internal disk had 29 GiB free, below the 30 GiB warning threshold. All new build outputs stayed external. Simulator devices currently point internally and no simulator was booted or created. One 2,754-byte Xcode error bundle that ignored TMPDIR was moved from its recorded OS temporary path to `native/ios-destination-error.xcresult`; subsequent commands set an explicit external result bundle. No broad diagnostic copies or live databases were created.

The public GitHub Pages roadmap is republished from the roadmap-only master commit. The separate Claude artifact preview could not be updated because no artifact publishing tool is available in this session.
