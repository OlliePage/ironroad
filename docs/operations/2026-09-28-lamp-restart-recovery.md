# Lamp-spend restart recovery

Scope: `qa-lamp-restart`, the lamp slice of interrupted-play recovery. This does not complete the wider `qa-session-recovery` node.

The phone previously retained unanswered requests only in memory. A spend could commit, lose its response and then lose its request ID when the app restarted. Its inventory entry also disappeared when the last lamp had been consumed.

The phone now saves one immutable unresolved request per account before transport. The atomic local document contains a version, a digest of the existing account scope, request fields and a request checksum; it contains no credentials or server address. Reload validates the document, scope, checksum, lamp grade, quantity and request ID. Corrupt or unwritable storage blocks new spends, preserving the file for diagnosis. No reset button discards uncertain intent.

A pending request blocks other lamp choices. Inventory exposes “Check unfinished lamp spend” independently of lamp stock. Its recovery panel retries the exact request and remains available after relaunch. Same-account transport, authentication, unrecognised status and malformed replies retain the original request. A matching validated success or a specifically identified authoritative no-write refusal can settle it. A failed settlement write retains the original intent for duplicate reconciliation.

Identity and operation tokens fence late responses. Switching accounts immediately hides the previous account's pending action and result. An old response cannot clear the new account's intent or present its result there; returning to the original scope restores the old intent. This uses the existing read-scope identity: credential rotation creates a different scope rather than guessing that two credentials name the same account.

The existing server checks duplicate request ID/body before checking stock. No server production change was needed. The added server regression recreates the store after consuming the final lamp and verifies that replay preserves zero stock, XP totals and single ledger/award rows.

## Evidence and remaining qualification

The coordinator's `native-lamp-red-metal.log` under external `Scratch/ironroad/tech-tree-continuation-20260928` records behavioral RED: the original reconstruction test failed request UUID equality (one test, one issue) after a successful native build. An earlier attempt stopped at the unrelated missing Metal toolchain and is explicitly not behavioral evidence.

`PhoneLampSpendRecoveryTests` now covers reconstruction with identical wire bytes, zero-stock replay, save-before-send, blocked replacement, corrupt/tampered documents, write and settlement failure, account switches and late results, uncertain responses, typed refusal decoding and the shared production recovery panel. `SQLiteLampStoreTests.zeroStockRestartReplay` verifies the real persistence authority. Parse-only checks, project regeneration and `git diff --check` passed. Coordinated GREEN tests and visual inspection are pending at this checkpoint.

Native fixtures use `IRONROAD_LAMP_RECOVERY_TEST_ROOT` set to the external run's `lamp-fixtures` directory. Each case writes only generated fixture JSON; the panel test writes two small PNGs for normal and accessibility text at 320 points. Expected fixture/media growth is below 3 MiB. No production account, network service, credential or database is touched. Preserve failing fixtures until resolved and then fourteen days; retain the small result report at least ninety days. No cleanup, commit, push, roadmap publication, deployment or device installation was performed by this implementer.
