# Retro: design review, celebrations and the pixel traveller (3–4 October 2026)

## What the session was for

Ollie asked on 3 October for a design review of the app and its open pull requests, with better
designs, polish, gaps and new ideas. That led to four pieces of commissioned work: a spec and build for
a first run without a dead end and screens that tell the truth; concept art for one celebration system
and a welcome back after time away; saving the "former self" boss idea; and, from 4 October, a
traveller whose body follows each trained muscle, proven first on a 3D body rendered in the pixel
style.

## What it produced

- **Merged to master:** the former-self boss idea (PR #282); a haptic sized to every reward moment,
  with the celebration concepts, design and plan (PR #284).
- **Built, on draft PR #283:** the first-run fixes. Energy only forecasts multipliers the server
  applies, one connect prompt replaces every unconnected dead end, and 24 copy corrections land. The
  welcome on that branch was rejected and is being redone separately.
- **Proven, on draft PR #288:** one 3D body (MakeHuman, CC0) whose ten lifting muscles each follow
  their own skill across 20 stages, rendered in the approved pixel palette. Five different training
  histories give five believable bodies, the same face throughout, and seated and standing poses
  from the same body.
- **Recorded:** Ollie's rulings as AD-040 (one pixel traveller in today's app, body follows each skill
  in 20 stages, only equipped kit, 3D replaces him when the world ships).

## What went well

- **An independent review before merging the haptics** caught two real bugs: a missed tap when two
  queued workouts raise the same skill, and a repeat tap on reopening an undecided find. Both were
  fixed before the merge, at a cost of one short round.
- **Reading the owner's earlier decisions before designing** kept the celebration concepts honest:
  level-ups stayed banners (14 September rule) and the return stayed wordless (3 September design).
- **Choosing the 3D route over hand drawing** avoided an impossible art budget. Per-muscle stages
  multiply (8,000 arms per pose); one body with per-muscle controls does not.
- **Measuring instead of eyeballing** moved the proof forward: isolation in millimetres outside each
  region (0.0 mm for every skill), widths against the approved outline band by band, byte-identical
  re-renders.
- **MakeHuman instead of a hand-built body** turned a faceless mannequin into a recognisable person in
  one round, and its per-region targets matched the ten skills almost one to one.

## What went wrong, and what it cost

- **I specified the welcome as text plates.** Ollie rejected it: "we show, don't tell". The built
  welcome (two tasks of work) is now rework, and the redo became a separate item. The rule is saved
  as a memory.
- **I treated a skipped question as licence to use my own defaults.** Ollie stopped the session:
  "If I skip it doesn't mean approval." Nothing was built on the defaults, so the cost was trust, not
  code. Saved as a memory.
- **The first character sheet was drawn fully trained and in kit the account does not own.** It
  took three regenerations to reach a weedy level 1 in a loincloth with the Ironbound Barbell. The
  image generator copies the build of any reference body, so anchoring later images on that sheet
  kept every body muscular. Fix: anchor on head close-ups only, then on the weedy base.
- **The first 3D proof used a placeholder body** built in September only to test the 3D rules, and
  looked like a faceless mannequin. One round (about half a day of agent time) went to proving the
  method on a body that could never look right.
- **The 3D proof took 72 rounds across three builders.** Hand-built bulges, then outline fitting, then
  procedural muscle heads each fixed one problem and revealed the next; single-muscle extremes (balls,
  wings, clubs) were only fixed when shoulders, back, triceps, forearms and calves stopped using
  MakeHuman's own growth.
- **Builders skipped the red step of test-first** several times (tests written with the code). No
  defect came of it here, but it weakens the evidence.
- **Tooling snags:** `xcodegen generate` rewrites the Watch scheme with unrelated changes; the shared
  iPhone simulator was contended by other sessions, so builders needed a private one; `claim.py
  --teardown` found no worktree because the folder was named differently from the roadmap node; the
  roadmap preview artifact was republished by other sessions mid-publish four times.

## Lessons

1. Onboarding, explainers and empty states are illustrated tap-through frames with a few words,
   concept art first.
2. A declined or unanswered question stays open; build nothing that depends on it.
3. The traveller's art fixes identity only; every body states the levels it shows, and kit is only
   what the account owns.
4. Prove a look on production-quality inputs; a placeholder answers only mechanical questions.
5. Name worktrees after the roadmap node so teardown can find them.

## Assets

Every finished asset, with paths, is listed in the handover:
`/Users/olliepage/vault-agents/ironroad/2026-10-04-handover-celebrations-first-run-pixel-traveller.md`.
