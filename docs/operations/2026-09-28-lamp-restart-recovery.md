# Lamp-spend restart recovery

Scope: `qa-lamp-restart`, the lamp slice of interrupted-play recovery. This does not complete the wider `qa-session-recovery` node.

The phone previously retained unanswered requests only in memory. A spend could commit, lose its response and then lose its request ID when the app restarted. Its inventory entry also disappeared when the last lamp had been consumed.

The phone now saves one immutable unresolved request per account before transport. The atomic local document contains a version, a digest of the existing account scope, request fields and a request checksum; it contains no credentials or server address. Reload validates the document, scope, checksum, lamp grade, quantity and request ID. Corrupt or unwritable storage blocks new spends, preserving the file for diagnosis. No reset button discards uncertain intent.

A pending request blocks other lamp choices. Inventory exposes “Check unfinished lamp spend” independently of lamp stock. Its recovery panel retries the exact request and remains available after relaunch. Same-account transport, authentication, unrecognised status and malformed replies retain the original request. A matching validated success or a specifically identified authoritative no-write refusal can settle it. A failed settlement write retains the original intent for duplicate reconciliation.

Identity and operation tokens fence late responses. Switching accounts immediately hides the previous account's pending action and result. An old response cannot clear the new account's intent or present its result there; returning to the original scope restores the old intent. This uses the existing read-scope identity: credential rotation creates a different scope rather than guessing that two credentials name the same account.

The existing server checks duplicate request ID/body before checking stock. No server production change was needed. The added server regression recreates the store after consuming the final lamp and verifies that replay preserves zero stock, XP totals and single ledger/award rows.

## Evidence and remaining qualification

The coordinator's `native-lamp-red-metal.log` under external `Scratch/ironroad/tech-tree-continuation-20260928` records behavioral RED: the original reconstruction test failed request UUID equality (one test, one issue) after a successful native build. An earlier attempt stopped at the unrelated missing Metal toolchain and is explicitly not behavioral evidence.

`PhoneLampSpendRecoveryTests` covers reconstruction with identical wire bytes, zero-stock replay, save-before-send, blocked replacement, corrupt/tampered documents, write and settlement failure, account switches and late results, uncertain responses, typed refusal decoding and the shared production recovery panel. Normal spending and recovery both advance the preview freshness gate before refreshing skills. Independent source review found no remaining lamp blocker. Parse-only checks, project regeneration and `git diff --check` passed.

Coordinated native GREEN passed **19 tests in three suites in 150.210 seconds**, including lamp recovery and the integrated strength-standards suites, on `2faaf2b3f77aa5804e4b3598f1153d4c85974aca` with the merged standards and canonical-records source. The log ends with `TEST EXECUTE SUCCEEDED`. Evidence is under `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/tech-tree-continuation-20260928`: `native-lamp-combined-green.log` and `native-lamp-combined-green.xcresult`.

The coordinator inspected both production-panel renders in `lamp-fixtures/lamp-8F327C5D-CDC8-4B4E-A800-DD11A101BED7`: `recovery-large.png` and `recovery-accessibility3.png`. Both were readable at 320 points with no clipping or overlap. This is simulator-render evidence, not physical-device or VoiceOver qualification.

The separate Swift run of `SQLiteLampStoreTests` and `LampSpendPresentationTests` is **pending**. Its `zeroStockRestartReplay` regression checks the real persistence authority after consuming the last lamp; native fake-server coverage does not replace this gate.

Native fixtures use `IRONROAD_LAMP_RECOVERY_TEST_ROOT` set to the external run's `lamp-fixtures` directory. The coordinator measured **22 files, 174,032 bytes**, including generated fixture JSON and the two PNGs. No production account, network service, credential or database is touched. Preserve failing fixtures until resolved and then fourteen days; retain the small result report at least ninety days. No cleanup, commit, push, roadmap publication, deployment or device installation was performed by this implementer.

## Final server verification

The final serial Swift run passed all 25 tests across `SQLiteLampStoreTests` and `LampSpendPresentationTests` (two suites, 0.176 seconds, exit 0) at tested commit `2faaf2b3`. Receipt: `swift-lamp-SQLiteLampStoreTests|LampSpendPresentationTests-green-result.json`; log: the matching `.log`, under the external continuation scratch root. This includes the real zero-stock restart replay and its unchanged XP, stock and ledger assertions. Combined with the 19 native tests and inspected production-panel renders above, the branch verification is complete. Physical-device interaction and deployment remain separate acceptance steps.
