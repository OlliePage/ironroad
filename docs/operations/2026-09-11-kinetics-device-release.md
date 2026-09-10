# Kinetics physical build qualification

The September 10 backend v9 release and phone/Watch implementation remain as recorded in `2026-09-10-kinetics-release.md`. Physical installation remains unproved while the Watch is locked/not recently unlocked.

A build-only updater run against merged master `83910db`, build 1205, exposed a generated-project mismatch before compilation. Direct XcodeGen had embedded the development worktree name `kinetics-release` in a local package group. `scripts/regenerate-project.sh` restores the canonical `ironroad` reference and identifier, independent of checkout folder. The fix changes only two project entries; no runtime target, source or behavior changes.

After committing the normalized project, `scripts/regenerate-project.sh --check` passes, including its five regression checks. The managed updater checkout's generated-only diff was preserved in `/tmp/ironroad-kinetics-updater-generated-drift.patch` and restored to its exact committed source before retry. No user edits were present there.

Signed physical build and installation evidence will be recorded separately; passing this generator gate is not an install claim.
