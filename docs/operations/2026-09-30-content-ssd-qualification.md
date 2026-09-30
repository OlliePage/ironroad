# Content-tool storage qualification — 30 September 2026

PR #190 originally targeted the diaries branch because the content tool was not on master. PR #125 is now merged (`f5e01087`, verified live); #190 has one unique original commit, `2e746aba`. Merging current master into its existing `claude/content-ssd-path` branch preserves shared history and allows retargeting the same PR to master without force-push.

## Change and evidence

The original rename to `/Volumes/2TB_SSD_Storage` is retained. Inspection found that the helper still considered a directory to be a mounted drive and automatically selected repository `.build/content-tool` when it was missing. Tests reproduced those unsafe choices before implementation. The helper now verifies the real mount, approved UUID, write access, resolved paths and 5 GiB free before starting Swift. It refuses malformed/unreadable identity and missing/wrong/read-only/low-space destinations. Check/export return a readable storage error without starting Swift; publish's existing check gate prevents upload.

The explicit absolute `IRONROAD_CONTENT_SCRATCH` override remains for storage authorised on another machine, including the laptop exception. It is never an automatic fallback. Overrides naming the approved volume retain its identity checks. Package cache, compiler module cache and process temporary paths use the selected scratch. Small existing SwiftPM configuration and trust settings are preserved.

Independent read-only review identified a derived cache/temp symlink escape; a failing regression reproduced it and the fix now rejects scratch/package/module/temp escapes before writes. Final independent re-review found no remaining blocker. No player behavior or release-note change is involved.

## Verification and limits

- Standard-library suite: **32 tests run, 31 passed, 1 skipped**, exit 0. The existing optional local-QA-certificate test skips because this checkout has no such certificate.
- Initial regression run: 9 failed assertions and 2 errors before the storage implementation. Review regression run: 3 failing escape cases and 1 malformed-identity error before their fix. Logs are retained as `red.log`, `review-red.log` and `green.log`.
- Actual read-only `scratch_choice({})` passed against `/Volumes/2TB_SSD_Storage`, UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`, and selected the expected external content-tool directory. No build directory was created by this probe.
- Installed `swift run --help` confirms the supported `--scratch-path` and `--cache-path` flags. Command/environment tests verify scoped package/module/temp locations. Swift execution and HTTP publishing are mocked in the tests; simulated publish messages in their output are not real uploads.
- Generated roadmap pages and `git diff --check` pass. No Swift/Xcode build, content regeneration, SQLite mutation, real publishing or deployment was performed. The earlier PR receipt's full content check is historical, not repeated qualification of this head.

## Storage and ownership

Owner: Codex content-ssd-qualification, using the free managed worktree `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/Codex/visitor-native-qualification/ironroad` after its visitor changes were pushed and clean. That worktree is reused without renaming. New scratch: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/content-ssd-qualification`; only bounded test logs, roadmap checks and receipts, estimated under 2 MiB. Python tests disable bytecode writes; no new environment, compiler cache or dependency checkout was created. No diagnostic copies of player or agent state were made.

Mount UUID and free space were checked before the small writes (67 GiB external / 199 GiB internal at that observation; concurrent native tasks make totals variable). Preserve this open-PR worktree, source and small logs for at least 90 days; review scratch after PR acceptance. Visitor native evidence remains separately owned under its existing receipt and was not removed by this task. Parent coordination owns roadmap publication; no direct master push or live-artifact publication is claimed here.
