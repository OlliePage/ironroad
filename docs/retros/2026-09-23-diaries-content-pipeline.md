# Retro: achievement diaries, then the content pipeline and live ticks (22–23 Sep 2026)

## What was asked, and where it ended

Ollie asked for an ambitious task from the tech tree. The pick was `it-diaries`: Old School
RuneScape-style achievement diaries, seven diaries from Easy to Elite with 125 tasks, ticked
automatically from Hevy workouts and Apple Health activities. The rules, the storage and four routes
were built, reviewed and accepted on the QA server on the morning of 23 September.

At midday Ollie changed two things. Ticks must not be permanent: a person should be able to untick
one by swiping. And the lists must not be hard-coded: a developer-friendly backend should let him add
diaries and tasks that the phone pulls in without an app update. The redesign was approved section by
section (spec: `docs/superpowers/specs/2026-09-23-content-pipeline-and-live-diaries-design.md`), planned
in nine steps (`docs/superpowers/plans/2026-09-23-content-pipeline-and-live-diaries.md`, roadmap node
`pl-content-pipeline`), and executed by one Sonnet worker per step with a fresh reviewer after each.

Where it stopped, at about 23:00:

- **Finished and reviewed.** Diary ids are free text, and a made-up diary still answers "not found".
  One checker explains every problem in a list in plain English. The list lives in
  `content/ironroad-content.sqlite`, which Ollie edits in DataGrip, with a check tool and a compiled
  copy the server carries inside its binary. The server runs from that file. The rules judge ticks
  live from the history: a strike sets aside every copy of an activity, each activity is congratulated
  once, a person's own swipe never raises a congratulation, and a streak is dated to the session that
  completed it. The operator's publish command and its guide are built and reviewed.
- **Built, not yet passed.** The server storage for strikes, notices and published versions works when
  read, but its review found tests that cannot fail and a boot fallback that swallows one kind of error.
- **Part built.** The routes and the publishing key stopped mid-way, uncommitted.
- **Not started.** The test-server trial and the whole-branch review. Nothing is on the phone; the
  diaries stay switched off on the live server; the work is on draft PR #125.

## What went well

- **Reviews after every step caught real defects before anything was built on them.** Among them: a
  checker that accepted "7.5 reps"; a separator-only activity cell that built a task nobody could tick;
  a missing foreign key in the DataGrip file; a test that would have failed on Ollie's first edit; a
  gym title that could put a banned word into a tick summary; a duplicated reward row that would have
  paid twice; a run logged in both Hevy and on the Watch that could defeat a strike and be
  congratulated twice; streaks that would be re-announced with every session in their final week.
- **Reading ahead while workers ran** caught plan gaps before dispatch: a claim for a made-up diary,
  a sequencing gap that would have left the package unbuildable between steps 5 and 6, a reward
  quantity the phone would never show, and a boot that could refuse to start after a code change.
- **The ledger held.** Two context compactions and two usage-limit stops lost no work and repeated no
  step.

## What went wrong, and what it cost

- **Two of my planning rulings were wrong.** I ruled that the check tool would show matcher regressions
  once the per-movement tests went; it only warned about movements matching nothing, which cost a fix
  round in step 4. I planned strikes and notices around single recordings; the spec meant activities,
  and that cost three fix rounds in step 5 and a spec amendment. Both would have been caught by walking
  one real case (a run recorded twice, then one copy deleted) through the plan before dispatch.
- **A wrong memory note cost 25 minutes.** The note said the roadmap edit guard checks the parent
  worktree's claim; it checks the edited file's own worktree, so a parallel worker in a fresh worktree
  was refused every write. The note is corrected.
- **Usage limits cost about an hour and a half.** Workers stopped at 17:10 for a few minutes and at
  20:40 until 22:10. Running workers in parallel spends the allowance faster.
- **Parallel workers in one worktree collided once.** A commit without a path list swept in another
  worker's staged deletion; the worker noticed and restored the file. Every dispatch now says to stage
  by explicit path; that should have been there from the first dispatch.
- **Push ceremony grew.** From 16:57 a shared pre-push hook refuses any push that does not move the
  roadmap, so each push now needs a progress note, a push to master, the Pages mirror and a preview
  republish. Pushes moved to milestones.
- **Worker reports overclaimed coverage.** Step 6's report said four tests checked something none of
  them checked. The reviewer caught it; asking every reviewer whether each test can fail is what caught it.
- **The 20:45 target was never reachable** for the remaining plan with its reviews, and my first
  estimate (22:00) did not allow for limits. Say the full-quality estimate first.

## Changes to how we work

- Every dispatch says: stage only your own files, by explicit path; never `git add -A`.
- Before a plan changes what is stored or judged, walk one duplicate-and-delete example through it.
- A parallel worker either gets its own roadmap claim or works in the claimed worktree on disjoint files.
- Reviewers are asked, for each required behaviour, whether a test would fail if the code were wrong.

## Next

Fix the step 6 review findings; finish step 7 from its saved partial work; confirm step 8's
re-review; push the milestone; run the step 9 trial on a fresh QA data directory; then the whole-branch
review. The one thing waiting on Ollie is his reaction to the phone design canvas
(https://claude.ai/artifact/FuKSiyku33GBnENhV5X8YQ), which unblocks the Achievements tab.
