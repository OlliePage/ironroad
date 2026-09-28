# Roadwarden Task 3 configuration receipt

Owner: roadwarden_config subagent / parent Roadwarden completion task.
Measured: 2026-09-24T11:39:31.497520+01:00.
Worktree: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/roadwarden-completion`; branch `Codex/roadwarden-completion`.

## Result

- Added `ROADWARDEN_ENABLED`, default false; accepts case-insensitive true/false and 1/0. Other present values refuse boot.
- Production serving and QA serving graphs forward `configuration.roadwardenEnabled` to `SQLiteStoreSet.randomEventsEnabled`.
- Independent lifting flag unchanged and off by default. Administrative rescore graph deliberately unchanged; no new arrival side effects there.
- No deployment, secrets, saved environment changes, raw event rows, or proof-authority changes.
- New QA integration uses in-memory canonical stores; certainty is injected only into random-event selection odds. Phone capability and a later canonical Health-source award remain required. Missing proof cannot pay; the exact Bag delta pays once, including after graph reconstruction.

## Verification

- Swift 6.3.3, native SwiftPM build system; `./scripts/test.sh` also passed branding and QA Hevy-isolation scan.
- RED: `ServerConfigurationTests/invalidRoadwardenGate`: 1 test / 4 cases failed as expected because absent implementation accepted all invalid values. `red.log` preserves evidence.
- GREEN: 77 tests in 7 suites passed, process exit 0. `green.log` preserves evidence. Includes Roadwarden/lifting persistence and event route regression suites.
- `git diff --check` passed.
- Initial red attempt stopped before compilation because directory creation was still awaiting Time Machine exclusions; ensured all directories existed and reran. No code/test failure was hidden.

Full green command (run from the worktree):

```sh
TMPDIR=/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/roadwarden-completion/config/tmp CLANG_MODULE_CACHE_PATH=/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/roadwarden-completion/config/module-cache SWIFT_MODULECACHE_PATH=/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/roadwarden-completion/config/module-cache ./scripts/test.sh --scratch-path /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/roadwarden-completion/config/swift-build --cache-path /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/roadwarden-completion/config/cache --config-path /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/roadwarden-completion/config/swift-config --security-path /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/roadwarden-completion/config/swift-security --build-system native --jobs 4 --filter 'ServerConfigurationTests|QAServerConfigurationTests|QARoadwardenConfigurationTests|SQLiteRandomEventStoreTests|SQLiteLiftingVisitorTests|RandomEventRouteTests'
```

The red command used the same environment and paths with `--filter 'ServerConfigurationTests/invalidRoadwardenGate'`.

## Storage and cleanup

- Verified SSD mounted/writable at `/Volumes/2TB_SSD_Storage`, UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851` before writes. Estimated Swift output under 10 GiB; actual sizes below.
- Explicit task-specific Swift scratch/cache/config/security and per-process temporary/module-cache paths; compiler effective module cache is also external beneath `swift-build/arm64-apple-macosx/debug/ModuleCache`.
- All six rebuildable directories (`swift-build`, `cache`, `module-cache`, `tmp`, `swift-config`, `swift-security`) excluded through `tmutil addexclusion`, each exit 0. Worktree and this receipt are not excluded.
- Shared Swift output retained for parent verification. Parent owns subsequent cleanup after all active build users stop. Successful rebuildable output may be removed 48 hours after accepted completion; retain this receipt/logs at least 90 days. No state copies made.
- Small scratch drafts removed after source equivalence verification:
- /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/roadwarden-completion/config/QARoadwardenConfigurationTests.swift.pending: 6925 bytes, drafting aid, canonical source verified before removal.
- /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/roadwarden-completion/config/config-tests.pending: 1166 bytes, drafting aid, canonical source verified before removal.

```
2.8G	/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/roadwarden-completion/config/swift-build
416M	/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/roadwarden-completion/config/cache
 60M	/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/roadwarden-completion/config/module-cache
 73M	/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/roadwarden-completion/config/tmp
Filesystem        Size    Used   Avail Capacity iused ifree %iused  Mounted on
/dev/disk3s1s1   228Gi    11Gi    32Gi    27%    453k  332M    0%   /
/dev/disk8s1     1.8Ti   1.4Ti   408Gi    79%     21M  4.3G    0%   /Volumes/2TB_SSD_Storage
```
