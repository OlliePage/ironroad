# Connection setup: paste/status slice — 15 October 2026

PR #334 remains draft; `sh-connection-setup` remains active. This receipt covers the owner-selected slice, not the original links/QR brief's complete acceptance.

## Implemented scope

Connection leads with its actual saved status and the setup code. Raw world/address/key controls stay under closed Developer settings, retained in TestFlight. A build carrying credentials also has an explicit normal Connect action for its selected world, including a single bundled world; choosing a world only previews fields and does not save. Normal Connect uses the same setup-code validation and guarded save as paste.

Replacing an existing valid connection requires consent bound to its configuration version. Cancel changes nothing; a stale confirmation cannot replace a newer saved connection. Malformed codes fail before mutation, read-only codes remain supported, and pasting unchanged credentials needs no replacement consent. Initial discovery after changing connection shows existing results waiting; cold-launch presentation rules are unchanged.

Plain, privacy-sensitive developer key fields disable autocorrection/capitalisation and avoid Apple's strong-password sheet. The touched app root also removes `.dynamicTypeSize(...DynamicTypeSize.large)` and `.modifier(ScreenReaderPointerSheet())`, plus the now-unused private `ScreenReaderPointerSheet` and `ScreenReaderPointerNote` definitions, as required by current AGENTS instructions. No new accessibility work was added; test identifiers remain.

## Tested source and evidence

Code commit: `1e52c14b2bdc69d81a8d68c2b0ee1a41fe1e0938`. The final native and UI runs used this exact source before the commit was made; SHA-256 comparison of all 13 changed Swift/release files confirmed no changes between qualification and commit. Documentation and original screenshot copies added in `f16cdc10` do not change that tested code. Independent review then found the unused private accessibility types still present after their invocation was removed. The final cleanup deletes only those two unreferenced types (64 lines) from `Apps/iOS/IronroadApp.swift`. Runtime results and captures below remain attributed to `1e52c14b`, rather than to the later cleanup source; a separate generic simulator build verifies that cleanup.

Evidence root: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-connection-setup`.

| Check | Result | Evidence |
|---|---|---|
| Native SetupCodeConnector, ServerWorld, StoredWorldCredentials and PhoneOutcomeInbox suites | **80 passed, 0 failed, 0 skipped** | `qualified-native-retry.xcresult`, `qualified-native-summary.json`, corresponding `.log` |
| Focused Connection UI tests | **9 passed, 0 failed, 0 skipped** | `qualified-ui-retry.xcresult`, `qualified-ui-summary.json`, corresponding `.log` |
| Normal app and Watch dependency compilation/signing | Succeeded before the runtime retry | `qualified-native-ui.log`; final retries used those unchanged compiled products |
| Post-review dead-code cleanup | **BUILD SUCCEEDED**, exit 0; parse, diff and art checks passed; no new runtime run | `post-review-build.log`, `post-review-art-validation.log`, `post-review-source-manifest.json` |
| Source and release log | `swiftc -frontend -parse`, `git diff --check`, JSON date/order/100-character validation passed | Source commit; `qualified-source-manifest.json` |
| Art/provenance validator | `art pipeline: all rows pass` | `art-validation.log` |

These are two separate final test runs, not one combined 89-test run. The UI checks cover malformed paste, fresh full paste, status/developer folding, normal one/two-world Connect with real saved-status changes and replacement consent, secure-input prompt avoidance, manual world selection/save errors, and replacement Cancel then Confirm. The final paste replacement UI scenario starts read-only and confirms full access; full-to-read-only replacement and stale/version-bound consent are covered natively.

The dedicated normally signed Debug simulator was iPhone 17 Pro / iOS 26.5, UUID `0432A5A6-8A8D-4FDC-800C-857FFDB2FC9A`, built with Xcode 27. Its test fixtures are isolated, use fictional credentials and disable network refreshes. After external test bundles and capture hashes were verified, the controller shut down and deleted only this run-owned simulator with `simctl delete`; deletion returned zero and the exact device path was verified absent. No further runtime verification is claimed.

Original PNGs and their test names, dimensions, bytes and hashes are in [PC9/manifest.json](../../design/reviews/2026-10-03-app-audit/after/PC9/manifest.json); the four captures total 2,270,960 bytes. They show the keyless page, saved bundled connection, replacement awaiting consent and focused developer field. The confirmation screenshot is before scrolling to Cancel; the passing test proves Cancel remains reachable and preserves the connection.

## Regression and environment record

- Baseline application source was claim commit `39da4b0f`; only regression tests were added before the initial RED run. `red.xcresult` records 54 passing and 3 intentionally failing tests out of 57: immediate replacement mutation, automatic single-result opening after connect, and automatic 20-result inbox opening. Final guards pass.
- `ui-red.xcresult` failed on the missing status label. The first UI experiment showed that SecureField with no password content type still generated `Use Strong Password?`; switching to the specified privacy-sensitive TextField was verified on the simulator. A Section identifier also overrode child test identifiers; only the parent identifier was removed.
- Independent review found the normal bundled picker had no save route outside Developer settings. Both `bundled-red.xcresult` tests failed on the missing normal Connect action before that route was added; both now pass including actual status changes and no automatic write on selection.
- An earlier full-to-read-only UI run reached the prompt and Cancel, but delayed 180 seconds on simulator animation notifications and later missed a lazy offscreen confirmation row. Its failing `green-final.xcresult` remains preserved; the final scenario explicitly reveals controls and avoids the unrelated return from Home. No product animations were disabled.
- `qualified-native-ui` was interrupted after SpringBoard rejected app startup as Busy/Application failed preflight checks, before assertions. Rebooting only this task's simulator restored launch; the two final retries above passed without source changes. One expected-failure diagnostics collection stalled; only this run's `simctl diagnose` child was stopped, and later runs use supported `-collect-test-diagnostics never`.

## Acceptance still outstanding

Links/QR, expiry/exchange design and an in-app scanner are deferred by the owner. Physical TestFlight/Keychain/Health/APNs qualification, the twenty-result inbox capture, final PC9/audit canvas reconciliation and the shell's F10 keyboard compression remain outstanding. No audit finding was marked closed by this slice, and no deployment, TestFlight upload, merge or complete-node release is claimed.

## Storage and retention

Required SSD UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851` was mounted writable throughout. Relocatable build/cache/test data is under the evidence root: final DerivedData 3,001,504 KiB, packages 774,668 KiB, ModuleCache 89,492 KiB, PackageCache 0 KiB; transient DerivedData peaked near 40,636,200 KiB before Xcode pruned its own modules. Final checks showed roughly 1.0 TiB free externally and 99 GiB internally after controller simulator cleanup.

Temporary internal use was the required CoreSimulator device directory `/Users/olliepage/Library/Developer/CoreSimulator/Devices/0432A5A6-8A8D-4FDC-800C-857FFDB2FC9A`, measured 2,717,616 KiB before the controller removed this run-owned device after preserving external evidence; its path is now absent. Controller cleanup evidence is `pr-backlog-20261015/temporary-internal-storage.json`. A 653,334-byte diagnostic screenshot temporarily used `/tmp/ironroad-pr334-animation-wait.png` because the simulator service could not write to the external volume; it was SHA-256 verified after transfer to `animation-wait.png` under the evidence root, then the owned internal copy was removed.

Supported sticky Time Machine exclusions were applied only to the four disposable build/cache directories. The SSD and the worktree's ancestor paths already report Excluded; the worktree has no backup-exclude xattr from this run. No broad backup setting changed. Owner: this PR's Codex worker/controller. Preserve unique captures and small reports at least 90 days; review disposable successful output after acceptance (first review 17 October), and resolved failure evidence after 14 days (29 October). No automatic deletion or deletion of another worker's data is authorised by this receipt.
