# Examine descriptions native qualification — 30 September 2026

At the initial qualification checkpoint on 30 September, PR #235 remained open and non-draft under the then-current leave-open instruction. No app installation, GitHub merge or deployment was performed in that qualification pass.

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


## Authorized merge preparation — 30 September 2026

After reviewing the triage recommendation, Ollie requested subagents to complete the recommended merges. This supersedes the earlier leave-open stopping point. This preparation pass leaves the actual GitHub merge and serialized roadmap publication to the coordinating agent; it does not authorize app installation or deployment.

Current master `c02554fe889f84728412ca24ef4bef4245445b05` was merged normally into an isolated managed worktree at `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/Codex/examine-merge-ready/ironroad`. The five approved descriptions are unchanged. `PhoneBagItemDetail.swift`, all `Sources/IronroadCore`, `ItemCatalogTests.swift`, `ReleaseLogFileTests.swift`, `Package.swift` and `project.yml` are byte-identical to native-tested source `4d725e3762a435ab911bc1b35e31218e39cda49b`. The existing full iOS Simulator build is retained as evidence for that source, not represented as a new full build of the reconciled branch. Later master app changes have their own qualification receipts. Physical-device visual and VoiceOver acceptance remain unclaimed.

Only this PR's unpublished release-note line moves from 28 September to the existing 30 September entry, preserving every published note. Fresh bounded catalogue/release checks passed (12 tests in two suites; branding and QA-isolation gates also passed). The compiled smoke passed for all five authored IDs and both fallback IDs. Results are recorded in `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/examine-merge-ready-20260930/receipt.json` with logs beside it. Source review confirms the imported Core module, selected stack identity, exact catalogue IDs and unchanged fallback.

Storage: SSD UUID was verified again; this pass began with 93 GiB external and 180 GiB internal free, with later concurrent free-space readings of 57 GiB before tests and 50 GiB after. Internal free space remained 180 GiB. The new worktree measured 944 MiB and the complete new harness/evidence root measured 159 MiB; other concurrent activity accounts for the larger system-wide change. Build, Swift package cache, module cache and per-process temporary paths are explicitly under the new external evidence root. Cache directories use supported Time Machine exclusions. No new platform/runtime installation or native build is required by this bounded change. Retain logs and receipt at least 90 days, with rebuildable outputs held for parent merge review and active-user checks by 14 October; no cleanup in this pass.
