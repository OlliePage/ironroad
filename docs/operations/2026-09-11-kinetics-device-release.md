# Kinetics physical build qualification

The September 10 backend v9 release and phone/Watch implementation remain as recorded in `2026-09-10-kinetics-release.md`. Both physical devices are now installed and independently verified at **0.1.0 (1212)** from merged source `767858a73585fdfe851fd44f8fe738d9a57d41b3`.

A build-only updater run against merged master `83910db`, build 1205, exposed a generated-project mismatch before compilation. Direct XcodeGen had embedded the development worktree name `kinetics-release` in a local package group. `scripts/regenerate-project.sh` restores the canonical `ironroad` reference and identifier, independent of checkout folder. The fix changes only two project entries; no runtime target, source or behavior changes.

After committing the normalized project, `scripts/regenerate-project.sh --check` passes, including its five regression checks. The managed updater checkout's generated-only diff was preserved in `/tmp/ironroad-kinetics-updater-generated-drift.patch` and restored to its exact committed source before retry. No user edits were present there.

The updater's build-only gate passed with normal physical signing, matching phone/Watch versions, development APNs metadata/entitlements and both extension signatures. After Ollie unlocked the Watch, a direct query refreshed its cached Developer Mode status. One wireless tunnel attempt failed; the ordinary updater retry completed at **2026-09-11T06:32:09Z**.

`make update` installed and verified both iPhone and Apple Watch at build **1212**. Apple accepted a separate version-update notice for each device. `make update-check` then independently queried both devices and confirmed their versions match the release source. No automatic app launch, uninstall, connection reset, credential replacement or workout replay was performed. The app containers and existing connection setup were preserved.

The release includes the closed gate and connected phone frame from PR #69, workout Kinetics from PR #70, and the project reproducibility correction from PR #72. The backend remains Fly v9; its public health check passed again after installation. See `2026-09-11-kinetics-device-evidence.json` for the installer and independent check receipts. Any later documentation-only master commits do not change the exact installed source recorded here.
