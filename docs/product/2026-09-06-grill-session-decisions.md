# Grill session — decisions taken

**Date:** 6 September 2026, two sessions · **Status:** decided by Ollie; binding · **Origin:** an
adversarial walk through `docs/product/2026-09-06-ironroad-pitch.md` and its Appendix B (round one, decisions 1 to 15),
then a second session on cardio, the fight's inputs, collections, the economy, notifications, the Watch and accounts
(round two, decisions 16 to 26, with consistency findings across both rounds).

This record is Ollie's, reproduced verbatim below the rule. Where it contradicts
`ironroad-app-spec.md`, `README.md`, `HANDOVER.md`, the product designs under
`docs/product/`, the two contracts or the pitch document, this record wins until those
documents are corrected. The plan that makes the corrections, changes the tech tree and
commissions the work is `docs/superpowers/plans/2026-09-06-grill-session-pivots.md`.

---

Fifteen decisions arising from an adversarial walk through the investor pitch and Appendix B. All nine of Appendix B's open items are closed. Six further decisions were forced by contradictions found in the document itself. Every superseded passage is named at the end so the spec, README and HANDOVER can be corrected in one pass.

## 1. The no-instruction rule is split in two

Decided. The single ban in Commitment 2 becomes two rules, and only one of them survives.

The speech rule stands and tightens in scope: no screen may name a training action. No exercise, no load, no rep count, no frequency, no session. This remains machine-enforced by the banned-vocabulary scan, which narrows from muscle groups and modalities to exercises, loads, reps and schedules.

The economy rule is withdrawn. The app may shape training. The world may state requirements about itself — the causeway wants Haul 60, this boss is soft to blunt, the shorter fork wants endurance — and the user draws the inference. A requirement is a fact about the world; a prescription is a fact about your programme, and only the second is banned.

Why. The economy rule was already false. P = 1 + 4 × (level/99)² pays 1.65 at level 40 and 4.61 at level 94, so an identical set in your strongest skill is worth 2.8 times one in your weakest — and across the full range, nearly five times. The document rejected four features on a test its own core formula fails. Separately, Section 9 concedes the app's effect on a real programme is a rounding error, which means the purity was buying nothing while costing the world any reason to exist.

Unblocks. The neglect bonus (now simply permitted, and correctly understood as the correction that cancels P's side effect rather than a favour), the comeback bonus, bonus weekends, the widget showing your five lowest, the collection log's empty slots, boss weaknesses by skill, and skill-gated shortcuts that may now name the skill rather than only the verb.

Costs. Section 10's safety answer must be rewritten. The refusal to coach is no longer what makes the product safe; the refusal to prescribe a specific lift is. Four rows leave Section 8.5's rejection table and are replaced by one paragraph explaining why the position changed.

## 2. Session multipliers stack multiplicatively, uncapped

Decided. Fresh legs, comeback, muscle memory, bonus weekends and gear all multiply. No cap. Bonus weekends are set at 1.5× and may never exceed 2×.

Why the 6.93× worst case is safe. Comeback fires at seven idle days; strength atrophy has a twenty-one-day grace, so on day seven there is no lost ground for muscle memory to pay on. The two large terms cannot co-fire until past day twenty-two, by which point a four-a-week trainee has skipped a dozen sessions to buy back ground they already owned. Muscle memory is structurally unfarmable in any case — it pays double only below a level once held, so it can shorten a recovery and never produce a gain. The everyday stack is Fresh legs × gear × the occasional weekend, or 1.73×.

The one live combination. Comeback against an announced bonus weekend reaches 3.3×, which is break-even for a three-a-week trainee who rests the preceding week. Shipped deliberately: the only exploit it creates is taking a rest week. At 3× weekends the same stack reaches 6.6× and skipping becomes plainly profitable, which is why the ceiling is binding.

## 3. Lamps never merge

Decided. Lamps are applied one at a time. A batch-spend control applies several sequentially under one confirmation.

Why. At level 94 the next level costs 826,944 XP, so a Standard lamp is 41,347 and five of them come to 206,736 — exactly one Radiant. Merging makes the rarest lamp purchasable with commons and undoes the argument that an event is what an ultra-rare drop should be. Sequential spending is also never worth less and is worth more across a level boundary, since the next level costs more once you have crossed it. Merging is a downgrade wearing the clothes of a convenience, and it is an interlock, which Commitment 6 bans.

## 4. XP and levels are a projection of the raw ledger

Decided. The raw workout stream becomes the only authoritative state. XP, levels, peak levels, the atrophy decay log, the muscle-memory ledger, fitness level and the Move Point balance are all deterministic projections of it. Correct the source in Hevy and the projection replays; levels may roll back, with a notification.

Supersedes Commitment 5's promise that XP is appended once at ingest and never recomputed. The replacement promise: nothing is ever taken from training that actually happened.

What replays: everything derived from workouts. What never replays: visited nodes, resolved fights, gathers, purchases, opened drops. The world has been played and cannot be unplayed. Unopened drops are re-rolled at the corrected session size. Move Points become a projection and may go negative, in which case the balance must be trained off before walking resumes.

Why it matters more than it sounds. A single mistyped weight was previously unrecoverable. Logging 300 kg instead of 100 sets e1RM_best to 350; genuine 100 kg sets then score I = 0.286, and 0.286^2.5 is 0.044 against the 0.679 they deserve — six per cent of their value. With the rolling best held 21 days, decayed 4 per cent a month and floored 15 per cent below peak at 297.5 kg, that exercise never recovers. Under a projection the correction simply replays.

A correction is never local. Fixing a session from three weeks ago changes the rolling best, which changes I for every set after it, which changes XP, which changes the level, which changes P for every subsequent set. For a two-year account that is roughly 400 sessions and 10,000 sets — milliseconds of arithmetic, but a batch job rather than an edit.

The Move Point exposure this closes. Points scale linearly and without a ceiling, so a session inflated tenfold banks ninety points, enough to walk the whole Lowlands and collect every node reward on it. Under the negative-balance rule the cheat works off about ten sessions of walking, which is more than the region was worth.

## 5. Every workout is stamped with its formula version

Decided. Each workout carries at ingest the version of the scoring formulas that scored it. Replay uses the recorded version, so changing a constant in Appendix A affects only sessions logged afterwards. Deliberate re-scoring of all history is permitted as a named, announced one-off when a formula proves wrong rather than merely improvable.

Why now. This is a now-or-never schema decision. Without the column you cannot retroactively determine which formula scored a session logged in 2027. It also repairs the inversion that projection creates: append-once protected history from the author, and projection removes that protection unless versions are recorded. Someone could otherwise lose four levels in September because a number was tuned on a Tuesday, having done nothing themselves and having nothing to correct.

## 6. Lifting XP gains an absolute-strength term

Decided.

```
setXP = reps × 100 × I^2.5 × P × (e1RM / bodyMass)^0.5
```

Why. Under the previous formula getting stronger earned nothing, permanently. I = weight / e1RM_best, and the rolling best rises with you, so a working set sits near I = 0.65 whether you are benching 75 kg or 150 kg. Doubling your bench over three years left XP per set identical. Only P raised the earning rate, and P is driven by accumulated volume rather than capability. Concretely: three sets of eight at 20 kg on a first session and three sets of eight at 150 kg both scored 2,400 XP and both landed at level 15.

Calibration. A lifter at twice bodyweight earns 2.6 times a beginner at a third of bodyweight for the same set. At exponent 1.0 the gap would be 6.7×, which is too much for a game people are meant to start.

The cutting objection does not survive the square root. An 80 kg lifter with a 140 kg estimated max carries a factor of 1.323. Bulking to 90 kg with the usual ten per cent added to the bar gives 1.308, down one per cent. Cutting to 72 kg with five per cent off the bar gives 1.359, up 2.7 per cent. Against a 2.6× spread, a hard cut buys noise. Section 8.5's rejection of body mass in XP is reversed.

Consequences. Body mass is now required at ingest, so it must be captured at onboarding and read from Health thereafter. A later weigh-in re-scores the sessions that used a stale figure, which is free under decision 4 and makes Section 8.2's weigh-in idea useful rather than decorative. As a side effect the term partly fixes the early game on its own: a beginner at four-tenths of bodyweight carries a 0.63 factor, so a first session lands near level 12 rather than 17, and the factor climbs toward 1.0 as they actually get stronger.

## 7. Everyone starts at level 1, with a prologue and one backfilled session

Decided. No full history import. The most recent Hevy workout is backfilled if it falls within the last fourteen days, and a scripted prologue teaches the game on the day of install.

Why the dead zone had to be filled. Without backfill the app is empty on install — fifteen tiles at level 1, no points, no gear, no drops, a mannequin — until the next real session, which for a three-a-week trainee is on average two and a half days away. That sits exactly where new-app churn is highest, and the design has removed every conventional way of filling it.

Shape after onboarding. A first session has no rolling best, so I lands at 1.0 and the new bodyweight term pulls the result to roughly level 12. A new user therefore opens the app with three or four tiles in the low teens and eleven at 1: visibly begun, obviously unfinished.

Guard. Prologue strings are covered by the vocabulary scan as strictly as any other surface. Teaching a game means telling someone what to do, and do some calf raises is the sentence a tutorial writes without thinking.

## 8. Prayer pays 136 XP per minute under a credited-minute curve

Decided. The first 60 minutes each day count at full rate, the next 30 at half, and nothing beyond 90 — a ceiling of 75 credited minutes. Minutes overlapping a detected sleep interval are not credited at all, computed on device from data already read with consent.

What this produces. Ten minutes a day reaches level 66 in year one and 89 over a decade, honouring the spec's stated target. Prayer becomes the fastest-levelling skill in the game.

Accepted exposure. A daytime timer running 90 minutes still reaches 86 inside a year and 99 in about five, against 8.9 years of real training for a single lifting 99. Mindfulness is genuinely unverifiable — every signal that catches a timer also catches somebody sitting quietly at a desk. The blast radius is contained: prayer XP flows nowhere, fights never write XP, so a farmed level buys easier fights and an inflated total and touches none of the other fourteen skills.

Still open: the same curve shape and a rate for flexibility.

## 9. Regions are tiered behind bosses, and the current region never runs dry

Decided. Each boss defeated opens the next terrain, with harder monsters and more complex ground costing more Move Points per leg — the standard RuneScape and WoW structure. Bosses gate the next tier and nothing else. Where a player already stands keeps giving: encounters respawn, the pedlar rotates daily, gathers roll again on arrival.

The problem this solves. Move Point income rises roughly fivefold across a career, entirely through P. Section 4's Monday session banks nine points at the owner's total level of 96 where P is essentially 1; at level 70 across the board it pays 27, and at level 90 about 40. Four sessions a week mid-career is 108 points against a twelve-leg Lowlands. Tiered costs absorb that growth.

The problem it does not solve, accepted. Points never expire and are uncapped, so a player arrives at each new tier carrying the previous tier's surplus and clears the new region in one sitting. Daily rhythm therefore comes from the merchant's daily rotation and from respawns, not from movement, and movement is allowed to be bursty.

The wall that had to be softened. Fights write no XP, so playing the game cannot make you better at the game — the grind that gets a RuneScape player past a boss does not exist here. Gear helps, and the property test guarantees a geared-win level strictly below the naked-win level, but gear drops from training too, so every route past a boss ran through the gym. A player who is injured, beginning, or simply not strong enough yet would have met a wall with nothing behind it. Under this decision the game stops advancing rather than stopping.

## 10. Encounters are server-side objects, open until resolved

Decided. Issuing a fight seed opens an encounter. No other fight may begin while one is open, and re-entering resumes the identical seed and board. An open encounter closes by a win, a death or a Flee.

Why. Nothing previously stopped a player force-quitting a losing fight and never submitting a play list, which made death — the rot pile, the three kept items, the walk back from the hearth — entirely optional. The same hole existed one level up if tapping a den twice issued a fresh seed. Under this rule a crash or a flat battery costs nothing, because you return to the fight you were in, and quitting deliberately achieves nothing.

### 10a. Flee is an endurance gamble

Decided. Flee unlocks at a threshold endurance level and its odds improve with endurance thereafter, measured against what you are running from. Each species carries a pursuit rating — roughly 20, 45 and 70 across the three tiers — and:

```
P(escape) = clamp(0.15, 0.90, 0.5 + (endurance − pursuit) × 0.01)
```

At endurance 40 that is a 70 per cent chance against a tier-one bandit and 20 per cent against a tier-three boss. At endurance 90 it caps at 90 per cent against the bandit and returns to 70 against the boss. The floor of 0.15 means fleeing a boss is always a genuine gamble and never a routine exit, which is what keeps death meaningful.

On failure the monster takes a free uncontested turn and the fight resumes. If that attack kills you it becomes a death and the monster did indeed hunt you down; if it does not, you are still in the fight with less left. Each attempt also costs Stamina, so repeated attempts are self-limiting without needing a rule that says so.

Endurance rather than conditioning, because a chase is sustained rather than explosive, it reads instantly to a player, and conditioning already feeds Stamina — this gives the two cardio skills distinct jobs instead of overlapping ones.

Why it is worth having. It is the first mechanic that gives cardio a concrete job inside the fight system, so a lifter and a runner genuinely play differently rather than differing only in a number. It also passes decision 1 cleanly: Flee · Endurance 30 states a fact about the world and never names a training action.

## 11. Character style: painterly, over 3D-authored geometry

Decided. The body is generated geometry driven by shape keys; style is applied through material and post rather than drawn.

Why painted pixel was never available. Five continuous growth axes quantised to only five steps each gives 3,125 distinct bodies; at eight frames a clip across seventeen clips that is over 400,000 frames for the naked figure before a single garment. Hand-drawn pixel art means drawing those. It is viable only by abandoning continuous growth, which is the mechanic the character exists to express.

Why not realistic. Highest artist-day cost against the twenty-to-thirty-day estimate that Section 10 already calls the largest single line in the plan, maximum uncanny-valley risk at sprite resolution, and it turns a depiction of a body into something nearer a photograph of one — which changes how a user reads their own atrophy. Painterly is also where the requirement that armour transmit at least 0.35 of the growth beneath it becomes a shader problem rather than a redraw of every plate at every mass.

## 12. The body follows current level on all five axes

Decided. Unchanged from the character contract. Mass, leanness, proportion, bearing and weathering all track where you stand today, because a visual that can only ratchet upward stops carrying information.

Scale, corrected. The twelve-level atrophy floor bounds the fall: a chest peaking at 90 drops only to 78, about thirteen per cent of the growth range or roughly three percentage points of chest width. The visible consequence of a long layoff is imbalance between maintained and neglected regions — the contract's own top-heavy example — not a figure deflating back to a mannequin.

## 13. Render live 3D on the phone; keep the bake for stills

Decided. RealityKit renders the character in the app. The existing bake pipeline is retained to produce still frames for the widget, the complication, notifications and share cards. The device floor is a current-generation iPhone; the app is not designed down to old hardware.

Why the bake stopped being the only path. A baked atlas is stored appearance state, which the character contract forbids in spirit. The proposal to make the journey view home, with a close follow-camera behind the walking figure, needs a free camera that a fixed-angle sprite set cannot provide. And the world already carries weather and light rigs by hour, which a live character inherits for nothing and a baked one must be re-baked against.

Nothing is discarded. The art cost is identical either way — geometry, garments and shape keys are needed for both paths, and only the render differs. Stills are required regardless, which gives the bake tooling a permanent job.

## 14. Headline numbers

Decided. Total level leads the Home card and the widget, and only ever rises. Fitness level appears on the character and fight screens, where it decides hit points and therefore reads as capability rather than as a score. Aerobic efficiency lives inside the endurance skill detail and nowhere else, because a noisy trend line on a home screen becomes a number people check daily and feel bad about — a streak wearing a graph.

## 15. Ship order: architecture first, one deploy

Decided. Apple developer setup starts immediately and independently — App IDs, an APNs key, signed builds — because it is administrative, has external lead time and is not a deploy. Then merge the avatar and fights branches to master and put the Python suites under the local gate. Then land the replay architecture, formula versioning, the new setXP and the prayer curve. Then deploy once, and prove one closed-app workout arriving as a push on a real iPhone and Watch.

Rationale. Two of today's decisions rewrite the scoring transaction the pending batch contains, so shipping it first would mean deploying code about to be replaced. The branches merge regardless: decision 13 did not invalidate them, and a branch's cost rises with its age rather than its size.

## What is now false in the existing documents

| Passage | Status |
|---|---|
| Commitment 2 — "never pays differently for different training" | Split into a speech rule and a withdrawn economy rule (decision 1) |
| Commitment 5 — "XP is appended once at ingest and never recomputed" | False. XP is a projection (decision 4) |
| §8.5 — route affinity, cardio bonus on Move Points, hard skill gates, boss weaknesses naming a skill | Rejections reversed (decision 1) |
| §8.5 — "Body mass in XP — rewards cutting" | Reversed; the effect is 2.7 per cent (decision 6) |
| §10 — "we deliberately refuse to coach, and that refusal is what makes the game safe" | Rewrite: the refusal is to prescribe a specific lift (decision 1) |
| Appendix A — setXP | Gains × (e1RM / bodyMass)^0.5 (decision 6) |
| Appendix A — prayer rate | Set at 136 XP/min with a credited-minute curve (decision 8) |
| §5.4 — "movement is the only sink" | Still true; leg costs now vary by region tier (decision 9) |
| §0 — "one 256 MB machine" as a design constraint | Server-side only; the phone targets current hardware (decision 13) |

## New work created, not currently on the tech tree

A formula-version column and version registry. The projection engine, replay job and rollback notifications. Move Point balance as a projection, including negative balances. Unopened-drop re-rolling. Body mass at ingest and weigh-in-triggered re-scoring. The prayer credited-minute curve and the sleep-overlap exclusion. Region tiering with per-tier movement costs and respawning encounters. The open-encounter server object. Per-species pursuit ratings and the Flee roll. The RealityKit render path. The scripted prologue. A narrowed vocabulary scan that also covers prologue strings.

## Still open (after round one; superseded by round two's list below)

The endurance level at which Flee unlocks. The flexibility rate and its credited-minute curve. The exact bonus-weekend figure within the ≤ 2× ceiling. Whether the drop table's 1,250 XP quality cap already neutralises XP inflation on drops — checkable in the code, not in the document. Reforging as the coin sink. Accounts and per-user Hevy keys, which still need a product design that does not exist.

Not yet grilled after round one: the fight system in detail, the collection log and clue scrolls, the notification outbox, the shop economy and the four-to-one buy-sell spread, the Watch's role beyond push, and the cardio calibration between the MyZone and kilocalorie paths. Round two took all of these.

---

# Round two

Eleven further decisions, covering cardio calibration, the fight's inputs, collections, the economy, notifications, the Watch and accounts.

## 16. Cardio reads recorded workouts only

Decided. Only heart-rate minutes inside a workout recorded in Health count. Ambient heart rate does not. The kilocalorie path is documented as the fallback for sessions arriving without heart-rate data, not as a second scoring method.

Why the max is not a choice. max(MEP × 60, 480 × kcal / bodyMass) requires kcal > bodyMass × MEP / 8 for the kilocalorie path to win, which for an 80 kg person at zone one means burning over 600 kilocalories in an hour at a heart rate of 100. It never fires when heart rate is present. Section 4's own hike confirms it: four hours mostly in low bands is about 300 MyZone points and the quoted 18,000 XP, against 8,400 on the kilocalorie path.

What ambient reading would have cost. Four hours a day of ordinary life above 50 per cent of maximum heart rate is 240 points, 14,400 XP a day, 5.3 million a year, and endurance level 89 for existing — the step-count idle game failure Section 1 opens with.

## 17. Cardio attributes to muscle groups; the rate drops

Decided. Cardio modalities attribute like lifting does. Running feeds endurance at 100 per cent and conditioning, calves, quads and hamstrings at 33; cycling feeds quads and glutes; swimming feeds back, shoulders and core; rowing feeds back, hamstrings and core. The rate falls from 60 XP per MyZone point to roughly 20 so total session value stays comparable. This replaces the two-per-cent-per-100-metres ascent token.

Why. At 60 XP a point, an hour's gentle walk paid endurance 3,600 while a heavy leg session paid each of five muscles 1,840 — a walk beating hard legs two to one per skill, and a steady run beating it nearly six to one. More importantly, a distance runner's calves, quads and hamstrings earned nothing at all, in a product whose home screen is fifteen muscle tiles.

Note against Section 5.1. The claim of no hand-maintained mapping now needs qualifying. Lifting attribution stays automatic from Hevy's template data; the cardio modality map is authored, though at perhaps ten modalities against Hevy's thousands of exercises it is small enough to maintain.

## 18. Damage comes from the weapon's named lifting skills

Decided. Each weapon names the lifting skills it reads — a maul reads back and shoulders, a bow back and forearms, a blade forearms and triceps, a shield core. Damage from lifting, Stamina from cardio, Chi from prayer.

Why. Nothing in the specification said where damage came from, so the eleven lifting skills entered combat only through fitness level's 50 per cent term — itself halved by its own min(lifting) component. For a realistic lifter with a mean of 57 and calves at 25, lifting contributed 0.36 × mean against cardio's 0.4 × mean. A runner walked into fights with about forty per cent more health than a serious lifter and more Stamina, and the lifter was compensated with nothing.

This also gives every one of the eleven tiles a distinct job, makes gear selection follow the body actually built, and states a requirement rather than a prescription, so decision 1 permits it as written. Combined with decision 17, a runner's legs now level, so gear choice becomes meaningful for endurance athletes too.

## 19. Hit points come from lifting and body mass

Decided. Muscle absorbs damage. Cardio owns Stamina and Flee. Fitness level becomes a derived headline that no mechanic depends on — which is what combat level is in Old School RuneScape.

A pleasant accident. Body mass is now an input to both setXP and hit points, in opposite directions: understating it raises XP and lowers health. The lie costs in combat exactly what it buys in progression, so neither can be optimised alone.

## 20. Clue scrolls never expire

Decided. No clock at all. A scroll completes whenever training happens to satisfy it. One scroll open at a time, with no new scroll dropping while one is live, and scrolls live in their own container rather than the 28-slot bag.

Why the seven-day expiry had to go. A scroll drops at ten per cent a session, so four sessions a week is about twenty-one a year. At roughly fifteen per cent perishing, a calendar expiry manufactures three small failures a year, arriving during exactly the weeks Section 4 promises the character will sit patiently by the fire and nothing will nag. The rejection table kills consecutive-day streaks for being anti-rest-day mechanics, and then ran the quest system on a calendar.

## 21. The collection log is a curated movement table

Decided. Roughly 200 canonical movements, authored. Bench press is one slot however it was performed, with barbell, dumbbell, machine and Smith recorded as marks inside it. Custom and unrecognised exercises still feed muscle attribution normally but sit outside the log.

Why. (Assumption: Hevy ships several hundred built-in templates and permits unlimited user-created ones — verifiable in the code, not from the pitch.) Section 5.3 says the empty slots quietly point out that you have trained hamstrings with nothing but a leg curl for two years, and that message only lands if the empty slots are ones a person could plausibly fill. Against forty hamstring entries of which most are duplicates or machines your gym does not own, emptiness reads as noise. The tier depths are correct and unchanged: a hundred sessions is about a year of benching twice a week.

## 22. Coins are deleted; everything is priced in Move Points

Decided. One currency. Junk loot sells for fractional Move Points scaled by rarity — session drops, gathered items and fight spoils alike. The death pile is priced in Move Points as Section 8.3 proposed. Buying still costs four times selling.

Why coins had to go. Coins had supply and no demand. Death cost none, consumables dropped free from gathers, and the merchant's daily rotation ran out of things worth buying. Reforging was the only proposed sink and remains unbuilt. Move Points, by contrast, acquired a scaling sink in decision 9 when tiered terrain made later legs cost more.

Why it does not become perpetual motion. Four sessions a week is 28 drop entries; if half are junk at a quarter point each that is 3.5 Move Points a week against 108 from training mid-career, about three per cent. On the world side, eight legs a day past two gathers yields around 3.5 points a week for 56 legs spent. The loop is net negative by roughly two orders of magnitude, and Commitment 1 protects the XP ledger specifically — it already states that gathering never touches it.

Engineering. Fractions must be fixed-point integers, thousandths of a point or similar, never floating point, or the byte-for-byte agreement between the Python and Swift implementations that Section 6.2 depends on breaks the first time a rounding differs.

Accepted risk. No invariant test pins the ratio of loot-derived to training-derived Move Points. The margin is real today and the pricing is a tuning knob with no guard on it.

## 23. Decay warnings become one weekly digest

Decided. At most one push a week during a layoff, counting rather than naming: three skills drop a level in the next few days. Tapping it shows which. Tile markers and the inbox carry the detail.

Why. One warning per skill per week across fifteen skills reaches fifteen pushes a week. Cardio grace lapses at seven days and strength at twenty-one, so the barrage begins in week two of a break and peaks around weeks four to six — the exact stretch the design promises will be silent.

## 24. Corrections are a second kind of notification

Decided. Decision 4 makes "one immutable outcome per workout" false, since XP now replays. Corrections fire one push per correction event rather than one per affected skill, and name the cause — you changed Monday's bench press; chest is 58 — so the message reads as the user's own edit rather than as the app taking something away. The stone banner shows the largest level-up and counts the rest, since a run now levels five skills at once.

## 25. The Watch shows live cardio XP

Decided. During a Watch-recorded cardio workout the Watch displays XP accrued and the distance to the next level. The Live Activities rejection was reasoned from lifting, where the webhook only fires at the end; cardio has a start event and live heart-rate data.

Guards. The live figure is provisional; the finalised score is the authority and a level-up banner never fires from the preview. No haptics and no audio, and the figure updates on wrist-raise rather than ticking continuously, so it remains a number the runner chooses to consult rather than one that arrives unbidden.

Accepted risk. Distance-to-next-level is a target rather than a record, displayed at high heart rate to someone whose judgement is compromised by effort. It is the closest thing in the design to prescription, and the one surface where the app could plausibly contribute to an injury.

## 26. Accounts: friends see the grid, and are ranked on total level

Decided. A second user sees a friend's total level and skill grid, with leaderboards among friends ranked on total level.

What this retires. The absence of a leaderboard has been the standing defence in five places across both rounds: prayer at 136 XP a minute with only a sleep guard, flexibility on the same footing with no rate set, logged weights with no plausibility ceiling, body mass typed into a field, and the unpinned loot-to-Move-Points ratio. All five now sit beneath a ranked board.

The inversion worth knowing. After decision 16 the two cardio skills are the only inputs in the system that cannot be typed into a field, since they require a recorded workout with heart-rate data from a Watch on a wrist. The other thirteen are self-reported.

Accepted risk. Ranking on total level ranks thirteen self-reported skills plus prayer. An honest ten-minute prayer practice reaches level 66 in year one; an unattended daytime timer reaches 86 — a twenty-level lead on the ranked number, worth roughly two lifting skills of a year's real training.

Also true. The claim that accounts are a change to one resolver holds for data scoping only. Authentication, per-user Hevy credentials, webhook routing from Hevy's identifiers, push tokens per user, deletion paths and a privacy policy all sit outside it, and Section 10 says webhooks are registered by hand — so the second user costs an afternoon rather than a signup. Hevy's API also requires a Pro subscription, so the addressable population is Hevy's paying users rather than its users.

## Consistency findings across both rounds

One contradiction is now live and unresolved. Decision 8 set prayer at 136 XP per minute. Decision 17 dropped cardio to roughly 20 XP per MyZone point, which is 20 XP a minute walking, 60 running at zone three, and 80 doing hard intervals. Sitting still therefore pays 1.7 times what maximal-intensity interval training pays, per minute, in a fitness game. Neither decision is wrong on its own and together they are indefensible. The cheapest resolution is to bring prayer down to somewhere between 40 and 60 XP a minute, which is also where the round-one recommendation sat; the alternative is raising cardio, which reopens the calibration in decision 17.

Two decisions reinforce each other, unplanned. Cardio attributing to muscle groups (17) and damage reading lifting skills (18) mean an endurance athlete's legs now level and therefore now fight. Neither decision was made for that reason.

The ten-per-cent ceiling on new rolling bests remains unadopted and has now been implicated three times: it would rescue a user who mistypes a weight and never notices, protect the leaderboards introduced in decision 26, and close the last unguarded input in the lifting path. One line of code.

## New work created in round two

The cardio modality-to-muscle map. Recorded-workout gating on Health reads. Per-weapon lifting-skill damage tables. Hit points derived from lifting and body mass. A scroll container and the one-open-at-a-time rule. A curated 200-movement collection table with variant marks. Removal of coins throughout, fixed-point fractional Move Point pricing, and Move Point pricing on the death pile. The weekly decay digest. Correction notifications. The Watch live cardio surface. Accounts, authentication, per-user Hevy credentials, webhook routing, friend graphs and leaderboards.

## Still open

The prayer-against-cardio rate contradiction above. The endurance level at which Flee unlocks. The flexibility rate and its credited-minute curve. The exact bonus-weekend figure within the ≤ 2× ceiling. Whether the drop table's 1,250 XP quality cap already neutralises inflation on drops — checkable in the code, not in the document. Reforging, which survives decision 22 as a Move Point sink if it is wanted at all.

Not yet grilled: the eighteen species and five prayers in detail, the equipment catalogue's per-skill requirements, the world generator's biome affinities and floors, diaries and weigh-ins, the compendium's four reveal states, and onboarding's HealthKit consent sequence.
