# Mindful XP overlap protection and receipt inspection

## Finding and change

The prior phone implementation deduplicated sample IDs only, minted a random
award ID, and excluded sleep but not other mindful records. Different Health
records covering the same time could therefore earn twice. The supplied
screenshot alone cannot establish whether its three records overlapped;
no live Health database was read and no historical XP was adjusted.

New awards use stable Health UUID identities. Protected, account-scoped local
state retains a merged union of processed intervals, so overlapping time cannot
earn again across batches, retries, restarts or enable/disable cycles. The XP
formula and server request shape are unchanged. Sleep and processed intervals
are excluded as one union; valid separate sessions still earn normally.

Old v1 documents recover intervals through one full Health read of known IDs.
Their totals, old random award IDs and queued request bytes remain intact.
If any legacy record is no longer readable, pre-upgrade time cannot safely be
credited again: a saved cutoff excludes it and Settings explains that hold.
A session spanning that cutoff can still earn for subsequent time. This can
withhold a genuinely new late-arriving old record; it never guesses or refunds.

Prayer history now opens a receipt with XP, occurrence time and award ID, plus
an exact, read-only Health lookup for source app/bundle, start/end, duration,
sample ID and optional device. Legacy sample-to-award mappings take precedence.
Missing records and disabled access show an explicit unavailable explanation.
Connection changes, cancellation, foreground changes and opt-in state gate reads.
Source metadata is memory-only; Health intervals stay in the protected local
store, excluded from backup. No raw measurements or source metadata go to the server.

## Verification

- Full portable Swift suite: 3,365 tests passed, process exit 0.
- Real PrayerAwardStore and PrayerAwardPersistence portable harness: 15 tests
  passed, independently rerun by the root agent. Only platform/network boundary
  types are stubbed; tests use the real outbox shape, store and persistence.
- Before the fix, the new store regression run failed 17 assertions. It showed
  duplicate overlap credit, unstable IDs and unsafe legacy replay behaviour.
- iOS SDK checks: Core, all 179 app Swift files and native PrayerAwardStoreTests
  typechecked successfully against the iOS SDK.
- Exact identity tests cover stable IDs, legacy precedence, malformed IDs and
  ambiguous mappings; union tests cover overlapping sleep and processed time.
- Independent source review found no blockers. Brand, art and whitespace checks pass.
- New screen is included in the regenerated Xcode project. Unrelated generated
  Watch scheme drift was removed.

## Qualification holds

Update, 1 October: the Metal component and native build holds are resolved.
Physical-device tests are waiting for the phone to be unlocked. See
[the native qualification receipt](2026-10-01-mindful-native-verification.md).
The following records the original 30 September state.

Full native build failed because the Metal toolchain is missing. Xcode also
reports CoreSimulator 1051.55.0 versus required 1171.7.0 and a CoreDevice plugin
symbol mismatch. No simulator runtime was available. SDK checking and portable
store execution do not establish a complete app build, tap/VoiceOver behaviour,
HealthKit permission behaviour or physical-device acceptance. Keep the PR draft
until the native toolchain is repaired and those checks run. No install,
deployment, production mutation or historical XP repair occurred.

Roadmap node: pr-mindful-dedup. Roadmap files travel in this PR; no direct master
push. The Claude live artifact publisher is unavailable in this tool session,
so its preview was not republished. The existing shared pre-push hook was
preserved; its old SSD default required the supported per-process
IRONROAD_ROADMAP_SCRATCH_ROOT override to this task's verified external scratch.
The gate stays enabled.

## Artifact receipt

- Owner: Codex mindfulness-award-inspection task; branch Codex/mindfulness-award-inspection.
- Source/base: origin/master ca0a1652; source files remain in the worktree.
- Created: 30 September 2026. No user Health data or live agent state was copied.
- Volume: /Volumes/1TB_SSD_Storage, UUID F4A058E2-EB97-4268-A3B0-E4D8147C3AD2,
  verified mounted and writable before writes.
- Worktree: MacOffload/Development/Worktrees/ironroad/mindfulness-award-inspection,
  measured 944 MiB. Unique source is retained for the PR.
- Scratch: MacOffload/Development/Scratch/ironroad/pr-mindful-dedup, measured
  4.8 GiB including builds, dependency checkouts, SDK modules, test fixtures and logs.
- Reusable cache: MacOffload/Development/Cache/swift. Process temp and module
  caches are under the task scratch. Build/DerivedData/packages excluded through
  supported Time Machine controls; the worktree itself is not excluded.
- Portable fixture inputs: PrayerAwardStore.swift, PrayerAwardPersistence.swift,
  PrayerAwardStoreTests.swift, RecoveryEnergyScopeIdentity.swift, the outbox type
  from CardioAwardPersistence.swift and the compiled Core module. Source-copy
  budget below 1 MiB; actual fixture sources below 30 KiB, executable/logs about
  12 MiB. Purpose: execute regression assertions without HealthKit/Simulator.
- Key logs: full-tests.log, prayer-portable-red.log,
  prayer-portable-root-verified.log, ios-build.log and sdk-check/*.log.
  Reproduction helpers: run-prayer-portable.py and sdk-check.py in scratch.
- Storage checks: internal available 56 GiB before, 55 GiB after; SSD 900 GiB
  before, 896 GiB after. Inspected internal Xcode/Swift caches total under 22 MiB;
  no new internal build directory was used. OS/concurrent activity remains possible.
- Retention: qualification hold; root task owns follow-up. Review by 14 October
  2026. Retain logs and helpers until native qualification resolves, then keep
  failure evidence 14 days; retain this report at least 90 days. Remove eligible
  rebuildable outputs only after checking active users and preserving unique work.
