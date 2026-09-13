# Ironroad migration checklist

**Updated:** 2026-09-13. **Coordinator:** `codex/ironroad-migration`.

This replaces the September 2–5 checklist, retained in Git history. The source
rename landed in `db8ea55`; GitHub and production have since moved to Ironroad.
The original empty-database cutover was an R&D decision, not permission to reset
today's progress. The [punch cards](../superpowers/plans/2026-09-13-ironroad-migration.md)
are the execution contract. Claims and prepared helpers do not prove a move.

| Step | Status | Evidence / remaining action |
|---|---|---|
| Original source and shell integration | Complete | Current modules, apps and project configuration use Ironroad; the original shell worktree is gone. Current build gates remain R4. |
| GitHub repository and remote | Complete | Authenticated lookup returns private `OlliePage/ironroad`; origin uses its SSH URL. |
| Production cutover | Complete | Canonical service is `ironroad.fly.dev`; see the production runbook and September release records. |
| R1 — Maintained repository scrub | Implemented and verified | Brand guard and image/link audit pass; integration release is recorded below. |
| R2 — Local workspace relocation | Completed 21:49 UTC | 35 worktrees verified; refs, raw indexes and working edits preserved. See the [execution record](2026-09-13-ironroad-migration.md). |
| R3 — Legacy deployment retirement | Backed up and stopped | Automatic restart disabled; current production unchanged. [Permanent removal](2026-09-13-legacy-deployment-retirement.md) awaits approval/observation. |
| R4 — Integration and verification | Local gates complete | 2,103 package tests, 70 script tests and final-path Apple builds pass; fresh device query awaits unlock. [PR #90](https://github.com/OlliePage/ironroad/pull/90) carries integration. |
| Saved application locations | Requires supported app action | Codex has no exposed path setter and Computer Use denied access. Reopen at the final path; retain historical conversations. |

The final project root is `~/Developer/ironroad`. Agent worktrees
belong under `.claude/worktrees/`; the updater source stays at
`ironroad-updates/source` under the shared Git directory. Maintained commands
use the final root or portable relative paths.

## Preservation rules

- Do not stash, stage, commit, revert or delete another task's existing edits.
  Capture a private preservation manifest and compare pre/post snapshots.
- Keep Git history, old PRs, app identities, credentials, scoring and device
  installations intact. No application deploy or device update is needed.
- A normalized historical locator refers to the same file within its checkout;
  it does not claim the original command ran at a different absolute path.
  Original command transcripts remain available in Git history.
- Exact retired identifiers belong only in the guard's narrow enforcement and
  retirement-evidence exceptions, never product copy or operational defaults.
- This session cannot publish the Claude Artifact preview because the tool is
  unavailable. The supported roadmap script publishes the Pages mirror.

Retain this checklist and execution evidence after completion. The old direction
to delete this document and runbook section 0 is superseded.
