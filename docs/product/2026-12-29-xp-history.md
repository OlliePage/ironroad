# Two XP logs per account, compared by themselves

Ollie, 29 December 2026: "We should be able to compare two easy logs in our database to see, as this is the core part of
the app. Given that it all rests on XP building up levels, it should be easy to compare them and see the history on each
account."

**When:** as soon as the cause of the gap below is known. It comes before any new feature.

## Why

On 29 December the phone was sent about 84,000 XP more than the stored records add up to: chest at level 56 beside 55.
Nothing noticed. Finding out took hand-written queries over six tables, because:

- The XP of one skill is spread over `xp_event`, `recovery_energy_xp_outcome`, `muscle_memory_event` and `skill_decay_event`.
- Those rows are written again when history is worked out again, so what a skill had last week is gone.
- The phone's figure is worked out afresh at each request and never kept.

## What is kept

**1. The history (`xp_history`).** One line for every change to a skill's XP, for each account. Lines are added and never
changed. Each says when, which skill, why, how much, and the skill's XP and level after it. The reasons: a workout, XP
won back, fading (one line a day for each skill), a lamp or other grant, a correction, a deletion.
A correction is a line of its own with the difference. It does not rewrite the line it corrects.

**2. What the phone was sent (`xp_sent`).** The XP and level of each skill as the app received them, with the server's
version. One set is kept whenever the first log gains a line, and one a day.

**3. The comparison (`xp_check`).** Both are worked out for the same second and set side by side, skill by skill:

- after each workout, correction and deletion;
- once a day;
- at each start of the server, and in the rehearsal of every release.

They must agree to within 1 XP in every skill. If they do not, the line names the skill, the difference and **the first
entry where they part**. A release does not go out while its rehearsal shows a difference.

## How it is read

One command for one account: each skill with both figures and the difference, then the history, newest first, for one
skill or all. With `--since` it starts at a date. The answer to "why is chest 56?" is a list that adds up.

## Rules

- **One figure on every screen.** The skills page, the Log, results, notices and the page that asks before deleting a
  workout read the same total. The second way of working it out is only a check, and nobody is shown it.
- **A deleted workout** leaves one line for each skill: "a deleted workout", the date of the deletion and the XP it took.
  Its name, its id and its own lines go, as `docs/product/2026-12-29-deleting-one-workout.md` promises.
- **Deleting an account** deletes its three logs.
- **The first line of each skill** is its XP on the day this goes live, marked as an opening balance. Older history is
  filled in only where the stored records still say it for certain.
- It changes no XP and no level by itself.

## Done when

- A test plants a difference in one workout and one skill, and the comparison names exactly that entry.
- A test saves, corrects, fades, grants and deletes, and the lines add up to the total after each step.
- The rehearsal of a release stops on a planted difference.
- On a copy of the live data, both logs agree in all fifteen skills.
