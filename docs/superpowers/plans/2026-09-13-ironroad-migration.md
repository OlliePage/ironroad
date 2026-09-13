# Ironroad migration punch cards

**Coordinator:** `codex/ironroad-migration`. **Date:** 2026-09-13.
Workers implement assigned files in the same isolated checkout. The coordinator
alone stages, commits, publishes, merges and executes relocation. Read HANDOVER,
lessons learned and the [checklist](../../operations/ironroad-rename-completion.md).

## Goal, scope and ownership

Complete current repository/workspace naming while preserving app identities,
production progress and development work. Use Git, Python standard library,
XcodeGen and the existing updater. No runtime schema/scoring change is required.
Git history and conversations remain intact unless the owner extends scope.

| Card / node | Files and owner | Entry gate | Completion |
|---|---|---|---|
| R1 / `qa-ironroad-brand-scrub` | Brand worker: docs/assets, brand guard, test gate. Coordinator: checklist, punch cards, HANDOVER, AGENTS/CLAUDE, roadmap. | Claimed | Maintained tracked text/paths pass the narrow-exception scan; old lettered art is removed. |
| R2 / `pl-ironroad-workspace-move` | Workspace worker: relocation helper/tests. Coordinator: actual move. | Helper now; actual move after integration and workers stop writing | Every checkout resolves; pre/post preservation matches; final root/updater resolve. |
| R3 / `pl-legacy-deployment-retirement` | Operations worker: runbook and retirement evidence | Owner approved exact permanent-removal scope after verified backup and reversible stop | Exact resources/dependencies recorded; approved retirement verified. |
| R4 / R1 and R2 acceptance | Coordinator; independent worker reviews | Implementations ready | Gates pass; unsupported app-location actions and accepted external limitations stay explicit. |

## Safety and write contract

| State / trigger | Required action and stale guard | Partial failure / repeat | Proof |
|---|---|---|---|
| Clean checkout / plan | Record HEAD, refs, index, status and mapped destination; no move | Planning remains read-only | Plan fixture and real manifest. |
| Dirty/staged/deleted/untracked work / apply | Preserve bytes/diffs; compare immediately before move | Abort on drift; never stash/reset or make a WIP commit | Dirty-state fixtures and real pre/post receipt. |
| Existing destination or colliding paths | Refuse before any move; never overwrite | Correct the plan before retry | Collision fixture. |
| Nested/updater/external worktrees | Map each path and explicitly repair Git administration | Verify every HEAD/common-directory link | Nested/external fixture and real inventory. |
| Partially completed move | Keep a receipt of completed actions and exact failing comparison | Recover recorded paths; no blind second move | Partial/repeat fixture. |
| Changed refs/index/worktree membership | Refuse stale plan | Generate a fresh plan after preserving new work | Stale-plan fixture. |
| Canonical and legacy service / audit | Metadata and health reads only | No deploy, scoring, credentials or database writes | Redacted provider evidence. |
| Legacy destruction | Re-read exact IDs; satisfy dependency/data conditions and explicit approval | Verify disappearance and canonical health | Approved action and provider readback. |

Relocation identity is the reviewed source/destination mapping plus preserved
Git state. Repeating it must verify that mapping. Monetary allocation/idempotency
is inapplicable. Do not bypass app UI denial by editing its internal database.

## R1 — Repository scrub

- [x] Remove old brand text/filenames and lettered art from the maintained tree;
  preserve the meaning of historical deployment evidence.
- [x] Normalize historical locators with an explicit portability explanation;
  retain original revisions/hashes and transcripts in Git history.
- [x] Remove unused source-rewrite helper; make relocation inputs explicit.
- [x] Add the narrow-exception guard; prove an introduced old-name reference
  fails and wire the guard into `scripts/test.sh`.
- [x] Keep AGENTS/CLAUDE identical and regenerate both roadmap pages.
- [x] RUNBOOK DELTA: checklist and updater guide name the final root.
- [x] Coordinator reviews and commits changes with graph/pages.

## R2 — Workspace move

- [x] Prove clean/dirty/staged/deleted/untracked preservation, collision refusal,
  stale plans, nested/external links and partial/repeated operation behavior.
- [x] Capture private manifest including the main checkout's existing image
  deletion and branding checkout's image modification without staging either.
- [x] Stop migration workers writing; verify updater idle and no project build.
- [x] Review mapping, relocate, explicitly repair and compare all preserved state.
- [x] Verify relocated status/retained log resolution and run read-only
  `make update-check`; record its device-lock failure without an install.
- [ ] Operator: unlock devices for a successful fresh installed-version check.
- [x] Record supported saved-project actions and any operator reopen step.
- [x] RUNBOOK DELTA: exact final root, recovery location and execution receipt.

## R3 — Legacy deployment

- [x] Inventory exact Machine/volume IDs, health, traffic/subscription evidence;
  expose no credentials and distinguish unknown dependencies from proof.
- [x] Separate historical fallback wording from a current valid rollback.
- [x] Record exact proposed action and independent verified database backup.
  Image/secrets are not archived; full original-container restore remains unrun.
- [x] Execute the authorised reversible stop and verify legacy/canonical states
  through a full subsequent source-discovery cycle.
- [x] Obtain explicit permanent-removal approval and record accepted scope:
  Ollie approved after disclosure of unverified saved callback/client dependencies
  and full-service restoration. The completed discovery observation is retained;
  no new natural workout or provider-origin delivery is claimed.
- [x] RUNBOOK DELTA: record approved permanent deletion and retained backup,
  close the temporary brand exception, and keep unproved callback and natural-
  workout observation distinct from verified production checks.

## R4 — Integration gates

Record source revision, command, exit status and actual counts in dated execution
evidence. Run the following from the migration checkout. After relocation,
repeat project regeneration, the full package suite and both Apple compile
gates from the checkout under the final root. Old-path builds alone do not
qualify relocation. Also verify final paths and the read-only updater commands:

```sh
python3 -m unittest discover -s scripts/tests -v
./scripts/regenerate-project.sh --check
./scripts/test.sh
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
git diff --check
```

- [x] Independent review checks the full matrix and actual diff.
- [x] Record gate outputs and read-only runtime checks; zero tests is not proof.
- [x] Commit/open one implementation PR: [#90](https://github.com/OlliePage/ironroad/pull/90).
  Its merge status and the roadmap are authoritative; update release status only
  after merge and local relocation evidence, not pre-emptively.
- [x] Publish current roadmap claims/statuses to Pages; record unavailable
  Artifact tool. Subsequent releases follow the same publication contract.

## HANDOFF NOTES

- Initial isolated source `adbe0a4` (PR #89). Two unrelated existing edits remain
  in their original checkouts and must survive byte-for-byte.
- Initial inventory: 35 registered checkouts including migration, nested updater,
  17 legacy-container checkouts and a detached test checkout. Re-inventory before
  applying; this historical count must not replace a membership comparison.
- Codex exposes no saved-project path setter and Computer Use denied access.
  Operator reopening may remain after the filesystem move.
- Three cards claimed/published to Pages. Claude Artifact publication unavailable.
