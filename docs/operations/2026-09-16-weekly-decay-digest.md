# Weekly decay warnings — implementation and qualification

Draft [PR #114](https://github.com/OlliePage/ironroad/pull/114), roadmap node `nt-decay-warnings`, branch `Codex/weekly-decay-digest`. Digest implementation began at `62709616`; the September 21 continuation adds live skill markers. This continues the preserved September 8 plan with current projection and migration contracts. Stacked on [PR #106](https://github.com/OlliePage/ironroad/pull/106), which repairs legacy account isolation used by the forecast.

## Result

After successful nightly decay, compare the same account's current totals with its canonical projection 48 hours ahead. Recorded inputs use their stamped scoring versions; legacy inputs use the same read-only plan as nightly decay. Both respect effective pauses, including the 28-day annual allowance. Forecasting never writes XP or changes a level.

If any skill would drop a level, persist one immutable inbox receipt listing its current and projected level/XP. Push copy contains only the number of distinct skills at risk. The per-account seven-day limit, receipt and delivery intents share one transaction, so restarts and long clock jumps cannot create a catch-up barrage or a partial fan-out. A failed digest retries on the next scan without repeating the day's successful decay.

Migration `v41-decay-digest` adds event and delivery tables without rebuilding existing workout/correction data. Delivery uses the existing leased outbox, retries and registration checks, expires after 24 hours, and is canceled at claim if the player has since disabled decay warnings. Preference-off receipts remain available in the inbox. Seen acknowledgments are scoped and monotonic.

## Compatibility and activation

`DECAY_DIGEST_ENABLED` defaults to false and accepts only true/false/1/0 (case-insensitive). It controls new receipt creation and the opt-in live forecast read; it does not erase receipts or revoke previously queued deliveries. Push delivery additionally requires `PUSH_ENABLED` and the player's decay-warning preference. The QA server accepts the same digest flag but keeps its existing push-isolated behavior.

Updated clients send `X-Ironroad-Decay-Digest: 1` on inbox reads, detail reads and seen acknowledgments. Other values and absent headers exclude digests before pagination/counting and return not-found for digest detail/seen. The phone and Watch show forecast detail without reward celebration or workout copy. The View skills action opens Skills.

Updated skills clients separately send `X-Ironroad-Decay-Forecast: 1`. With the flag enabled, `/skills` returns one coherent canonical current snapshot and its 48-hour forecast. The same read transaction supplies both; it writes no XP, receipts or deliveries. Old requests retain their existing materialized totals and response shape. Invalid or mismatched snapshots fail closed.

Phone and Watch tiles show “Level may fall within 48 hours” for affected skills. This describes upcoming risk, not active decay or a countdown. Warnings expire after five minutes and clear on refresh, failure, account/configuration changes and reported XP/pause mutations. In-flight responses are invalidated after mutations. Disk caches strip forecasts, so offline totals cannot restore stale warnings.

Keep the flag false until native compilation/tests, pinned Linux Swift 6.2.4 and SQLite migration rehearsal are qualified and both compatible app versions are installed. Apply the existing production runbook's snapshot/rehearsal and deployment gates separately. This task does not deploy or change devices.

## Verification

**PASS: 2,393 portable Swift tests in 283 suites** after current-master integration on September 21 (`markers-integrated-full-20260921.log`); the pre-integration marker run passed 2,383 tests in 281 suites (`markers-full-20260921.log`), including the new forecast contract, coherent route and read-only persistence regressions. The focused marker run passed 39 tests in five suites. Independent scoped reviews found no remaining concrete server or client blocker. Native tests were added for freshness, cache removal, account changes, late responses, expiry and tile accessibility. Watch-target tests have compilation evidence only; iOS-only tests still lack compilation and execution evidence. Direct phone pause-hook and Watch canonical-arrival marker integration tests remain an acceptance gap. The previous September 20 run passed 2,369 tests in 279 suites (`full-20260920.log`). The earlier September 16 run had seven issues in new fixtures, all corrected without production changes: valid migration parents, consistent history, actual level thresholds, and a pause calendar that distinguishes yearly allowance renewal. The added cross-year regression covers both recorded and legacy paths. The service retry regression was observed failing against the first implementation, then fixed and independently reviewed. Core, persistence, API compatibility and runtime received scoped reviews; the two findings (player wording and digest retry) were fixed.

Unsigned generic Watch Debug build and Watch build-for-testing passed on Xcode 26.6 (17F113). The marker continuation also passed Watch build-for-testing (`native/markers-watch-tests.log` and its explicit external result bundle). These prove compilation, not test execution or device acceptance. Both generic iOS and iOS Simulator attempts were rejected before compilation: Xcode reports iOS 26.5 is not installed. No SDK install was attempted. The active command-line tools are Swift 6.2.3; the pinned Linux Swift 6.2.4 gate remains pending because the configured Docker daemon is unavailable.

September 21 integration: parent PR #106 is open at `06396d173ba449c88ea0d7bae5763ca696d49cba`, a normal merge of `origin/master` revision `9b4e5d3a` with 2,349 portable tests passing. This branch integrates that parent, including approved Power/receipt and inventory changes. One native receipt-heading conflict was resolved to retain “CURRENT → PROJECTED” for forecasts and “RECORDED SKILL CHANGES” for workout receipts. Generated roadmap conflicts were rebuilt from the merged graph; all 332 master nodes are preserved exactly before the task status update. The integrated portable gate and Watch build-for-testing pass (`native/markers-integrated-watch-tests.log`). Independent staged-merge review found no actionable defect. No other session owns the digest node, and v41 remains available on master.

## Pinned Linux qualification — 22 September 2026

The exact `327e11a057d681f5843e0384ebf7c4f902b60456` source export passes **2,393 tests in 283 suites** using ARM64 Linux Swift 6.2.4 from the Dockerfile's pinned image digest (`194964e01e2d1ad9bb51f547fb7edf91c01c48be6c7a16cd62ec7f1e1ef16b36`). This supersedes the unavailable-daemon hold above. The existing `pr96` Colima VM was recovered through its explicit task endpoint; its root disk, data disk and downloads resolve on the verified external SSD. The global Docker context was not switched.

Evidence lives under the existing scratch directory's `linux-20260922/child-327e11a0/`: `linux-full.log`, `source-receipt.json`, source archive and minimal source provenance. The allowlisted export is 27,079,989 bytes; all 742 source hashes, including `Package.resolved`, were checked. No credentials, live database or agent-state root was copied. The isolated migration regressions pass on Linux SQLite 3.37.2; this is not an exact production-image startup or rehearsal against a retained production snapshot.

Fresh native reconnaissance still finds no eligible iOS destination because iOS 26.5 is missing, and no existing SSD simulator device suitable for native execution. Preserve the prior Watch compilation evidence; do not rerun unchanged gates merely to generate a newer date.

## Remaining node scope and next session

Keep `nt-decay-warnings` paused on its preserved branch and this implementation PR draft until platform qualification resumes. Weekly digests, immutable inbox detail and live tile markers are implemented. The remaining work is platform and release qualification. Preserve the distinction between upcoming level-drop risk and active decay; historical receipts and cumulative loss cannot establish live state.

Before merge, recheck branch drift and finish the missing iOS build/tests, native execution and release migration qualification. The pinned Linux test gate is now complete. If the platform blocker is unchanged at the next run, keep this checkpoint and advance another ready unclaimed item instead of repeating passed tests. Deployment and physical device changes remain separate authorized work; keep emission disabled.

## Storage and continuation

Source worktree: `/Volumes/2TB SSD_Storage/MacOffload/Development/Worktrees/ironroad/weekly-decay-digest`.

Scratch: `/Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/weekly-decay-digest-20260916`. Shared Swift cache: `/Volumes/2TB SSD_Storage/MacOffload/Development/Cache/swift/decay-account-isolation`. Disposable build directories are excluded from Time Machine; unique source and this report are retained. No live databases are copied or modified.

Native receipt/logs live in scratch `native/`. Native compilation cache briefly reached 25 GiB despite a 6 GiB estimate; it self-truncated after the build. On September 21 the portable build measured 2.7 GiB, all retained native outputs 1.91 GiB and task temporary files 65 MiB. The SSD ended this marker build with 774 GiB free; the internal disk had 29 GiB free, below the 30 GiB warning threshold. All new build outputs stayed external. Simulator devices currently point internally and no simulator was booted or created. One 2,754-byte Xcode error bundle that ignored TMPDIR was moved from its recorded OS temporary path to `native/ios-destination-error.xcresult`; subsequent commands set an explicit external result bundle. No broad diagnostic copies or live databases were created.

The public GitHub Pages roadmap is republished from the roadmap-only master commit. The separate Claude artifact preview could not be updated because no artifact publishing tool is available in this session.
