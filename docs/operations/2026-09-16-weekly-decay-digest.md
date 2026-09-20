# Weekly decay warnings — implementation and qualification

Draft [PR #114](https://github.com/OlliePage/ironroad/pull/114), roadmap node `nt-decay-warnings`, branch `Codex/weekly-decay-digest`. Implementation commit `62709616`; tests cover that code. This continues the preserved September 8 plan with current projection and migration contracts. Stacked on [PR #106](https://github.com/OlliePage/ironroad/pull/106), which repairs legacy account isolation used by the forecast.

## Result

After successful nightly decay, compare the same account's current totals with its canonical projection 48 hours ahead. Recorded inputs use their stamped scoring versions; legacy inputs use the same read-only plan as nightly decay. Both respect effective pauses, including the 28-day annual allowance. Forecasting never writes XP or changes a level.

If any skill would drop a level, persist one immutable inbox receipt listing its current and projected level/XP. Push copy contains only the number of distinct skills at risk. The per-account seven-day limit, receipt and delivery intents share one transaction, so restarts and long clock jumps cannot create a catch-up barrage or a partial fan-out. A failed digest retries on the next scan without repeating the day's successful decay.

Migration `v41-decay-digest` adds event and delivery tables without rebuilding existing workout/correction data. Delivery uses the existing leased outbox, retries and registration checks, expires after 24 hours, and is canceled at claim if the player has since disabled decay warnings. Preference-off receipts remain available in the inbox. Seen acknowledgments are scoped and monotonic.

## Compatibility and activation

`DECAY_DIGEST_ENABLED` defaults to false and accepts only true/false/1/0 (case-insensitive). It controls new receipt creation; it does not erase receipts or revoke previously queued deliveries. Push delivery additionally requires `PUSH_ENABLED` and the player's decay-warning preference. The QA server accepts the same digest flag but keeps its existing push-isolated behavior.

Updated clients send `X-Ironroad-Decay-Digest: 1` on inbox reads, detail reads and seen acknowledgments. Other values and absent headers exclude digests before pagination/counting and return not-found for digest detail/seen. The phone and Watch show forecast detail without reward celebration or workout copy. The View skills action opens Skills.

Keep the flag false until native compilation/tests, pinned Linux Swift 6.2.4 and SQLite migration rehearsal are qualified and both compatible app versions are installed. Apply the existing production runbook's snapshot/rehearsal and deployment gates separately. This task does not deploy or change devices.

## Verification

**PASS: 2,369 portable Swift tests in 279 suites** on September 20 (`full-20260920.log`). The earlier September 16 run had seven issues in new fixtures, all corrected without production changes: valid migration parents, consistent history, actual level thresholds, and a pause calendar that distinguishes yearly allowance renewal. The added cross-year regression covers both recorded and legacy paths. The service retry regression was observed failing against the first implementation, then fixed and independently reviewed. Core, persistence, API compatibility and runtime received scoped reviews; the two findings (player wording and digest retry) were fixed.

Unsigned generic Watch Debug build and Watch build-for-testing both passed on Xcode 26.6 (17F113). These prove compilation, not test execution or device acceptance. Both generic iOS and iOS Simulator attempts were rejected before compilation: Xcode reports iOS 26.5 is not installed. No SDK install was attempted. The active command-line tools are Swift 6.2.3; the pinned Linux Swift 6.2.4 gate remains pending because the configured Docker daemon is unavailable.

September 20 live check: parent PR #106 remains open at `f0c22e0449c43d26ee49f01642a86680c9dc34a0`; `origin/master` is `2bdf912b`. This digest remains stacked on #106. Current master adds Power/receipt presentation changes, so integration with that head and another native gate are required before merge. No other session owns the digest node, and v41 remains available on master.

## Remaining node scope and next session

Keep `nt-decay-warnings` active and this implementation PR draft. The current PR delivers the weekly digest and immutable inbox detail. The roadmap also promises live tile markers, a pre-existing gap: `/skills` exposes cumulative decay but `SkillGridViewModel` always sets `decayDaysRemaining` to nil and Watch tiles have no live marker.

The next implementation slice should add a timestamped, read-only canonical forecast alongside `/skills`, validate it in the shared read client, and display explicit level-drop risk in phone/Watch tiles. Clear expired forecasts and refresh after XP or pause changes. Do not infer live state from a weekly receipt, cumulative decayed XP, or peak minus current level, and do not invent a two-day countdown. Upcoming level-drop risk and actively decaying state are distinct: an active-state signal must independently respect grace, effective pauses and the decay floor.

Before merge, reconcile parent #106 and this branch with current master, including the approved Power/receipt changes, then repeat relevant native gates. Finish the missing iOS build/tests, native execution and pinned Linux/migration qualification. Deployment and physical device changes remain separate authorized work; keep emission disabled.

## Storage and continuation

Source worktree: `/Volumes/2TB SSD_Storage/MacOffload/Development/Worktrees/ironroad/weekly-decay-digest`.

Scratch: `/Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/weekly-decay-digest-20260916`. Shared Swift cache: `/Volumes/2TB SSD_Storage/MacOffload/Development/Cache/swift/decay-account-isolation`. Disposable build directories are excluded from Time Machine; unique source and this report are retained. No live databases are copied or modified.

Native receipt/logs live in scratch `native/`. Native compilation cache briefly reached 25 GiB despite a 6 GiB estimate; it self-truncated after the build. On September 20 the portable build measured 2.7 GiB and native derived data 692 MiB. One 2,754-byte Xcode error bundle that ignored TMPDIR was moved from its recorded OS temporary path to `native/ios-destination-error.xcresult`; subsequent commands set an explicit external result bundle. No broad diagnostic copies or live databases were created.

The public GitHub Pages roadmap is republished from the roadmap-only master commit. The separate Claude artifact preview could not be updated because no artifact publishing tool is available in this session.
