# PR #48 reconciliation — 15 September 2026

## Outcome

Reconciled with master at ebb384cff1ca1e6160ea6f2d0ee0f79df3a40082.
The eight missing historical prompts are now covered by explicit user approval
on 15 September 2026, limited to the exact eight unchanged image hashes.
Original prompt evidence remains unavailable; no prompts were fabricated.
Latest master reconciled: 858f482d800d6064e909191a1f8a20e0fb520102.
Cardio qualification remains active and archival preservation remains merged.
The preservation node now feeds go-master-truth.
No remote push, merge or page publication was performed by this agent.

## Decisions

- Preserved current storage rules, later mechanics and acceptance requirements,
  adding visual/intent authority and its specification row without replacing docs.
- AGENTS.md/CLAUDE.md remain identical. Master missing-receipt handling in
  merge_graph.py is preserved. No Swift/native application changes against the
  merged master. All original #48 graph nodes already existed on master.
- Preserved every master graph node, status, session, branch and evidence list.
  Connected newer feature chains to existing release goals; documented
  exemptions for owner-only tools and historical review artefacts.
- Regenerated both pages with the combined template and strict coverage validator.
- Kept master decision IDs AD-001..021; renumbered seven PR additions AD-022..028
  and their references, preserving later Watch and pouch references.
- Added source-backed user-provided/capture provenance categories. Generated
  artwork still requires an actual original prompt; unavailable does not pass.
- Added a UI-shell rubric matching the seven attributes in the existing
  phone-gate critique. Its recorded scores and limited scope remain unchanged.

## Coverage changes

| Node | Added goal dependencies or exemption rationale |
|---|---|
| go-server-current | in-missed-workout-recovery, in-unopened-drop-replay, en-workout-only-xp |
| go-devices | pl-workout-slice-release, pl-watch-visual-device-acceptance, nt-level-up-feedback, pl-kinetics-device-release, pl-phone-feedback-release, sh-inventory-notifications-release, sh-watch-honeycomb-text-fit, sh-complication-art |
| go-progression | pr-equipment-xp-plan, pl-equipment-progression-release, pr-personal-record-bonus, pr-kinetics-conversion-contract, pr-timed-holds, pr-cardio-heart-rate-reserve |
| go-game-loop | sh-unified-phone-app, ch-kinetics-pouch-lore, sh-fitness-wiki-native |
| go-collections | fi-progression-loot-sources, it-random-events-health, it-random-events-ui, it-roadwarden-native-acceptance |
| go-companions | sh-watch-workout-style, sh-watch-character-home, sh-watch-equipment-art, sh-watch-clue-card, sh-watch-recovery-summary, sh-watch-activity-trends, sh-watch-next-unlock, sh-watch-inventory-grid, sh-complication-skill-picker |
| pl-device-updater | Owner-only device installation tooling; release and physical-device acceptance are tracked separately by pl-watch-visual-device-acceptance. |
| pl-device-updater-layout | Owner-only updater layout, not a distributed game capability. |
| pl-device-updater-root-command | Owner-only updater entrypoint, not a distributed game capability. |
| pl-device-updater-terminal | Owner-only updater terminal behaviour, not a distributed game capability. |
| pl-device-updater-readable | Owner-only updater output formatting, not a distributed game capability. |
| sh-kinetics-forge-concept | Review concept only; shipped forging is covered by pr-kinetics-workout-release and pl-kinetics-device-release. |
| sh-coin-pouch-review | Historical inventory artwork review; native delivery is covered by sh-inventory-notifications-release. |
| pl-device-update-selection | Owner-only device selection controls; game complication release is tracked separately. |
| pl-ironroad-workspace-move | Local owner workspace migration; storage policy remains binding, but this is not a distributed game release capability. |
| pl-legacy-deployment-retirement | Historical retirement of the obsolete owner deployment; current production readiness is tracked by go-server-current. |

## Validation

55 targeted tests passed, including hash drift, unlisted images, invalid scope,
missing source commits and path traversal rejection. Art validator passes.
Roadmap build/check passes: 322 nodes
and both pages current. git diff --check passes. No Swift/Xcode builds.
Broader art tests require numpy/Blender and were outside the targeted check.

Approved historical T-ART-01 exceptions: six coin-pouch images (coins-pile, coins-three,
pouch-full, pouch-light, pouch-overflowing, pouch-overflowing-v2) and two
navigation boards (2026-09-08-tab-panels, 2026-09-08-tab-panels-v2).
The pouch README records source image receipt filenames but not original
prompts; the navigation sidecars contained `undefined`. Missing provenance is
explicitly recorded, never reconstructed. The manifest records user approval,
exact paths, image SHA-256 hashes and verified original source commits. The
fixed eight-path/hash/source-commit mapping rejects wider manifest scope,
changed images, or a changed image combined with a rewritten manifest hash. The three approved
visual anchors pass their source-hash, prompt and decision checks.

## Storage receipt

Owner: Codex /root/visual_reconcile. Budget: 2 GiB.
Workspace: /Volumes/2TB SSD_Storage/MacOffload/Development/Worktrees/ironroad/pr48-reconcile
Scratch: /Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/pr48-reconcile
Verified SSD UUID: 74D12A56-7E2E-3D69-8DC7-16D8FA0AA851; writable.
Measured scratch: 8.7 MiB. scratch/venv contains pytest dependencies and is
excluded from Time Machine. uv cache is external Development/Cache/uv.
Temporary roadmap fixtures are test-owned under scratch/tmp and auto-removed.
Final logs: scratch/tests-approved-exception.log (54 passed). Earlier failing
logs retained as evidence of the missing prompt check before approval.
Internal free remained 33 GiB; external 920 to 918 GiB with concurrent jobs.
No bulk copies or unique-source removals. The explicit historical exception resolves the merge blocker; preserve the
small logs/receipt and remove the rebuildable venv after parent acceptance.
Review 2026-09-29. Parent owns cleanup after evidence preservation. No runtime dependency/cache install was performed internally.

## PR #50 read-only merge preflight

A git merge-tree check predicts eight conflicted paths; no #50 worktree was edited.
- IronroadApp.swift: combine the DEBUG avatar-proof entry with the current forge
  and other proof routing; do not replace current application startup.
- IronroadAppDelegate.swift: preserve normal build-update notifications and the
  DEBUG isolated-launch suppression, checking ordering explicitly.
- SettingsScreen.swift: retain current scroll/layout and all settings; insert
  the small DEBUG Avatar lab link without resurrecting the older Form layout.
- project.pbxproj: regenerate through supported project tooling after preserving
  current configuration and the proof's target/file requirements.
- lessons-learned.md: retain both the later lessons and unique proof lessons.
- roadmap graph and two generated pages: retain latest claims/releases, merge
  proof evidence by node ID and rebuild pages.
Raw preflight: scratch/pr50-merge-tree-current.txt. Swift/Xcode validation owed
to the parent before any #50 merge; merge-tree cannot establish compilation.


## Storage gate follow-up — 15 September 2026

`tools/roadmap/storage.py` is shared by the native pre-push snapshot check,
roadmap-only publisher and Pages publisher. On macOS its fixed default is
`/Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/roadmap`.
Before creating a directory it checks the mount, UUID
`74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`, writable destination, resolved path
containment and at least 1 GiB plus a 100 MiB growth allowance free. Missing,
wrong, read-only, escaping or low-space storage fails closed, with no internal
fallback. Each invocation gets its own temporary directory and process-local
TMPDIR. No hook is installed and no machine-wide setting is changed here.
Linux/CI callers must provide an absolute TMPDIR for that process; the helper
uses its `ironroad-roadmap` child. These platform-specific settings do not
change the macOS SSD requirement.

The roadmap worktree now populates only five graph/template/page/builder files
using sparse checkout. Pre-push still extracts its explicit five-file snapshot;
publication still uses its three-file source archive and page-only mirror.
No complete project/state copy is introduced. Generated preview pages are stored
externally under `roadmap/preview/<source-commit>/tech-tree.html`, printed by the
publisher, so parallel runs cannot overwrite another source commit's preview.
Temporary run directories are removed on completion, including failed script
runs. Small common-Git publication logs remain control records, not bulk copies.

Validation: all 27 roadmap tests pass, including storage preflight and offline
sparse publication; shell syntax and whitespace checks pass. The old snapshot call reproduced a missing explicit
destination before the fix. The offline publication test uses local disposable
Git remotes and verifies cleanup and absence of an internal `.build` copy.
Storage helper errors are caught by the native hook and return a nonzero result;
source/ref/freshness checks remain intact. Test-owned temporary repositories are
removed by unittest cleanup. Small logs live in the existing external
`pr48-reconcile` scratch; retain logs/receipt 90 days. Preview copies from offline
fixtures are rebuildable task artifacts; parent owns review/removal after
acceptance. No existing unique data or state was deleted.

Storage-slice receipt: owner `/root/cardio_fix`; new external roadmap scratch
measured 1.0 MiB (100 MiB budget), containing only previews from the offline
fixtures after temporary repositories were cleaned. Final test log:
`pr48-reconcile/storage-tests-final.log`. Concurrent-job disk snapshot at close:
23 GiB internal free, 873 GiB external free; parent notified of the below-30-GiB
internal threshold. No internal temporary destinations were used by this slice.
