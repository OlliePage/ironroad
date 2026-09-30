# Examine descriptions native qualification — 30 September 2026

PR #235 remains open and non-draft; its original instruction to leave it open is preserved. No app installation, GitHub merge or deployment was performed.

## Scope and source

Original head: `8b354f846fb583599cc2c1e5230eb6c2eba18374`. Current master was reconciled by normal merge at `4d725e3762a435ab911bc1b35e31218e39cda49b`, preserving master roadmap evidence and all existing release notes. Both product Swift files are byte-identical to the original approved PR. Product delta against master remains two source files and one release-note line. The local qualification branch pushes normally to the existing `Codex/examine-hospitality` branch; its other worktree was not changed.

## Verification

- Repository `scripts/test.sh` using the bounded dependency-free harness symlinking current Core, Apps and existing ItemCatalogTests/ReleaseLogFileTests: 12 tests passed in two suites. Branding and QA-isolation gates passed.
- Compiled smoke executable checked all five authored catalogue IDs and descriptions plus both unknown and known unauthored fallbacks.
- Xcode 27 full Debug `Ironroad` scheme build for generic iOS Simulator: exit 0, BUILD SUCCEEDED. Includes iPhone app and embedded targets; this is compilation, not physical-device or VoiceOver acceptance.
- Independent source review found no actionable issues; checked catalogue IDs, imported module, selected stack identity and preservation of approved copy.
- Existing asset-name duplication, AppIntents metadata and AvatarProof actor-isolation warnings remain in the build log. No warning fix is claimed by this text change.
- Whitespace and generated roadmap checks are required before the normal push.

## Evidence and storage

Root: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/pr-native-20260930/examine-current`.
Artifacts: `core.log`, `repo-gates.log`, `native-build.log`, `native-command.json`, `harness/Smoke/main.swift`, and `receipt.json`. Source symlinks refer to this qualification checkout, with tested commit recorded above.

Mounted volume UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851` verified writable. Build reused existing external `pr-native-20260930/DerivedData`, `packages`, `package-cache`, `module-cache` and `tmp`; the small harness build/cache also remains external. Initial native-build headroom exceeded 100 GiB; observed concurrent low point 32 GiB external and approximately 199 GiB internal. No platform/runtime installation and no internal fallback. Xcode transient compilation-cache allocation and concurrent unrelated builds explain why system-wide usage cannot be attributed solely to this run.

Retain logs, receipt and smoke source at least 90 days. Rebuildable artifacts remain held while this PR is open; review by 14 October 2026 after checking active users and preserving unique evidence. No cleanup performed.
