# Ollie's answers of 24 September 2026

**Date:** 2026-09-24. **Status:** decision record, not a design document in its own right.
**Roadmap:** `qa-owner-answers-0924`.

On 24 September Ollie was given a consolidated list of open questions across six topics — decay
warnings, achievement diaries, random events, personal records, items, and a set of pending
reviews — and told the coordinating session: *"do what you can with the answers i have. postpone
others if i havent answered and save it to ask again another day."* This file is the durable
record of what he answered, quoting his own words where he used them, what each answer changes,
and which branch or PR is doing the actual building. The full question text, its options, sources
and context live in the working session's `decisions.json` (built from the specs and docs cited
per question below); this file is the copy that survives after that scratch file is gone.

Where a question offered a fixed set of options and Ollie's reply changes the goal itself rather
than picking one, that is noted as a bigger change than the multiple-choice options anticipated,
and is handed to the session already building that feature rather than resolved here.

## 3.1 Decay warnings and quiet hours

Source: `docs/superpowers/specs/2026-09-23-decay-warning-ux-design.md` and PR #127
(`claude/decay-warning-ux`). Ollie ruled on 22 September that no notification of any kind may
arrive between 10pm and 6am; these seven answers settle how that hold works and what else the
warnings show.

- **a. Quiet-hours time zone.** *Question:* should the 10pm–6am window follow the phone's own
  time zone, so it travels with Ollie, rather than one fixed zone? *Answer:* **"your phone's time
  zone."** *Changes:* confirms, rather than changes, the assumption `nt-quiet-hours` was already
  built to. *Building:* `nt-quiet-hours` on `claude/nt-quiet-hours`, PR #165 — already implements
  this (a device's own local time zone, read fresh at every claim attempt, not snapshotted).
- **b. Merge or separate at 6am.** *Question:* should several notifications held overnight (a late
  workout result, a level-up, the weekly decay warning) merge into one message at 6am, or arrive
  separately? *Answer:* **"several at once"** — sent separately, not merged. *Changes:* this
  **reverses the assumption in the D4 spec** (`docs/superpowers/specs/2026-09-23-decay-warning-ux-design.md`)
  and in `nt-quiet-hours`'s own now-stale node summary, which had recorded "held items merged into
  one push" as the assumed behaviour. It does **not** reverse anything in the built code: PR #165
  (`claude/nt-quiet-hours`) already leaves each held notification exactly as it is and claims each
  one separately after 06:00 local, in due order, nothing merged — carrying its own test, "Several
  notifications held overnight are delivered as separate pushes at 06:00, due-ordered, never
  merged." The code needed no change for this answer. The two texts that assumed merging are not
  fixed by this record — this file does not edit either — but both have since been corrected by
  their own owning sessions: the `nt-quiet-hours` node summary on `origin/master` (updated
  2026-09-25) now reads that held items are "delivered separately at 06:00, never merged into one
  push"; the D4 spec's own "Evidence required when built" section, on its branch
  `claude/decay-warning-ux` (PR #127, not yet merged), now lists the same separate-delivery
  behaviour rather than the old "merge into one push" line. *Building:* `nt-quiet-hours` on
  `claude/nt-quiet-hours`, PR #165.
- **c. What quiet hours cover.** *Question:* should quiet hours hold only pop-up (push)
  notifications, leaving the in-app inbox, open-app banners and tile markers unaffected? *Answer:*
  **"pop-ups only."** *Changes:* confirms the spec's stated behaviour for banners and tile markers.
  **Known deviation from this answer, not yet closed:** `nt-quiet-hours`'s own node summary discloses
  that some in-app behaviour runs off the push itself and is held with it during quiet hours — the
  Watch's automatic result sheet and haptic when the app is already open, and the automatic
  equipment-find reveal on both devices — which is not "pop-ups only." This record does not decide
  whether PR #165's session should close that gap or Ollie should be asked; it is added to
  "Postponed: ask again another day" as a new question for him. *Building:* `nt-quiet-hours`
  on `claude/nt-quiet-hours`, PR #165.
- **d. Rich press-and-hold view.** *Question:* should press-and-holding the weekly warning open a
  larger view (skill picture, level change, XP bar) with "View [skill]" and "Pause decay" buttons?
  *Answer:* **"the warning just opens the app."** Declined — no rich view, no Pause-decay button.
  *Building:* `nt-decay-warning-ux` on `claude/decay-warning-ux`, PR #127.
- **e. Notice when a level actually drops.** *Replaced on 29 December 2026: "Yes, losing a level should get its own page"
  (`docs/product/2026-12-28-owner-answers-train.md`). What follows is the answer as it was given in September.* *Question:* when a skill loses a level overnight,
  should there be a combined notification plus a card and a tile marker showing the old peak?
  *Answer:* **"not built."** A drop stays silent; the only visible trace is the atrophy row Ollie
  already asked for in XP history. *Building:* `nt-decay-warning-ux` on `claude/decay-warning-ux`,
  PR #127 — this closes "Open questions (not decided), item 2" as no.
- **f. Muscle-memory tag on the workout result.** *Question:* when a workout earns double XP from
  muscle memory, should the result say so? *Answer, quoted in full:* **"yes in the workout summary
  after a workout is completed, there should be some identifer that we benefited from muscle
  memory on those muscles that have it."** *Changes:* a visible tag (e.g. "MUSCLE MEMORY ×2") is
  needed on the workout-result screen, per trained skill that carried muscle memory that session.
  *Building:* `sh-muscle-memory-tag` on `claude/muscle-memory-tag`, PR #167 (the phone's workout
  summary). The Watch's own workout-summary rows still need the same tag and are tracked
  separately as `sh-watch-muscle-memory-tag` (open, not yet claimed).
- **g. Tile arrow timing.** *Question:* is it fine for the tile's red down-arrow to appear up to
  ~48 hours (for Prayer, about a day) before the decay-warning notification, or should they line
  up? *Answer:* **"same time."** *Changes:* the arrow and the warning should appear together — this
  changes the built default (arrow first, notification later). Ollie did not say which of the two
  should move to match the other; PR #127's own D5 leaves the tile's live arrow exactly as it is and
  instead checks the nightly digest more often, so the push catches up to the arrow rather than the
  arrow waiting for the push. *Coordinator's reading of answers c and g together, not itself put to
  Ollie:* quiet hours (answer c) still delay only the pop-up itself, not the tile marker, so a
  warning due inside the 10pm–6am window shows its arrow at its due time and its push at 6am, which
  this record reads as consistent with "same time" rather than a violation of it. That reading
  covers most warnings, not an edge case: per PR #127's own D5, once both PR #127 and PR #165
  (`nt-quiet-hours`) are live, a digest created just after the 03:00 UTC decay run typically falls
  inside the quiet-hours window, so the push routinely trails the arrow by two to three hours for
  much of the year — a gap D5 says neither PR's description otherwise records.
  **Unresolved conflict, not covered by this answer:** the weekly decay digest's at-most-weekly
  limit (on master since PR #114's `SQLiteDecayDigestStore.evaluate` `.tooSoon`; PR #127 only keeps
  it) can hold back a second skill's push for up to seven days — longer than the 48-hour warning
  window — so that skill's tile arrow can turn red, and the level can drop, with no warning ever
  sent. Ollie was not asked about this case, and "same time" does not decide it either way; it is
  recorded below under "Postponed: ask again another day" as a new question for him.
  *Building:* `nt-decay-warning-ux` on `claude/decay-warning-ux`, PR #127.

Not reopened: the 22 September decisions already stand — no hedged copy ("either it will degrade,
or it won't"), warnings name the skill with its pixel art (reverses decision 23), and XP history
shows a row for every nightly decay.

## 3.2 Achievement diaries

Source: `docs/product/2026-09-22-diaries.md`, PR #125 (`claude/tech-tree-ambitious-task-0d0f3b`).
Server-side ticking is mostly built but off on the live server; phone screens are not built.
**This item does not build any of the below — the answers are handed to PR #125's session.**

- **a. Read the targets first, or switch on now?** *Answer:* **"switch them on and adjust
  later"** — go live with the current 125 task targets; Ollie will edit them later. (He did not say
  with what tool; PR #125's own plan can name whatever it actually uses.)
- **b. History window.** *Question:* count Hevy/Health history from before Ollie connected
  Ironroad, or only since? *Answer:* **"only since joining."** *Framing note:* the page told Ollie
  this "is the same question as 3.4c, so one answer can settle both," but he answered them
  differently — "only since joining" here, "Default: automatically" at 3.4c. The reading recorded
  at 3.4c below is that diaries tick only from activity since joining, while lifetime records count
  the full pre-Ironroad Hevy history automatically; that reading resolves the apparent tension but
  was not itself put to Ollie, so it is flagged there for him to confirm.
- **c. Rewards.** *Question:* keep a lamp per finished tier plus one Elite cosmetic, or move to an
  upgrading item per diary (RuneScape tabard-style)? *Answer:* **"lamps plus the Elite
  cosmetic"** — keep as built.
- **d. Where diaries live.** *Question:* keep achievements as a tab inside Quests, or give them
  their own screen once strength standards and fight tasks join? *Answer:* **"a tab inside
  Quests."**
- **e. Dumbbell weight convention.** *Question:* for a two-dumbbell Hevy entry (e.g. a 30 kg
  dumbbell press), does Ollie log one dumbbell's weight or both combined? *Answer, quoted:*
  **"i enter 60. that is the convention i was taught. 68kg dumbbell press is two dumbbells of
  34kg."** *Convention recorded:* for an exercise that uses a pair of dumbbells, Ollie's logged
  weight is the pair's combined total, not one dumbbell's own weight. That is a statement of what
  the number means, not an instruction for how any given feature must use it — Ollie was not asked,
  and did not say, that anything must halve this figure. Today two places judge a target per hand
  or against body mass rather than against the combined total. First, PR #125's diaries: its
  per-hand diary tasks, and its own Dumbbell-diary tonnage assumption, which currently assumes the
  opposite of this convention — "Hevy's weight on a dumbbell lift is one dumbbell, so 'in each
  hand' reads it directly and dumbbell tonnage counts one bell" — so that diary's tonnage targets
  were written for one bell, not the pair. Second, the Quarryman's `strength_goal` random event
  (`it-visitor-rework`, PR #168, merged 24 September): it judges the best working set on any
  `weight_reps` exercise for the skill — dumbbell sets included, at their logged pair weight —
  against a target derived from body mass. That challenge's own design doc already reads the
  logged figure the way this convention describes: "'68 kg dumbbell press' means two 34 kg
  dumbbells, so the trace's `weightKilograms` is already the number this challenge compares
  against, with no halving or doubling needed" (`docs/product/2026-09-14-random-events.md`). PR
  #122's personal records (sessions, sets, reps, best e1RM, lifetime volume, first-logged date) and
  the item-concepts drop tables (gated by skill level only) judge neither a per-hand nor a
  body-mass-relative figure today, so this convention does not bear on either as built; each would
  need to account for it only if it later adds such a figure. Reconciling the diary's one-bell
  assumption against this convention — the Quarryman's own design already agrees with it — and
  choosing whether to compare half the logged figure or double its own target, is left to PR #125.
  *Coordinator's reading, not itself put to Ollie:* lifetime volume and any other total-weight
  figure use the logged number exactly as entered, i.e. the combined pair, since Ollie was not asked
  about that figure specifically. This covers two-dumbbell exercises only; *coordinator's reading:* a
  single-dumbbell exercise (a goblet squat, a one-arm row, a pullover) is logged as that one
  dumbbell's own weight and is unaffected — again inferred from his answer, not something he was
  asked about directly.
- **f. Treadmill run/walk line.** *Question:* is 8 minutes per kilometre (7.5 km/h) the right line
  between a Treadmill entry counting as a run versus a walk? *Answer:* **"8 minutes per
  kilometre."** Confirmed as proposed.
- **g. Climbing.** *Question:* should height climbed on a bike count toward the Hills diary, or
  walking/hiking/running only? *Answer:* **"on foot only."**
- **h. Elite cosmetic names.** *Question:* keep the seven placeholder names (Knurled Tabard,
  Twinbell Bracers, Chalked Cape, Mile-Eater's Leggings, Summit Hood, Tidewater Amulet, Lotus
  Band) or rename any? *Answer, quoted:* **"rename them. no idea what any of that was. make it a
  bit simpler, easier. still interesting."** *Changes:* rejects all seven placeholder names outright;
  PR #125's session owes new, simpler names. Ollie's answer a ("switch them on and adjust later")
  was about the diary task targets, not these names; he set no order between switching the diaries
  on and renaming the cosmetics, and that sequencing is left to PR #125's session.
- **i. Diary mottoes.** *Question:* keep the seven placeholder mottoes, or change any? *Answer:*
  **"keep them."**

## 3.3 Random events (visitors)

Source: `docs/product/2026-09-14-random-events.md` (`origin/master`). Rules and the server side for
two lifting visitors and the Roadwarden's phone screens are built; everything is switched off.
**This item does not build any of the below — the design and any redesign go through
`it-visitor-rework` (PR #168, `claude/visitor-rework`), except where noted as already resolved
elsewhere. This file does not edit `2026-09-14-random-events.md` itself. PR #168 has since merged
(24 September): the farewell behaviour (answer b) and the Quarryman's new goal (answer e) are done;
the renames and new art (answer i) are still to come.**

- **a. Accept the design?** *Question:* accept the random-events design as written (six visitors,
  one challenge each, one XP lamp plus a 15% clothing chance)? Ollie wrote his answer as a
  question — **"accept the design as written?"** — then answered b through i: b, e and i with
  changes, and c, d, f, g and h kept the proposal as written. *Coordinator's reading, not itself put
  to Ollie:* since he answered every sub-question rather than leaving the top-level question open,
  this record reads his question-mark reply as acceptance, and records the design as **accepted,
  with the changes given at b, e and i below**, not the as-written option.
- **b. Departure after 14 days.** *Question:* if unfinished after 14 days, does the visitor leave
  quietly, leave after a different span, or wait forever? *Answer, quoted:* **"leaves after 14
  days and bids farewell till next time."** *Changes:* keeps the 14-day span but changes the exit
  itself — the visitor should say goodbye ("bids farewell till next time") rather than vanish
  silently, a small copy/behaviour addition beyond the plain multiple choice.
- **c. Cadence.** *Question:* keep an 8% chance per XP-earning workout with a 5-day minimum gap
  (about one visitor every three weeks)? *Answer:* **"one every 3 weeks is good"** — keep 8% and
  the five-day gap.
- **d. Roadwarden's 5 km times.** *Question:* keep the proposed time limits (34/31/28/26/23/20
  minutes at levels 20/35/50/65/80/99)? *Answer:* **"These times."** — keep as proposed.
- **e. Quarryman's weight target.** *Question:* keep the proposed total-weight-moved multiples of
  body weight (12× at level 1 up to 125× at level 99)? *Answer, quoted:* **"total weight is dumb
  and hard to deliberately do. change the goal to something the user can find intuitive and set
  out to do."** *Changes:* this rejects the metric itself, not just the numbers — a bigger change
  than any of the offered options. The Quarryman's challenge needs a new goal the player can
  consciously aim for during a lifting session (for example a set or rep target, not a running
  total-weight tally). *Building:* done — `it-visitor-rework` (PR #168, merged) replaced the
  total-weight goal with one the player can set out to do.
- **f. One-outing targets** (Prayer meditation minutes, Endurance distance, Conditioning minutes,
  Flexibility minutes). *Answer:* **"keep them."**
- **g. One-sitting set-count targets** (large/small muscle-group efforts, Push/Pull/Lower efforts,
  Core hold seconds). *Answer:* **"keep them."**
- **h. Stretch visits.** *Question:* keep one visit in four as a "stretch" (ten levels higher,
  never above 99, one lamp grade better), or drop stretch visits? *Answer:* **"one in four."** —
  keep as proposed.
- **i. Visitor names.** *Question:* alongside Ollie's own Floating Llama (Prayer), keep the other
  five placeholder names (Roadwarden, Stoker, Quarryman, Ironbelly, Willow) or rename any?
  *Answer, quoted:* **"rename them with new art that is in-keeping with the design texture of the
  rest of the app and protagonist and scenes."** *Changes:* rename all five (the Floating Llama
  stays, it's his). New art is a separate, later production batch — this only settles that a
  rename-plus-new-art pass is wanted, not the art itself.

## 3.4 Personal records in each skill

Source: `docs/product/2026-09-22-collections-achievements-and-quests.md`, PR #122
(`claude/skill-records`). **This item does not build any of the below — handed to PR #122's
session.**

- **a. Milestone banner.** *Question:* celebrate sessions, reps, or both, at sessions
  100/500/every 1,000 and reps 1,000/every 10,000? *Answer:* **"both, at those numbers."**
- **b. Quests tab name.** *Question:* keep "Quests", rename now, or rename now and save "quest"
  for a later region story? *Answer:* **"it stays 'Quests'."**
- **c. Pre-Ironroad Hevy history.** *Question:* count the full Hevy history automatically, or only
  once switched on in a setting? *Answer:* **"Default: automatically."** — the full history
  (back to 7 March 2022, 270 workouts) counts with no setting to switch on, for lifetime session,
  set and rep counts and PRs only; it never earns XP, rolls a drop or affects decay. *Framing note:*
  the page told Ollie 3.2b above "is the same question as 3.4c," but his two answers differ in
  scope — diaries (3.2b) only since joining, records (here) automatically from the full history.
  The coordinator's reading, offered here for Ollie to confirm rather than decided by him, is that
  the two answers are compatible because they cover different features: diary progress tracks
  activity since joining, while lifetime session/set/rep counts and PRs draw on the full Hevy
  history regardless.

## 3.5 Items and the Armoury

Source: `docs/product/2026-09-23-item-concepts-and-drop-table.md` and
`design/items/approved/armoury-v1/balance-draft/README.md` (`origin/master`). These answers are
also folded directly into that document's own "Decisions for Ollie" section (not "below" in this
file — see `docs/product/2026-09-23-item-concepts-and-drop-table.md` itself); actually
adding the items to the game is separate, later work (`it-item-concepts`, `it-equipment-ladder`).

- **Which items go in first.** *Question:* the 38 items needing no new rules plus the Barbell's
  three upgrades (Blued-Steel, Star-Iron, Lodestone), the 48 items whose art Ollie approved on 23
  September, or a self-picked list? *Answer:* **"The write-up recommends the first option."** —
  the 38 no-new-rules items plus the three Barbell upgrades.
- **Chalk and heavy weapons.** *Question:* should chalk make heavy weapons hit harder once
  equipped, or lower a weapon's level requirement for one fight? *Answer:* **"hit harder."** — as
  proposed, no level-requirement bypass.
- **Mixing, before or after the ladder.** *Answer:* **"built before"** — mixing is built before
  the equipment ladder. *Building:* `it-mixing` (designed).
- **Aura sight.** *Question:* should a high Prayer level reveal a monster's aura (weakness at 40,
  strengths/resistances at 60, warning-move meanings at 80) before it's earned through fights? The
  page itself showed Ollie only "Default: not now"; the "yes, designed as part of the fight work" /
  "yes, built alongside the items" / "not now" options come from the working session's
  `decisions.json`, fuller than what the page put to him. *Answer, quoted:* **"yes before fighting
  it if prayer level is high enough."** — yes, in his own words, overriding the page's "not now"
  default and without picking between the two "yes" channels `decisions.json` offered; that split
  is left to whoever schedules the work. *Built:* `fi-aura-sight`.
- **Prayer armour exception.** *Question:* every armour piece today requires Endurance or
  Flexibility — should the Abbey/Still-Hour outfits and holy books be allowed to require Prayer
  instead? *Answer:* **"allow it."** — yes, the Prayer exception is allowed.
- **Health-skill gear restriction.** *Question:* should gear boosting a Health-recorded skill drop
  only from that skill's own kind of workout (monk's robes from meditating, Fellrunner kit from
  endurance work, diving goggles from swims)? *Answer:* **"yes."**
- **First wearable wait.** *Question:* accept that a new player may wait beyond a few workouts for
  a first piece of wearable gear, or give the Barbell better early odds? *Answer:* **"accept the
  wait."**
- **Legendary rarity.** *Question:* keep the roughly 18% chance of ever finding a legendary over
  1,000 full-size workouts, or make legendaries more common? *Answer:* **"keep that rate."**
- **Armoury stats draft approval.** *Question:* approve the Armoury stats draft as the starting
  numbers for testing and calibration? *Answer:* **"pass."** on 24 September; **approved on
  14 October 2026** (see the Postponed section below, 3.5b).
- **Level-99 capes.** *Question:* should the three level-99 mastery capes (Iron Bar/Chest, Long
  Road/Endurance, Still Hour/Prayer) be awarded automatically on reaching level 99, rather than
  dropping at random? *Answer:* **"awarded at 99."** — yes, automatic award.
- **Monsters, bosses and XP gear.** *Question:* should monsters/bosses ever drop gear that raises
  real-workout XP, or should that stay workout-only? *Answer:* **"monsters & bosses as well as
  from workouts."** *Changes:* this **reverses** the rule the item-concepts doc and the 4 September
  fight design both currently state ("Fights never pay XP gear" / every real-life XP boost comes
  only from workouts). Fights and bosses may now drop XP-boosting gear too. This is the single
  biggest rule change in this batch and needs its own amendment pass against
  `docs/product/2026-09-03-fights-monsters-and-loot.md` and the item-concepts doc's own stated
  rule before anything is built to it. **Done 28 December 2026**, with odds proposed for Ollie:
  `docs/superpowers/specs/2026-12-28-fight-gear-design.md`.

## 4.2 The art plan (PR #152)

Source: `docs/superpowers/plans/2026-09-23-game-asset-production.md` and
`docs/art/2026-09-23-asset-inventory/README.md`, PR #152 (`codex/asset-inventory-plan`).

- **Approve the plan.** *Question:* start the first production step (tidy-up, the two potion
  pictures, resizing the 48 approved Armoury pictures)? *Answer:* **"yes."**
- **Coins picture.** *Question:* until coins are removed, may the Coins item reuse the Kinetics
  coin picture, or does it need art of its own? *Answer, quoted in full:* **"just remove coins
  from the game now if it isnt already. we use kinetics here."** *Changes:* rather than picking an
  option, Ollie says to execute the already-standing "coins are deleted" decision (2026-09-06 grill
  session, item 22) now, if it hasn't happened yet, instead of spending art effort on a coin
  picture. In his own words the one currency is **Kinetics**, not Move Points: decision 22 said
  junk loot would sell for "fractional Move Points," and the 2026-09-10 Kinetics-forging design
  replaced that XP-to-currency conversion with Kinetics instead (4,000 eligible workout XP → 1
  Kinetic). That design fixed the conversion rate only; what junk loot itself should be priced at
  in Kinetics is a separate question decision 22 raised and this record does not settle. Pricing
  items in Kinetics and giving it a spend path are still open, and that work is carried by
  `wd-move-point-economy`.
  *Building:* PR #170 (`claude/remove-coins`, draft, not yet merged) carries the runtime removal:
  fight submission stops crediting coin drops to the bag, the shop refuses every sell/buy, and a
  migration deletes coin stacks. Coins stay in the game, for every existing client, until that PR
  merges; see `it-coins-removed` for its current status. `wd-move-point-economy` no longer carries
  the removal itself; what remains there is only pricing junk loot in Kinetics by rarity and giving
  Kinetics a spend path — Kinetics today has no spend path at all. Neither node is claimed or built
  by this item.
- **The 21 older pieces.** *Question:* should the 21 older weapons/armour pieces with no pictures
  stay alongside the 48 Armoury pieces and get pictures of their own, be replaced, or be decided
  item by item? *Answer:* **"stay and get pictures."**

## 4.3 Picture choices (PR #153) — passed on 24 September, partly resolved since

Source: `design/concepts/inspiration/2026-09-23-missing-assets/README.md`, on
`origin/codex/asset-inspiration` (PR #153) — not on master. This is the version of that README as
it stood when Ollie answered.

Ollie wrote **"pass on these questions"** for all seven concept-art picks put to him that pass (two
reward-potion bottles, three reward-item fragments, the Lowlands starting look and the Moor Bandit
look), each offered as an A/B/C choice. None of the seven were answered at the time.

**What changed since, later the same day, on the same PR #153 branch — not part of Ollie's "pass,"
recorded here so a later session does not re-ask a settled question or offer retired options:**
the seven original options above were rejected and retired. AD-035 (`docs/art/decision-log.md`)
records that the original reward-potion and Lowlands previews were rejected by Ollie and the Moor
Bandit scene was rejected earlier; all five boards and their prompts are retired, and the
retirement note (`design/concepts/inspiration/2026-09-23-missing-assets/README.md`, current
version) states "None of these concepts is an approved style reference or a remaining selection
candidate." A new potion pass followed (AD-036, three candidates each for Preservation Potion and
Bonus XP Potion), and Ollie chose from it (AD-037, quoted in full): **"Preservation Potion: A) /
Bonus XP: C)."** Those two picks are settled and their masters are approved
(`design/items/approved/reward-potions-v1/`); do not put the original potion options to him again.

**Still open:** a new fragment pass (AD-038) proposed three candidates each for the Iron Frame, Ash
Icon and Moor Palette fragments, matching the approved equipment style and the chosen potions, but
none is selected yet. The "Postponed" section below asks about these new AD-038 candidates, not
the three original fragment options Ollie passed on, which are retired along with the rest. A new
Lowlands starting look and a new Moor Bandit look have not been re-proposed since their originals
were rejected and retired — no replacement candidates exist yet, so there is nothing to put to
Ollie for either one today; a fresh set of options needs generating first.

## Device checks and the Codex item

Source: `docs/operations/production-runbook.md`, `docs/operations/2026-09-09-*`,
`docs/operations/2026-09-13-*`, `docs/operations/2026-09-16-watch-inventory-parity.md`,
`design/reviews/2026-09-23-watch-skill-complication/README.md`, `HANDOVER.md`. Both devices
updated to build 2290 at 00:26 UK time on 24 September.

The raw reply did not carry its own "5. Devices" heading — three answer lines appear appended
after the 4.3 "pass" note instead ("c. yes", "d. yes, although clue scroll doesnt render on watch,
its just a box", "i. yes"). Matched by content against the open device questions, these are
section 5's own **5c** (maximum heart rate), **5d** (inventory dragging) and **5i** (the
real-Watch accessibility check) — the same lettering "Postponed: ask again another day" uses below
for the six device questions Ollie did not answer, so the two sections agree on one scheme. The
"6. Codex" heading that follows those three lines is blank — Ollie wrote nothing there.

- **Maximum heart rate (5c).** *Question:* in Settings → Workouts from Health, is the
  shown maximum heart rate about right, or should Ollie type his own figure? *Answer, quoted:*
  **"yes"** — accepts the option "It's about right, keep it," i.e. the figure Ironroad already
  computes (from a year of recorded workouts, or 220 minus age with none) stands; no figure of his
  own to type in.
- **Inventory dragging, both devices (5d).** *Question:* does dragging/swapping an
  item in Inventory work properly on the iPhone, and separately on the Watch (without the screen
  scrolling instead)? *Answer, quoted in full:* **"yes, although clue scroll doesnt render on watch,
  its just a box."** *Changes:* dragging itself works on both devices; the clue scroll item
  specifically has no Watch art yet and shows as a plain box there. *Building:*
  `sh-watch-clue-scroll-art` on `claude/watch-clue-scroll-art`, PR #166.
- **Real-Watch accessibility check (5i).** *Question:* drop the real-Watch check of
  VoiceOver, extra-large text and Reduce Motion, relying on the Simulator tests instead? *Answer,
  quoted:* **"yes"** — accepts the option "Yes, drop it"; the real-Watch accessibility check is
  dropped, the Simulator tests stand in for it.
- **Codex reopen.** *Question:* since Ollie created a new Codex project at `~/Developer/ironroad`
  on 19 September and has worked in it since, shall the leftover roadmap item asking him to reopen
  the project in Codex be closed? **Not answered** — Ollie left the "6. Codex" heading blank; do
  not treat that silence as an answer. It needs no answer either way, though: the roadmap node
  `qa-ironroad-editor-reopen` was already released to `live` before his answers arrived, at
  00:39 UK time on 24 September (commit `8a811f15`, "Codex reopen done," from `claude/device-rollout-live`),
  on the same evidence the question describes — Codex's saved-project list shows a project named
  "IronRoad2" at `/Users/ollie/Developer/ironroad`, created 19 September and used since. So there is
  no question outstanding here to postpone; if Ollie disagrees with that closure when he sees this
  record, the node can be reopened.

All other device checks (5a, 5b, and 5e–5h below: watch-face complication looks, closed-app
notification proof, Watch taps/Crown/readability, Watch-without-phone proof, the
background-delivery test, and the instant-webhook prove/drop with its address) were not answered
and are postponed below, quoted from the working session's `decisions.json`. That file is fuller
than the page Ollie actually answered on 24 September: its 5a sub-question about Skills-complication
look-alikes, and 5h's follow-up about the webhook address, were never put to him in that pass — see
the note where each appears below.

## Postponed: ask again another day

Unanswered in this pass, or raised since; ask again. Do not treat silence as an answer. Most items
below were on the 24 September page and Ollie skipped them; a few (marked where they appear) were
never put to him at all and surfaced only afterward while checking his other answers against the
branches that build them.

- **Weekly-throttle arrow-before-warning gap (new, arising from 3.1g).** This was never put to
  Ollie on 24 September — it surfaced afterward while checking answer g against PR #127's own
  spec — so it is not a question he skipped, but one this record raises for next time. *Question
  to ask:* "If a decay warning already went out this week and a second skill's arrow turns red
  before its own warning can, because of the weekly-throttle limit, should that second skill get
  its own warning right away, or wait for next week's?" *Why it matters:* the weekly decay digest's
  at-most-weekly limit (kept, not introduced, by PR #127) can hold a second skill's push back for up
  to seven days — longer than the 48-hour warning window — so that skill's arrow can turn red, and
  the level can drop, with no warning ever having been sent; PR #127's own spec calls this the
  throttle's "accepted cost," but only Ollie's "same
  time" answer (3.1g) decides what is accepted, and he was not asked about this specific case.
- **In-app surfaces held during quiet hours (new, arising from 3.1c).** This was never put to
  Ollie on 24 September — it surfaced afterward while checking answer c against `nt-quiet-hours`'s
  own node summary — so it is not a question he skipped, but one this record raises for next time.
  *Question to ask:* "Quiet hours are meant to hold pop-ups only, but on the Watch the automatic
  result sheet and haptic (when the app is already open) and the automatic equipment-find reveal on
  both devices are held with the push instead of showing right away. Should those be changed to show
  immediately, in keeping with 'pop-ups only,' or is holding them with the push fine?" *Why it
  matters:* only Ollie's "pop-ups only" answer (3.1c) decides what quiet hours should cover, and he
  was not asked about this specific case.
- **Armoury stats draft approval (3.5b).** *Question, with the page's own caveat:* asks whether
  Ollie approves the Armoury stats draft as it stands, as the starting numbers for testing and
  calibration, and states that approving it also adopts its rules for chalk, four shake recipes and
  prayer armour. Ollie's reply was "pass" — explicitly undecided, not a rejection. Source:
  `design/items/approved/armoury-v1/balance-draft/README.md`.
  **Answered 14 October 2026:** asked "Do you want to approve the 23 September numbers as starting
  values?", Ollie replied **"yes"**. The draft's names, requirements and numbers are now the
  starting values for building and playtesting, tunable afterwards, and its chalk, shake-recipe and
  prayer-armour rules are adopted with them. Two of its effects still clash with later rulings and
  are not settled by this answer: gear that halves skill decay while worn (3 October: nothing
  softens atrophy) and fight drops of XP gear (24 September answer 11, pending its amendment pass).
- **Picture choices (4.3): fragment picks still open; potions decided; Lowlands and Moor Bandit
  have no candidates yet.** See "4.3 Picture choices" above for the full history. The original
  seven options Ollie passed on are quoted below **for the record only — all seven are retired
  (AD-035) and must not be put to him again.** What is actually open today follows after them.
  - **RETIRED — a.** "Which Preservation Potion bottle do you want: A, the squat green glass bottle
    in a bent wire cradle; B, the flat moss-green pilgrim's flask with a broad cork and a worn
    leather band; or C, the low, faceted smoked-glass bottle with an iron collar and a wax seal?"
    *Resolved (AD-037):* Ollie later chose from a different candidate set — **"Preservation
    Potion: A)"** — not from these retired options. Do not ask again.
  - **RETIRED — b.** "Which Bonus XP Potion do you want: A, the tall, angular amber bottle with a
    parchment tie at the neck; B, the small double-bell amber vial in an old brass cage; or C, the
    teardrop pale-honey flask with a dark neck and a bone stopper?" *Resolved (AD-037):* Ollie
    later chose from a different candidate set — **"Bonus XP: C)"** — not from these retired
    options. Do not ask again.
  - **RETIRED — c.** "Which Iron Frame Fragment do you want: A, a broken L-shaped iron corner with
    two rivets; B, a curved piece of iron frame with a snapped-off tab; or C, a broad angled frame
    joint with one split decorative groove?" *Superseded by a new AD-038 candidate set — ask the
    question below instead.*
  - **RETIRED — d.** "Which Ash Icon Fragment do you want: A, a chipped square ash-grey tablet with
    one broad carved sun mark; B, a tapered dark stone shard with a worn circular mark; or C, a
    cracked six-sided grey slate tile with a broad carved notch?" *Superseded by a new AD-038
    candidate set — ask the question below instead.*
  - **RETIRED — e.** "Which Moor Palette Fragment do you want: A, a broken paint tile with three
    broad patches of earth, lichen and slate colours; B, a chipped shallow paint dish with dried
    earthy deposits; or C, a long broken palette shard with three rough paint wells?" *Superseded
    by a new AD-038 candidate set — ask the question below instead.*
  - **RETIRED — f.** "Which look should the Lowlands, the first area of the journey map, start
    from: A, the Roadside Refuge (a winding open road with a pedlar's cart, a small fire and
    standing stones); B, the Old Crossing (wet stone, willows and a ruined arch you can see ahead);
    C, the Broken Way (a ruined roadside ironworking sanctuary with a bell and an old anvil,
    leading towards the Anvil fight); or A with B's crossing and C's sanctuary added later as
    landmarks?" *No replacement candidates exist yet — nothing to ask him today; see below.*
  - **RETIRED — g.** "Which look do you want for the Moor Bandit, one of the two Lowlands enemies
    alongside the Anvil: A, the Road Cutter (a lean outlaw with a moss cloak and a short sword); B,
    the Quarry Deserter (heavier padded kit, a dented open helmet and a cleaver); or C, the Fen
    Stalker (a ragged hood, reed-grey cloth and a knife held low)?" *No replacement candidates
    exist yet — nothing to ask him today; see below.*

  **Open today (AD-038 fragment candidates), word for word from
  `design/concepts/items/2026-09-24-reward-fragments-v1/README.md`, on `origin/codex/asset-inspiration`
  (PR #153):**
  - **c′. Iron Frame Fragment.** Choose A (Broken corner), B (Curved arch) or C (Stepped corner),
    or name a specific revision.
  - **d′. Ash Icon Fragment.** Choose A (Square tablet), B (Split oval) or C (Triangular shard), or
    name a specific revision.
  - **e′. Moor Palette Fragment.** Choose A (Pigment tile), B (Layered pigment cake) or C (Broken
    palette crescent), or name a specific revision.

  **Not yet askable:** a new Lowlands starting look (f) and a new Moor Bandit look (g) both need a
  fresh set of candidates generated before either can be put to Ollie again — none exist as of this
  record. That generation step, not an answer from him, is the next action for both.
- **Device checks, quoted from `decisions.json`** (Ollie's own lettering for section 5, the same
  scheme the "Device checks and the Codex item" section above uses for the three he did answer, 5c,
  5d and 5i), **which differs from the page Ollie was actually shown on 24 September in places** —
  fuller in some sub-questions, and worded differently in at least one (5b). Only the clearest cases
  of material not on that page at all (5a's look-alikes, 5h's webhook-address follow-up) are marked
  below; the rest of the wording here should be read as `decisions.json`'s own text, not a
  transcription of the page itself:
  - **5a — watch-face complications look.** The page asked about Power/Energy/Kinetics and the
    Skills complication; neither was answered. The third sub-question below (look-alikes) was not
    on the page at all — it is `decisions.json` only, never put to Ollie:
    - *Power, Energy and Kinetics complications.* "On your own tinted watch face, are Ironroad's
      Power, Energy and Kinetics complications readable, and do they look right?" Options: "Yes,
      they look right" / "No (say which one and what's wrong; a photo helps)."
    - *Skills complication.* "Does the new Skills complication (a skill you choose, Total level, or
      Lowest skill) look right and readable on your watch face?" Options: "Yes, it looks right" /
      "No (say what's wrong; a photo helps)."
    - *Skills complication look-alikes — not on the page Ollie answered.* "Is it fine that a Lowest
      skill complication looks exactly like one set to whichever skill is currently lowest, and that
      Total level and Lowest skill look the same when neither has a reading yet?" Options: "Yes,
      leave it as it is" / "No, make Lowest skill look different on the face."
  - **5b — closed-app workout notifications.** "After your next real Hevy workout with Ironroad
    closed on both devices, did the level-up notifications look right and open the right workout on
    both the iPhone and the Watch?" Options: "Yes, everything looked right and opened the right
    workout" / "No, something was wrong (say what, and on which device)."
  - **5e — Watch taps, Crown scrolling and readability.** "On your actual Watch, do the four
    figures at the top, every honeycomb cell, Digital Crown scrolling in Inventory and the Sync
    with iPhone button in Settings all respond properly, and is the text easy to read?" Options:
    "Yes, all fine" / "No (say what didn't respond or was hard to read)."
  - **5f — Watch with the phone off.** "With your iPhone switched off, did Ironroad on the Watch
    still show your skills, workout history and a result, and recover after a minute in Airplane
    Mode?" Options: "Yes, all of it worked" / "No (say which step failed)."
  - **5g — background Health delivery test.** "Will you record one short workout on the Watch and
    then leave Ironroad unopened on the iPhone for about half an hour, so I can check whether the
    phone sends it to Ironroad on its own?" Options: "Yes (tell me when you finished the workout
    and when you next opened the phone app)" / "No, drop this check."
  - **5h — prove or drop the instant Hevy webhook.** "Your workouts already reach Ironroad within
    about five minutes through its regular check of Hevy, so do you still want the instant Hevy
    webhook proved, or shall I drop that item?" Options: "Prove it: check the server's webhook
    records first, and ask me to re-save the Hevy field only if nothing has ever arrived by
    webhook" / "Drop it; five minutes is fine." *The follow-up below was not on the page Ollie
    answered — it is `decisions.json` only, conditional on proving 5h, and was never put to him on
    24 September:* if proving it, a second question follows: "does the webhook address in Hevy's
    developer settings on the Hevy website still read exactly `https://ironroad.fly.dev/webhooks/hevy`?"
    Options: "Yes, exactly that" / "No, it shows something else (tell me what)" / "I kept the
    webhook dropped, so I haven't looked."
- **Permission to merge PRs #159 and #145 — resolved without an answer; do not ask again.** The
  page's exact question: "You can merge #159 and then #145 on GitHub, or allow `env -u GH_TOKEN gh
  pr merge` in your permission settings and I'll do it." (`Codex/migration-rehearsal-portability`
  built #145; `claude/qa-test-row-sendable` built the #159 fix.) Ollie never answered it either way,
  but the question is now moot: PR #145 merged on 2026-09-24 without that permission being granted,
  and PR #159 was closed — its fix landed on master through node `qa-test-row-sendable` (status
  `merged`) instead of through #159 itself. Nothing here still needs an answer from him.

## Conventions recorded here for reuse

- **Hevy dumbbell weight is the pair's combined weight, for two-dumbbell exercises only.** When
  Ollie logs a two-dumbbell exercise in Hevy, the number he enters is both dumbbells added together
  (a "68 kg dumbbell press" is two 34 kg dumbbells), never one dumbbell alone. That is a fact about
  what the number means, not an instruction to halve it anywhere: Ollie did not say that a diary
  task, a personal record or a drop-table gate must halve this figure. Today two places judge a
  target per hand or against body mass rather than against the combined total: PR #125's diaries
  (its per-hand tasks, and its own Dumbbell-diary tonnage assumption) and the Quarryman's
  `strength_goal` random event (`it-visitor-rework`, PR #168, merged 24 September), which judges
  the best working set on any `weight_reps` exercise for the skill — dumbbell sets included, at
  their logged pair weight — against a body-mass-derived target. PR #122's personal records and
  the item-concepts drop tables judge neither such figure today, so this convention does not bear
  on either as built, and each would need to account for it only if it later adds one. Of the two
  places that do judge such a figure, only PR #125's diaries doc assumes the opposite of this
  convention for its Dumbbell diary — "dumbbell tonnage counts one bell" — so that diary's tonnage
  targets are a place this needs reconciling, left to PR #125, which also decides whether to
  compare half the logged figure or double its own target instead. The Quarryman's own design
  already agrees with this convention: its doc reads "'68 kg dumbbell press' means two 34 kg
  dumbbells, so the trace's `weightKilograms` is already the number this challenge compares
  against, with no halving or doubling needed" (`docs/product/2026-09-14-random-events.md`), so it
  needs no reconciling.
  *Coordinator's reading, not put to Ollie:* lifetime volume and any other total-weight figure use the
  logged number exactly as entered (the combined pair); a single-dumbbell exercise (a goblet squat, a one-arm row, a
  pullover) is logged as that one dumbbell's own weight and is not affected by this convention.
- **Muscle memory gets a visible tag.** The workout-result screen must show a visible identifier
  (e.g. "MUSCLE MEMORY ×2") on any skill row that benefited from muscle memory that session; this
  was previously an open question in the decay-warning-ux spec and is now settled as yes.
