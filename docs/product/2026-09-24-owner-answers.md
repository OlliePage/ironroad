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
  built to. *Building:* `nt-quiet-hours` on `claude/nt-quiet-hours` — no further change needed for
  this point.
- **b. Merge or separate at 6am.** *Question:* should several notifications held overnight (a late
  workout result, a level-up, the weekly decay warning) merge into one message at 6am, or arrive
  separately? *Answer:* **"several at once"** — sent separately, not merged. *Changes:* this
  **reverses** the assumption the built code currently carries (`nt-quiet-hours`'s own summary
  records "held items merged into one push" as the assumed behaviour). The node needs a follow-up
  fix to stop merging and instead release each held notification on its own at 6am. *Building:*
  `nt-quiet-hours` on `claude/nt-quiet-hours`.
- **c. What quiet hours cover.** *Question:* should quiet hours hold only pop-up (push)
  notifications, leaving the in-app inbox, open-app banners and tile markers unaffected? *Answer:*
  **"pop-ups only."** *Changes:* confirms the spec's stated behaviour. *Building:* `nt-quiet-hours`
  on `claude/nt-quiet-hours`.
- **d. Rich press-and-hold view.** *Question:* should press-and-holding the weekly warning open a
  larger view (skill picture, level change, XP bar) with "View [skill]" and "Pause decay" buttons?
  *Answer:* **"the warning just opens the app."** Declined — no rich view, no Pause-decay button.
  *Building:* `nt-decay-warning-ux` on `claude/decay-warning-ux`, PR #127.
- **e. Notice when a level actually drops.** *Question:* when a skill loses a level overnight,
  should there be a combined notification plus a card and a tile marker showing the old peak?
  *Answer:* **"not built."** A drop stays silent; the only visible trace is the atrophy row Ollie
  already asked for in XP history. *Building:* `nt-decay-warning-ux` on `claude/decay-warning-ux`,
  PR #127 — this closes "Open questions (not decided), item 2" as no.
- **f. Muscle-memory tag on the workout result.** *Question:* when a workout earns double XP from
  muscle memory, should the result say so? *Answer, quoted in full:* **"yes in the workout summary
  after a workout is completed, there should be some identifer that we benefited from muscle
  memory on those muscles that have it."** *Changes:* a visible tag (e.g. "MUSCLE MEMORY ×2") is
  needed on the workout-result screen, per trained skill that carried muscle memory that session.
  *Building:* `sh-muscle-memory-tag` on `claude/muscle-memory-tag`.
- **g. Tile arrow timing.** *Question:* is it fine for the tile's red down-arrow to appear up to
  ~48 hours (for Prayer, about a day) before the decay-warning notification, or should they line
  up? *Answer:* **"same time."** *Changes:* the arrow must not appear before the push warning does
  — this changes the built default (arrow first, notification later). *Building:*
  `nt-decay-warning-ux` on `claude/decay-warning-ux`, PR #127.

Not reopened: the 22 September decisions already stand — no hedged copy ("either it will degrade,
or it won't"), warnings name the skill with its pixel art (reverses decision 23), and XP history
shows a row for every nightly decay.

## 3.2 Achievement diaries

Source: `docs/product/2026-09-22-diaries.md`, PR #125 (`claude/tech-tree-ambitious-task-0d0f3b`).
Server-side ticking is mostly built but off on the live server; phone screens are not built.
**This item does not build any of the below — the answers are handed to PR #125's session.**

- **a. Read the targets first, or switch on now?** *Answer:* **"switch them on and adjust
  later"** — go live with the current 125 task targets; Ollie will edit them in DataGrip later.
- **b. History window.** *Question:* count Hevy/Health history from before Ollie connected
  Ironroad, or only since? *Answer:* **"only since joining."**
- **c. Rewards.** *Question:* keep a lamp per finished tier plus one Elite cosmetic, or move to an
  upgrading item per diary (RuneScape tabard-style)? *Answer:* **"lamps plus the Elite
  cosmetic"** — keep as built.
- **d. Dumbbell weight convention.** *Question:* for a two-dumbbell Hevy entry (e.g. a 30 kg
  dumbbell press), does Ollie log one dumbbell's weight or both combined? *Answer, quoted:*
  **"i enter 60. that is the convention i was taught. 68kg dumbbell press is two dumbbells of
  34kg."** *Convention recorded:* **Ollie's logged dumbbell weight is always the pair's combined
  total**, not one dumbbell's weight. Any diary task, record or drop-rate reading of a dumbbell
  exercise's logged weight must halve it to get the weight of one dumbbell, or treat the logged
  figure as already doubled.
- **e. Where diaries live.** *Question:* keep achievements as a tab inside Quests, or give them
  their own screen once strength standards and fight tasks join? *Answer:* **"a tab inside
  Quests."**
- **f. Treadmill run/walk line.** *Question:* is 8 minutes per kilometre (7.5 km/h) the right line
  between a Treadmill entry counting as a run versus a walk? *Answer:* **"8 minutes per
  kilometre."** Confirmed as proposed.
- **g. Climbing.** *Question:* should height climbed on a bike count toward the Hills diary, or
  walking/hiking/running only? *Answer:* **"on foot only."**
- **h. Elite cosmetic names.** *Question:* keep the seven placeholder names (Knurled Tabard,
  Twinbell Bracers, Chalked Cape, Mile-Eater's Leggings, Summit Hood, Tidewater Amulet, Lotus
  Band) or rename any? *Answer, quoted:* **"rename them. no idea what any of that was. make it a
  bit simpler, easier. still interesting."** *Changes:* rejects all seven placeholder names outright;
  PR #125's session owes new, simpler names before these go live.
- **i. Diary mottoes.** *Question:* keep the seven placeholder mottoes, or change any? *Answer:*
  **"keep them."**

## 3.3 Random events (visitors)

Source: `docs/product/2026-09-14-random-events.md` (`origin/master`). Rules and the server side for
two lifting visitors and the Roadwarden's phone screens are built; everything is switched off.
**This item does not build any of the below — the design and any redesign go through
`it-visitor-rework` on `claude/visitor-rework` (PR #168), except where noted as already resolved
elsewhere. This file does not edit `2026-09-14-random-events.md` itself.**

- **a. Accept the design?** *Question:* accept the random-events design as written (six visitors,
  one challenge each, one XP lamp plus a 15% clothing chance)? Ollie wrote his answer as a
  question — **"accept the design as written?"** — but answered every sub-question from b onward
  with changes, so this is recorded as: **accepted, with the changes given in b–i below**, not the
  as-written option.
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
  total-weight tally). Left to `it-visitor-rework` to design.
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
  (back to 7 March 2022, 270 workouts) counts with no setting to switch on.

## 3.5 Items and the Armoury

Source: `docs/product/2026-09-23-item-concepts-and-drop-table.md` and
`design/items/approved/armoury-v1/balance-draft/README.md` (`origin/master`). These answers are
also being folded into that document's own "Decisions for Ollie" section (see below); actually
adding the items to the game is separate, later work (`it-item-concepts`, `it-equipment-ladder`).

- **Which items go in first.** *Question:* the 38 items needing no new rules plus the Barbell's
  three upgrades (Blued-Steel, Star-Iron, Lodestone), the 48 items whose art Ollie approved on 23
  September, or a self-picked list? *Answer:* **"The write-up recommends the first option."** —
  the 38 no-new-rules items plus the three Barbell upgrades.
- **Chalk and heavy weapons.** *Question:* should chalk make heavy weapons hit harder once
  equipped, or lower a weapon's level requirement for one fight? *Answer:* **"hit harder."** — as
  proposed, no level-requirement bypass.
- **Mixing, before or after the ladder.** *Answer:* **"built before"** — mixing is built before
  the equipment ladder.
- **Aura sight.** *Question:* should a high Prayer level reveal a monster's aura (weakness at 40,
  strengths/resistances at 60, warning-move meanings at 80) before it's earned through fights?
  *Answer:* **"yes before fighting it if prayer level is high enough."** — yes, designed and built
  alongside the items/fight work.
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
  numbers for testing and calibration? *Answer:* **"pass."** — **still open, not decided.** See
  Postponed section below (referenced there as 3.5b, matching Ollie's own numbering of his reply).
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
  rule before anything is built to it.

## 4.2 The art plan (PR #152)

Source: `docs/superpowers/plans/2026-09-23-game-asset-production.md` and
`docs/art/2026-09-23-asset-inventory/README.md`, PR #152 (`codex/asset-inventory-plan`).

- **Approve the plan.** *Question:* start the first production step (tidy-up, the two potion
  pictures, resizing the 48 approved Armoury pictures)? *Answer:* **"yes."**
- **Coins picture.** *Question:* until coins are removed, may the Coins item reuse the Kinetics
  coin picture, or does it need art of its own? *Answer, quoted in full:* **"just remove coins
  from the game now if it isnt already. we use kinetics here."** *Changes:* rather than picking an
  option, Ollie says to execute the already-standing "coins are deleted, everything prices in Move
  Points" decision (2026-09-06 grill session, item 22) now, if it hasn't happened yet, instead of
  spending art effort on a coin picture. *Building:* `it-coins-removed` — this roadmap node does
  not exist yet and needs to be claimed by whoever picks up the coin-removal work; it is not
  claimed or built by this item.
- **The 21 older pieces.** *Question:* should the 21 older weapons/armour pieces with no pictures
  stay alongside the 48 Armoury pieces and get pictures of their own, be replaced, or be decided
  item by item? *Answer:* **"stay and get pictures."**

## 4.3 Picture choices (PR #153) — postponed as a whole

Ollie wrote **"pass on these questions"** for all seven concept-art picks (two reward-potion
bottles, three reward-item fragments, the Lowlands starting look and the Moor Bandit look). None
of the seven were answered; see Postponed section below for the exact question text.

## Device checks and the Codex item

Source: `docs/operations/production-runbook.md`, `docs/operations/2026-09-09-*`,
`docs/operations/2026-09-13-*`, `docs/operations/2026-09-16-watch-inventory-parity.md`,
`design/reviews/2026-09-23-watch-skill-complication/README.md`, `HANDOVER.md`. Both devices
updated to build 2290 at 00:26 UK time on 24 September.

The raw reply did not carry its own "5. Devices" heading — three answer lines appear appended
after the 4.3 "pass" note instead, and the "6. Codex" heading that follows is blank. The mapping
below is the coordinating session's read of those lines against the open device questions;
**[ASSUMPTION]** flagged because the raw reply's own lettering for this section could not be
matched with certainty:

- **Maximum heart rate.** *Question:* in Settings → Workouts from Health, is the shown maximum
  heart rate about right, or should Ollie type his own figure? *Answer:* **about right, keep
  it.**
- **Inventory dragging, both devices.** *Question:* does dragging/swapping an item in Inventory
  work properly on the iPhone, and separately on the Watch (without the screen scrolling instead)?
  *Answer, quoted in full:* **"yes, although clue scroll doesnt render on watch, its just a
  box."** *Changes:* dragging itself works on both devices; the clue scroll item specifically has
  no Watch art yet and shows as a plain box there. *Building:* `sh-watch-clue-scroll-art` on
  `claude/watch-clue-scroll-art`.
- **Real-Watch accessibility check.** *Question:* drop the real-Watch check of VoiceOver, extra-large
  text and Reduce Motion, relying on the Simulator tests instead? *Answer:* **drop it — rely on
  the Simulator tests.**
- **Codex reopen.** *Question:* since Ollie created a new Codex project at `~/Developer/ironroad`
  on 19 September and has worked in it since, close the leftover roadmap item that asks him to
  reopen the project in Codex? *Answer (per the coordinator's read; the raw reply left this
  heading blank):* **close it as done.** **[ASSUMPTION]** — if this reading is wrong, re-ask; the
  raw reply gives no explicit word here beyond the blank heading.

All other device checks (webhook proof, watch-face complication looks, closed-app notification
proof, Watch-without-phone proof, Watch button/Crown/readability checks, the background-delivery
test) were not answered and are postponed below.

## Postponed: ask again another day

Every question below was skipped in this pass. Ask again; do not treat silence as an answer.

- **Armoury stats draft approval (3.5b).** *Exact question:* "Do you approve the Armoury stats
  draft as it stands, as the starting numbers for testing and calibration?" Ollie's reply was
  "pass" — explicitly undecided, not a rejection. Source:
  `design/items/approved/armoury-v1/balance-draft/README.md`.
- **All seven picture choices (4.3 a–g).** Source:
  `design/concepts/inspiration/2026-09-23-missing-assets/README.md`.
  - Which Preservation Potion bottle: A (squat green bottle, wire cradle), B (flat moss-green
    pilgrim's flask, leather band), or C (low faceted smoked-glass bottle, wax seal)?
  - Which Bonus XP Potion: A (tall angular amber bottle, parchment tie), B (small double-bell
    amber vial, brass cage), or C (teardrop honey flask, bone stopper)?
  - Which Iron Frame Fragment: A (broken L-shaped corner, two rivets), B (curved frame piece,
    snapped tab), or C (broad angled joint, split groove)?
  - Which Ash Icon Fragment: A (square tablet, carved sun mark), B (tapered shard, worn circular
    mark), or C (six-sided slate tile, carved notch)?
  - Which Moor Palette Fragment: A (broken tile, three colour patches), B (chipped shallow paint
    dish), or C (long palette shard, three paint wells)?
  - Which look for the Lowlands (the journey map's first area): A (Roadside Refuge), B (The Old
    Crossing), C (The Broken Way), or A as the main look with B's crossing and C's sanctuary added
    later as landmarks?
  - Which look for the Moor Bandit: A (The Road Cutter), B (The Quarry Deserter), or C (The Fen
    Stalker)?
- **Device checks:**
  - **5a — complications look.** Do the Power, Energy and Kinetics complications look right and
    read on Ollie's tinted watch face? Does the new Skills complication (skill/Total level/Lowest
    skill) look right? Is it acceptable that a Lowest-skill complication looks identical to one
    pinned to that same skill, and that Total level and Lowest skill look the same before either
    has a reading?
  - **5b — closed-app workout notifications.** After a real Hevy workout with Ironroad closed on
    both devices, did the level-up notification look right and open the right workout on both
    the iPhone and the Watch?
  - **5e — Watch taps and Crown scrolling.** On the real Watch, do the four top figures, every
    honeycomb cell, Digital Crown scrolling in Inventory and the Settings "Sync with iPhone"
    button all respond properly, with easily readable text?
  - **5f — Watch with the phone off.** With the iPhone switched off, did Ironroad on the Watch
    still show skills, workout history and a result, and recover after a minute in Airplane Mode?
  - **5g — background Health delivery test.** Will Ollie record one short workout on the Watch and
    then leave Ironroad unopened on the iPhone for about half an hour, so the server side of
    delivery can be checked?
  - **5h — prove or drop the instant Hevy webhook.** Workouts already reach Ironroad within about
    five minutes through the regular Hevy check — should the instant webhook still be proved (and
    if so, does the webhook address in Hevy's developer settings still read exactly
    `https://ironroad.fly.dev/webhooks/hevy`), or should that item be dropped as unnecessary?
- **Permission to merge PRs #159 and #145** (`claude/qa-test-row-sendable` and
  `Codex/migration-rehearsal-portability`) was not given or withheld either way.

## Conventions recorded here for reuse

- **Hevy dumbbell weight is the pair's combined weight.** When Ollie logs a two-dumbbell exercise
  in Hevy, the number he enters is both dumbbells added together (a "68 kg dumbbell press" is two
  34 kg dumbbells), never one dumbbell alone. Anything reading a logged dumbbell weight — diary
  tasks, personal records, drop-table gates — must treat the figure this way.
- **Muscle memory gets a visible tag.** The workout-result screen must show a visible identifier
  (e.g. "MUSCLE MEMORY ×2") on any skill row that benefited from muscle memory that session; this
  was previously an open question in the decay-warning-ux spec and is now settled as yes.
