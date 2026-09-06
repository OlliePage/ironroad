# Where wave two stopped — 2026-09-06

Read this with `docs/superpowers/plans/2026-09-07-grill-workstreams.md`, which is the card
list, and `CLAUDE.md`, which is the roadmap contract. This file says only what a session
picking the work up cannot reconstruct from the code and the graph.

Three cards were in flight when the session ended. All three branches are pushed. All four
worktrees are clean. Nothing is stranded locally.

## The one-paragraph state

Card S4, the speech rule, is finished and merged. Card B, the branch prune, is finished and
merged. Cards S1, G6 and N1 are part-built on their own branches, each with its node still
`active` and its session line naming the tasks that remain. Two of the three have commits
that are green but have never been through a task review, because the session was asked to
stop launching subagents partway through. That is the first thing to fix, before anything
is built on top of them.

## The three live branches

| Branch | Plan | Reached | Suite | Reviewed |
|---|---|---|---|---|
| `s1-projection` | `2026-09-07-scoring-version-and-projection.md` | Task 4 of 10 | 1826 tests, 203 suites | **No** |
| `g6-collections` | `2026-09-08-scrolls-and-movement-table.md` | Tasks 1 to 3 of 8 | 1811 tests, 201 suites | **No** |
| `n1-digest` | `2026-09-08-decay-digest.md` | Task 1 of 5 | 9 tests in its own suite | Yes, findings fixed |

Every suite figure above was re-run by the coordinator, not taken from an agent's report.

Each plan has an SDD ledger at `.superpowers/sdd/<plan-basename>/progress.md` inside its own
worktree. The ledgers are git-ignored, so they live only on the machine that ran them; they
carry the rulings, and they are the recovery map if this file and the graph disagree.
Every task brief is already extracted beside each ledger, so the next dispatch needs no
preparation.

## Resume in this order

1. **Review the two unreviewed ranges before extending them.** For S1 that is
   `709c973..2472c9b`, the projection store. For G6 that is `15e445f..3387e1f`, the scroll
   rules and migration `v29`. Both are single commits and both are large.
2. **Settle the Move Points question.** S1's Task 4 implementer found it and no ruling was
   made. Move Point awards are read from the stored per-set experience column, and after
   S1's Task 3 that column has the level multiplier `P` baked into it. Decision 3 prices
   Move Points on experience *before* `P`. At level 99 `P` is ten, so Move Point income
   would be up to ten times what the decision intends. This is a conflict between decisions,
   not an implementation slip. It blocks S1's Task 6 and it touches card G7, the Move Point
   economy, which has not started.
3. **Finish S1.** It is the keystone: cards S2, S3, S5, G2, G3 and G7 all wait on it
   merging. Tasks 5 to 10 are the projection store's consumers, the correction event and
   migration `v24`, the named rescore, and the release.
4. **Finish G6 and N1** in any order. Neither blocks anything else.

## What each part-built branch actually contains

**`s1-projection`.** A scoring-version registry, a pure projection fold that replays the raw
stream under stamped versions, and a SQLite projection store that rewrites the projection
tables from an anchor while never touching world state. Three rulings from earlier tasks
are load-bearing and are recorded in the ledger: muscle memory prices on base experience
before both the Energy multiplier and `P`; the ingest processor takes its constants from the
version it stamps, not from an independent default; and a workout scored before migration
`v23` replays as a frozen entry read from its immutable trace rather than being
recomputed. Four smaller concerns are recorded and none blocks: the muscle-memory Energy
divide-out is proven by shared code path rather than by a test that forces a non-zero bonus;
`projection_run.from_workout_id` is always null because the `v23` schema predates the
date-based anchor; and interior gap days in the decay event table carry a day-boundary
approximation that nothing downstream reads.

**`g6-collections`.** Clue scrolls have lost their expiry entirely and their cap has dropped
from three to one. Migration `v29` rebuilds the scroll table without the expiry column,
copying every row and renaming the fourth template from a window to a since-issue count. The
quests document has lost its perished list and both clock fields. The implementer found and
fixed a real latent bug on the way: the issue path checked the cap before checking for an
existing row, so an idempotent retry after a successful issuance was wrongly reported as
capped. Invisible at a cap of three, guaranteed at a cap of one. Three things a reviewer
should look at first are named in the ledger. One doc is knowingly stale: the production
runbook still lists migrations only through `v22`, left alone because several in-flight
cards own the numbers in between and whoever merges last should fix it once.

The whole movement-table half of G6 — the curated table of about two hundred canonical
movements, the collection log rebuilt on top of it, and the strength standards matching
through it — has not started. Its node `it-movement-table` is not claimed.

**`n1-digest`.** The pure decay-digest fold, which counts how many skills are slipping and
carries no skill identity at all. Its review found two defects, both inherited from the
coordinator's own brief, and both were fixed: the floor test used a level-one skill, whose
peak experience is zero, so it tripped an unrelated short circuit and never reached the
floor arithmetic it claimed to test; and a comment called a runtime reflection check a
compile-time guarantee. The remaining four tasks are the notification copy, migration `v32`,
the store, and the wiring. The plan's own hardest part is `v32`: the event table is declared
as a Hevy workout, with a non-null workout id and title and a source fixed to Hevy, and a
digest is none of those things, so the table is widened once rather than a second delivery
lane being built.

## Two operational facts that cost this session real time

**The roadmap push script overwrites master unconditionally.** It pushes the three roadmap
files as they stand at the worktree's HEAD. Fetching first does nothing, because fetching
updates a ref and not the files. Running it from three worktrees that had each branched from
master at a different moment, while another session did the same, dropped master from 202
nodes to 196 and deleted seven, five of them another session's work. It was restored by
rebuilding the graph as the union of every node's latest recorded state and re-taking two
claims by hand — and note that "the newest commit containing a node" is not "that node's
newest state", because a stale worktree's push is a recent commit carrying old content.
Before running that script from any worktree, merge master into the worktree, and check the
node count did not fall.

**Deleting a remote branch needs a human.** The permission classifier refuses
`git push origin --delete`. The prune only completed because Ollie authorised it in session.

## What is left for Ollie

The Apple developer setup, where only the push key remains. The open decisions listed at the
end of `docs/superpowers/plans/2026-09-06-grill-session-pivots.md`. The one deploy window,
after cards S1 through S5 merge. And the closed-app proof, which is one real logged session
with the phone in a pocket.
