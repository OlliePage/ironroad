# Item log review — 28 September 2026

PR #238, reviewed starting at `60982acd4a603f84190bcb4225acdae0dde3327f`.
Roadmap claim resumed in `c35f0a8e`. The full Swift gate now passes 3,300 tests in 377 suites (exit 0).
The native build-for-testing and all 10 PhoneItemLogStoreTests also passed, with no skips (exit 0). No deployment is authorised here.

## Corrected findings

- Session-drop rolls were counted before bag credit and while replay could remove them.
  Count opened, terminal bundles; retain their ledger count after spending.
- Journey treasure/event grants and gathering rewards were omitted. Include their
  user-scoped immutable arrival ledgers without double-counting bag balances.
- A 404 cleared memory but retained disk data. Invalidate only that account's item-log cache.
- Duplicate payload identifiers passed validation and could trap during reveal.
  Reject duplicate groups and globally duplicate entry IDs, including cached input.
- NEW used a mutable or missing snapshot. The compatible open-response field
  `newItemIDs` is computed inside the same database transaction as granting the items.
  Missing metadata from old servers, duplicate opens, malformed grants and stale-account
  responses produce no badge; valid IDs are retained with the reveal. No pre-open GET.
- Item-log validation summed untrusted integers before checking group contents. Validate
  each group and its entries first, then use overflow-checked accumulation.

## Verification

The full repository Swift test entrypoint passed all 3,300 tests after updating two
legacy response expectations to include first-find metadata. The focused sealed-reward
suite also passed all eight tests, retaining the byte-identical outcome and exactly-once
grant assertions. Native `PhoneItemLogStoreTests` passed all 10 tests on the existing iPhone 17 a11y simulator, iOS 26.5; the xcresult summary reports zero failures or skips. The host launched with `--ironroad-ui-smoke` to avoid loading saved account settings.
Tests cover sealed/opened/spent rewards, replay, all-source user isolation, journey
sources, valid and corrupt caches, 404 plus relaunch/scope round-trip, integer overflow,
legacy responses, repeat opens, malformed authoritative IDs and foreign-account responses.

No simulator visual, VoiceOver or physical-device acceptance is claimed. Server-side
transactional first-find metadata and its persistence regressions passed GREEN verification. The coordinator reports RED exit 1: 14 tests, seven
expected failures covering sealed/pending rewards and journey sources. The coordinator ran the Swift gates. Independent code review found no remaining blocker;
art validation and the five project-generator tests passed.

## Storage and ownership receipt

Owner: collection-log review subagent, coordinated by the 28 September parked-PR resume.
Worktree: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/it-collection-log`.
Verified SSD UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`, writable, 184 GiB free;
internal free space 218 GiB before changes. Expected source/report growth below 100 KiB;
roadmap regenerated in place (two pages about 417 KiB each). No diagnostic copies,
new dependencies, builds or test outputs created by this subagent. Coordinator must
record effective external build/test paths and results in the final verification receipt.

Coordinator build/cache/log paths are recorded in the external `tech-tree-continuation-20260928/receipt.json`. All Swift build output is external. The first full run reproduced two old response expectations; both were updated and the complete gate rerun successfully. Failed logs remain preserved.

Native evidence: external `native-collection.log`, `native-collection-result.json` and `native-collection.xcresult` under the coordinator scratch root. The final merge from master added roadmap/tooling and unrelated native acceptance updates; Swift package sources remained unchanged and the native check ran after that merge.
