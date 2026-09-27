# Bounded SwiftPM crash investigation

Owner: roadwarden_config subagent; parent Roadwarden completion task. 2026-09-24.

## Result

The scoped serial rerun passed: **1 test with 2 policy cases, exit 0**. No source edits, deletion, package clean, diagnostic copies or full-suite rerun were performed.

## Evidence

- Parent full-suite crash: `full.log` reported signal 11. Existing OS crash report: `/Users/olliepage/Library/Logs/DiagnosticReports/swiftpm-testing-helper-2026-09-24-114435.ips`.
- Triggered stack: `swift_unknownObjectRetain` → `swift_cvw_initWithCopyImpl` → `SQLiteStoreSetTests.configuredPolicyReachesWebhookAndReadRoutes(policy:)`.
- Invalid address `0x6b6f6f686265772f` decodes in little-endian bytes to `/webhook`, consistent with treating an inline String payload as a retained reference under an incorrect value layout.
- Before rerun: `SQLiteStoreSetTests.swift.o` timestamp 11:35:47; `.swiftdeps` 11:35:55 (RED build). `ServerConfiguration.swift.o` and `IronroadServer.swiftmodule` both 11:37:54 (after the new Boolean field).
- The test object's `.d` dependency file explicitly includes `IronroadServer.swiftmodule`.
- Parent full build printed only planning and swift-version steps before executing tests; it did not recompile this stale consumer.
- The scoped rerun automatically rebuilt `SQLiteStoreSetTests.swift` and `ScoringReplayAgreementTests.swift` before executing the target. New test object timestamp 11:47:16; `.swiftdeps` 11:47:17. Server module timestamp remained 11:37:54.
- `crash-repro.log` records the build and passing run. No crash recurred once this consumer had been rebuilt.

## Interpretation and limits

This strongly supports stale incremental consumer code after `ServerConfiguration` changed layout. It does not independently prove a compiler defect: the rerun refreshed the consumer automatically, so the original crash was not reproduced against a controlled preserved stale binary. No stale binary was copied (input-copy budget zero). Do not call the full suite passing from this one-test result. Parent owns subsequent full-suite verification after its native build finishes; a clean task-scoped rebuild remains available if other stale consumers fail.

## Invocation

Used the receipt.md external paths/environment unchanged: `./scripts/test.sh`, `--scratch-path config/swift-build`, `--cache-path config/cache`, `--config-path config/swift-config`, `--security-path config/swift-security`, `--build-system native`, `--jobs 2`, `--no-parallel`, and `--filter 'SQLiteStoreSetTests/configuredPolicyReachesWebhookAndReadRoutes'`. All `config/` prefixes are the absolute parent directory of this report. TMPDIR, CLANG_MODULE_CACHE_PATH and SWIFT_MODULECACHE_PATH remained task-scoped external paths.

## Storage

SSD UUID reverified before the run; SSD free 380 GiB. Internal free 26 GiB, below the 30 GiB warning threshold; parent notified of the drop from 32 GiB and owns separate native-build growth investigation. No new input/state copies were created. Existing build outputs retained for parent use; receipt.md retention applies.
