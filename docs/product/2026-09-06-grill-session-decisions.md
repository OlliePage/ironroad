# Grill session — decisions taken

> Scope amendment, 28 September 2026: Ollie removed the aerobic-efficiency card,
> trend lines and accompanying VO2 max display. References below record the
> earlier proposal and are superseded by `ironroad-app-spec.md#headline-numbers`.

**Date:** 6 September 2026, three sessions · **Status:** decided by Ollie; binding · **Source:** `research/2026-09-06-grill-session-decisions.md`, Ollie's own record, reproduced verbatim below the rule; this copy is the one the spec, README, HANDOVER, product designs, contracts and pitch cite. Where they contradict it, this record wins until they are corrected. The companion art brief is `research/art/ironroad-art-brief.md`. The plan that makes the corrections, changes the tech tree and commissions the work is `docs/superpowers/plans/2026-09-06-grill-session-pivots.md`.

---

*6 September 2026. Thirty-seven decisions arising from three adversarial passes over the investor pitch and Appendix B. All nine of Appendix B's open items are closed, along with twenty-six further decisions forced by contradictions found in the document itself. Superseded passages are named at the end of each round so the spec, README and HANDOVER can be corrected in one pass.*

## Appendix B, closed

| Owner decision | Resolved by |
|---|---|
| Multiplier stacking: additive or multiplicative | 2 |
| Lamp stacking: three lamps or one merged lamp | 3 |
| Character style anchor | 11 |
| Where the sprite bake runs | 13 |
| Onboarding shape; where fitness level and aerobic efficiency live | 7, 14 |
| Authorise the Energy, outcomes and push deployment | 15 |
| Apple developer setup | 15 |
| A workout edited in Hevy after scoring | 4, 5 |
| Prayer calibration | 8, 29, 30 |

---

# Round one

## 1. The no-instruction rule is split in two

**Decided.** The single ban in Commitment 2 becomes two rules, and only one survives.

The **speech rule** stands and narrows in scope: no screen may name a training action — no exercise, no load, no rep count, no frequency, no session. Enforced by the banned-vocabulary scan, retargeted from muscle groups and modalities to exercises, loads, reps and schedules.

The **economy rule** is withdrawn. The app may shape training. The world may state requirements about itself — the causeway wants Haul 60, this boss is soft to blunt, the shorter fork wants endurance — and the user draws the inference. A requirement is a fact about the world; a prescription is a fact about your programme, and only the second is banned.

**Why.** The economy rule was already false. `P = 1 + 4 × (level/99)²` pays 1.65 at level 40 and 4.61 at level 94, so an identical set in your strongest skill was worth 2.8 times one in your weakest. The document rejected four features on a test its own core formula fails. Section 9 also concedes the app's effect on a real programme is a rounding error, so the purity bought nothing while costing the world any reason to exist.

**Unblocks.** The neglect bonus — now correctly understood as the correction that cancels `P`'s side effect rather than a favour — the comeback bonus, bonus weekends, the widget showing your five lowest, the collection log's empty slots, boss weaknesses by skill, and shortcuts that may name the skill rather than only the verb.

**Costs.** Section 10's safety answer must be rewritten: the refusal to coach is no longer what makes the product safe, the refusal to prescribe a specific lift is. Four rows leave Section 8.5's rejection table, replaced by one paragraph explaining why the position changed.

## 2. Session multipliers stack multiplicatively, uncapped

**Decided.** Fresh legs, comeback, muscle memory, bonus weekends and gear all multiply. No cap. Bonus weekends set at 1.5× and never above 2×.

**Why the 6.93× worst case is safe.** Comeback fires at seven idle days; strength atrophy has a twenty-one-day grace, so on day seven there is no lost ground for muscle memory to pay on. The two large terms cannot co-fire until past day twenty-two, by which point a four-a-week trainee has skipped a dozen sessions to buy back ground they already owned. Muscle memory is structurally unfarmable — it pays double only below a level once held, so it shortens a recovery and never produces a gain. The everyday stack is 1.73×.

**The one live combination.** Comeback against an announced bonus weekend reaches 3.3×, break-even for a three-a-week trainee who rests the preceding week. Shipped deliberately: the only exploit it creates is taking a rest week. At 3× weekends it reaches 6.6× and skipping becomes plainly profitable, which is why the ceiling binds.

## 3. Lamps never merge

**Decided.** Lamps apply one at a time; a batch-spend control applies several sequentially under one confirmation.

**Why.** At level 94 the next level costs 826,944 XP, so a Standard lamp is 41,347 and five come to 206,736 — exactly one Radiant. Merging makes the rarest lamp purchasable with commons. Sequential spending is also never worth less and is worth more across a level boundary, since the next level costs more once crossed. Merging is a downgrade dressed as a convenience, and an interlock, which Commitment 6 bans.

## 4. XP and levels are a projection of the raw ledger

**Decided.** The raw workout stream becomes the only authoritative state. XP, levels, peak levels, the atrophy decay log, the muscle-memory ledger, fitness level and the Move Point balance are all deterministic projections of it. Correct the source in Hevy and the projection replays; levels may roll back, with a notification.

**Supersedes** Commitment 5's promise that XP is appended once and never recomputed. The replacement promise: nothing is ever taken from training that actually happened.

**What replays:** everything derived from workouts.
**What never replays:** visited nodes, resolved fights, gathers, purchases, opened drops. The world has been played and cannot be unplayed.
**Unopened drops** are re-rolled at the corrected session size.
**Move Points** become a projection and may go negative, in which case the balance must be trained off before walking resumes.

**Why it matters more than it sounds.** A single mistyped weight was previously unrecoverable. Logging 300 kg instead of 100 sets `e1RM_best` to 350; genuine 100 kg sets then score `I = 0.286`, and `0.286^2.5` is 0.044 against the 0.679 they deserve — six per cent of their value. With the rolling best held 21 days, decayed 4 per cent a month and floored 15 per cent below peak at 297.5 kg, that exercise never recovers. Under a projection the correction simply replays.

**A correction is never local.** Fixing a session from three weeks ago changes the rolling best, which changes `I` for every set after it, which changes XP, the level, and `P` for every subsequent set. For a two-year account that is roughly 400 sessions and 10,000 sets — milliseconds of arithmetic, but a batch job rather than an edit.

**The Move Point exposure this closes.** Points scale linearly and without ceiling, so a session inflated tenfold banks ninety points, enough to walk the whole Lowlands and collect every node reward. Under the negative-balance rule the cheat works off about ten sessions of walking, more than the region was worth.

## 5. Every workout is stamped with its formula version

**Decided.** Each workout carries at ingest the version of the scoring formulas that scored it. Replay uses the recorded version, so changing a constant affects only sessions logged afterwards. Deliberate re-scoring of all history is permitted as a named, announced one-off when a formula proves wrong rather than merely improvable.

**Why now.** A now-or-never schema decision: without the column you cannot retroactively determine which formula scored a session logged in 2027. It also repairs the inversion projection creates — append-once protected history from the author, and projection removes that protection unless versions are recorded. Someone could otherwise lose four levels in September because a number was tuned on a Tuesday.

## 6. Lifting XP gains an absolute-strength term

**Decided.** `setXP = reps × 100 × I^2.5 × P × (e1RM / bodyMass)^0.5`

**Why.** Under the previous formula, getting stronger earned nothing, permanently. `I = weight / e1RM_best` and the rolling best rises with you, so a working set sits near `I = 0.65` whether you bench 75 kg or 150. Concretely: three sets of eight at 20 kg on a first session and three sets of eight at 150 kg both scored 2,400 XP and both landed at level 15.

**Calibration.** A lifter at twice bodyweight earns 2.6 times a beginner at a third of bodyweight for the same set. At exponent 1.0 the gap would be 6.7×, too much for a game people are meant to start.

**Consequences.** Body mass is required at ingest. As a side effect the term partly fixes the early game: a beginner at four-tenths of bodyweight carries a 0.63 factor, so a first session lands near level 12 rather than 17, and the factor climbs toward 1.0 as they get stronger.

## 7. Everyone starts at level 1, with a prologue and one backfilled session

> **Changed on 29 December 2026 (Ollie): "Level 1, nothing".** Only training from the day a player joins counts, from
> Apple Health or Hevy, so the one backfilled session below is gone. The first friend to join was at Endurance 11 within
> minutes and already fading. What they had been paid stays, and nobody's skills begin to fade sooner than a week after
> they join. Older lifts in Hevy still count towards records. The rule is `trainingCountsFrom` in `SQLiteAccountStore.swift`.

**Decided.** No full history import. The most recent Hevy workout is backfilled if within the last fourteen days, and a scripted prologue teaches the game on the day of install.

**Why the dead zone had to be filled.** Without backfill the app is empty on install until the next real session, which for a three-a-week trainee averages two and a half days — exactly where new-app churn is highest, and the design has removed every conventional way of filling it.

**Guard.** Prologue strings are covered by the vocabulary scan as strictly as any other surface. Teaching a game means telling someone what to do, and *do some calf raises* is the sentence a tutorial writes without thinking.

## 8. Prayer's rate and credited-minute curve

**Decided.** 136 XP per minute, honouring the spec's stated target of level 66 in year one from a ten-minute daily practice. The first 60 minutes each day count at full rate, the next 30 at half, and nothing beyond 90 — a ceiling of 75 credited minutes. Minutes overlapping a detected sleep interval are not credited at all, computed on device from data already read with consent.

**What it produced at the time.** Ten minutes a day reached level 66 in year one and 89 over a decade against a flat curve, making prayer among the faster skills in the game. Appendix B item 9 flagged that the spec's target and the 60 XP/min figure never reconciled; 136 is the rate that reconciles them.

**Why the ceiling and the sleep exclusion.** Without a ceiling the rate is unbounded in minutes; the 60/30/90 curve reflects genuine diminishing returns on a sitting practice while leaving even a long retreat almost untouched. The sleep-overlap exclusion is the one guard that costs nothing, since sleep is already read with consent and the comparison happens on device.

**Superseded in round three.** The rate survives, but decisions 29 and 30 add the full level multiplier and a steep decay, which changes both what 136 produces and what holding it requires.

## 9. Regions are tiered behind bosses, and the current region never runs dry

**Decided.** Each boss defeated opens the next terrain, with harder monsters and more complex ground costing more Move Points per leg. Bosses gate the next tier and nothing else. Where a player already stands keeps giving: encounters respawn, the pedlar rotates daily, gathers roll again on arrival.

**The problem this solves.** Move Point income rises fivefold across a career through `P` alone. Section 4's Monday session banks nine points at total level 96 where `P` is essentially 1; at level 70 across the board it pays 27, and at level 90 about 40.

**Accepted.** Points never expire and are uncapped, so a player arrives at each tier carrying the last one's surplus and clears the new region in one sitting. Daily rhythm comes from the merchant's rotation and from respawns rather than from movement.

**The wall that had to be softened.** Fights write no XP, so playing the game cannot make you better at the game. Every route past a boss ran through the gym, and a player who was injured or simply not strong enough would have met a wall with nothing behind it. The game now stops advancing rather than stopping.

## 10. Encounters are server-side objects, open until resolved

**Decided.** Issuing a fight seed opens an encounter. No other fight may begin while one is open, and re-entering resumes the identical seed and board. An open encounter closes by a win, a death or a Flee.

**Why.** Nothing previously stopped a player force-quitting a losing fight and never submitting a play list, which made death entirely optional. Under this rule a crash costs nothing and quitting deliberately achieves nothing.

### 10a. Flee is an endurance gamble

**Decided.** Flee unlocks at a threshold endurance level and its odds improve with endurance, measured against what you are running from. Each species carries a pursuit rating — roughly 20, 45 and 70 across the three tiers:

```
P(escape) = clamp(0.15, 0.90, 0.5 + (endurance − pursuit) × 0.01)
```

At endurance 40 that is 70 per cent against a tier-one bandit and 20 per cent against a tier-three boss; at endurance 90 it caps at 90 against the bandit and returns to 70 against the boss. The 0.15 floor keeps fleeing a boss a genuine gamble.

**On failure** the monster takes a free uncontested turn and the fight resumes. If that attack kills you it becomes a death; if not, you are still in the fight with less left. Each attempt costs Stamina, so repeated attempts are self-limiting.

**Endurance rather than conditioning,** because a chase is sustained rather than explosive, and conditioning already feeds Stamina — this gives the two cardio skills distinct jobs.

> **Ollie, 28 September 2026:** unlock at Endurance 50; each attempt costs 5 Stamina (revised from 10 later the same day, so a character with Endurance 50 and Conditioning 1 can afford an attempt). Closes the "endurance level at which Flee unlocks" item on the still-open list below. (Implemented in `fi-flee`: `CombatRules.v4.fleeUnlockEnduranceLevel` and `fleeStaminaCost`.)

## 11. Character style: painterly, over 3D-authored geometry

**Decided.** The body is generated geometry driven by shape keys; style is applied through material and post rather than drawn.

**Why painted pixel was never available.** Five continuous growth axes quantised to five steps each gives 3,125 distinct bodies; at eight frames a clip across seventeen clips that is over 400,000 frames for the naked figure before a single garment.

**Why not realistic.** Highest artist-day cost against an estimate Section 10 already calls the largest line in the plan, maximum uncanny-valley risk at sprite resolution, and it turns a depiction of a body into something nearer a photograph of one. Painterly is also where the requirement that armour transmit at least 0.35 of the growth beneath it becomes a shader problem rather than a redraw of every plate at every mass.

## 12. The body follows current level on all five axes

**Decided.** Unchanged from the character contract. A visual that can only ratchet upward stops carrying information.

**Scale, corrected.** The twelve-level atrophy floor bounds the fall: a chest peaking at 90 drops only to 78, about thirteen per cent of the growth range. The visible consequence of a long layoff is imbalance between maintained and neglected regions, not a figure deflating back to a mannequin.

## 13. Render live 3D on the phone; keep the bake for stills

**Decided.** RealityKit renders the character in the app. The bake pipeline is retained for still frames — widget, complication, notifications, share cards. The device floor is a current-generation iPhone; the app is not designed down to old hardware.

**Why.** A baked atlas is stored appearance state, which the character contract forbids in spirit. The journey-view-as-home proposal needs a free camera. The world's hourly weather and light rigs apply to a live character for nothing. The art cost is identical either way, since geometry and garments are needed for both paths.

## 14. Headline numbers

> **Superseded 4 October 2026 (Ollie):** Power level now leads every headline surface: the phone Home, the Watch Home, the iPhone Skills widget and the Power complication. Total level sits beneath it on the Watch Home and the widget, and leads both Skills tabs; the phone Home shows no Total. The Watch's "Skill" complication can show Total level, the lowest skill or any skill. See `ironroad-app-spec.md`, "Headline placement".

**Decided.** Total level leads Home and the widget, and only ever rises. Fitness level appears on the character and fight screens. Aerobic efficiency lives inside the endurance skill detail and nowhere else — a noisy trend on a home screen is a streak wearing a graph.

## 15. Ship order: architecture first, one deploy

**Decided.** Apple developer setup starts immediately and independently, because it is administrative, has external lead time and is not a deploy. Then merge the avatar and fights branches and put the Python suites under the local gate. Then land the replay architecture, formula versioning, the new `setXP` and the prayer curve. Then deploy once, and prove one closed-app workout arriving as a push on a real iPhone and Watch.

## What round one made false

| Passage | Status |
|---|---|
| Commitment 2 — "never pays differently for different training" | Split; economy half withdrawn (1) |
| Commitment 5 — "XP is appended once and never recomputed" | False; XP is a projection (4) |
| §8.5 — route affinity, cardio Move Point bonus, hard skill gates, boss weaknesses naming a skill | Rejections reversed (1) |
| §10 — "that refusal is what makes the game safe" | Rewrite: the refusal is to prescribe a specific lift (1) |
| Appendix A — `setXP` | Gains `× (e1RM / bodyMass)^0.5` (6) |
| §5.4 — "movement is the only sink" | True; leg costs now vary by region tier (9) |
| §0 — "one 256 MB machine" as a design constraint | Server-side only; the phone targets current hardware (13) |

---

# Round two

## 16. Cardio reads recorded workouts only

**Decided.** Only heart-rate minutes inside a workout recorded in Health count. The kilocalorie path is the fallback for sessions arriving without heart-rate data, not a second scoring method.

**Why the `max` is not a choice.** `max(MEP × 60, 480 × kcal / bodyMass)` requires `kcal > bodyMass × MEP / 8` for the kilocalorie path to win — for an 80 kg person at zone one, over 600 kilocalories in an hour at a heart rate of 100. It never fires when heart rate is present. Section 4's own hike confirms it: about 300 MyZone points and the quoted 18,000 XP, against 8,400 on the kilocalorie path.

**What ambient reading would have cost.** Four hours a day of ordinary life above 50 per cent of maximum heart rate is 240 points, 14,400 XP a day, 5.3 million a year, and endurance level 89 for existing.

**Amended (v6, stage 5, applied 28 September 2026).** Recorded activities from Hevy or Health both count now, still never ambient samples: Health summaries (type, times, distance, active duration, power, method, source ID) may reach the server, raw heart-rate samples never do. See `docs/product/2026-09-22-activity-scoring-amendment.md`.

**Amended (27 December 2026).** Ollie said yes to the server also keeping how far a run Ironroad recorded had gone at every ten seconds of active time, so that it can be raced later. It says how far and when. No place, height or heart rate is sent, and the route refuses a body with anything else in it. See `docs/superpowers/plans/2026-12-27-train-06-record-a-run.md`.

## 17. Cardio attributes to muscle groups; the rate drops

**Decided.** Running feeds endurance at 100 per cent and conditioning, calves, quads and hamstrings at 33; cycling feeds quads and glutes; swimming feeds back, shoulders and core; rowing feeds back, hamstrings and core. Replaces the ascent token. *(Rate subsequently revised — see decision 28.)*

**Why.** At the old rate an hour's gentle walk paid endurance 3,600 while a heavy leg session paid each of five muscles 1,840. More importantly, a distance runner's calves, quads and hamstrings earned nothing at all, in a product whose home screen is fifteen muscle tiles.

**Amended (v6, stage 5, applied 28 September 2026).** The map applies to the activity whatever its source, Hevy or Health; running's 33 per cent to the other cardio skill follows the new Conditioning/Endurance split by activity and length (see decision 39's amendment). See `docs/product/2026-09-22-activity-scoring-amendment.md`.

**Amended (version 10, 29 December 2026).** A new row shares the same muscle XP by weight: quads 30 per cent, back 25, glutes 20, hamstrings 10, and biceps, core and calves 5 each. See `docs/research/2026-12-29-rowing-muscles.md`.

**Note against §5.1.** The claim of no hand-maintained mapping needs qualifying: lifting attribution stays automatic from Hevy's data; the cardio modality map is authored, though at perhaps ten modalities it is small enough to maintain.

## 18. Damage comes from the weapon's named lifting skills

**Decided.** A maul reads back and shoulders, a bow back and forearms, a blade forearms and triceps, a shield core. Damage from lifting, Stamina from cardio, Chi from prayer.

**Why.** Nothing said where damage came from, so the eleven lifting skills entered combat only through fitness level's 50 per cent term — halved by its own `min(lifting)` component. For a lifter with a mean of 57 and calves at 25, lifting contributed 0.36 × mean against cardio's 0.4 × mean. A runner walked into fights with about forty per cent more health than a serious lifter, and the lifter was compensated with nothing.

## 19. Hit points come from lifting and body mass

**Decided.** Muscle absorbs damage. Cardio owns Stamina and Flee. Fitness level becomes a derived headline that no mechanic depends on — which is what combat level is in Old School RuneScape.

**A pleasant accident.** Body mass is now an input to both `setXP` and hit points in opposite directions, so understating it raises XP and lowers health. Neither can be optimised alone.

## 20. Clue scrolls never expire

**Decided.** No clock. One scroll open at a time, no new scroll dropping while one is live, and scrolls live in their own container rather than the 28-slot bag.

**Why the seven-day expiry had to go.** A scroll drops at ten per cent a session, so four sessions a week is about twenty-one a year. At roughly fifteen per cent perishing, a calendar expiry manufactures three small failures a year during exactly the weeks Section 4 promises silence. The rejection table kills consecutive-day streaks as anti-rest-day mechanics, and then ran the quest system on a calendar.

## 21. The collection log is a curated movement table

**Decided.** Roughly 200 canonical movements, authored. Bench press is one slot however performed, with barbell, dumbbell, machine and Smith as marks inside it. Custom exercises still feed attribution but sit outside the log.

**Why.** *(Assumption: Hevy ships several hundred built-in templates and permits unlimited user-created ones.)* The empty slots only make their point if they are ones a person could plausibly fill. Against forty hamstring entries of which most are duplicates, emptiness reads as noise. Tier depths are correct and unchanged: a hundred sessions is about a year of benching twice a week.

## 22. Coins are deleted; everything is priced in Move Points

**Decided.** One currency. Junk loot sells for fractional Move Points scaled by rarity — session drops, gathered items and fight spoils alike. The death pile is priced in Move Points. Buying still costs four times selling.

**Why coins had to go.** Coins had supply and no demand. Death cost none, consumables dropped free from gathers, and the merchant ran out of things worth buying.

**Why it is not perpetual motion.** Four sessions a week is 28 drop entries; at a quarter point for half of them that is 3.5 Move Points a week against 108 from training mid-career, about three per cent. On the world side, eight legs a day past two gathers yields around 3.5 points a week for 56 legs spent — net negative by two orders of magnitude.

**Engineering.** Fractions must be fixed-point integers, never floating point, or the byte-for-byte agreement between the Python and Swift implementations breaks the first time a rounding differs.

**Accepted risk.** No invariant test pins the ratio of loot-derived to training-derived Move Points.

## 23. Decay warnings become one weekly digest

**Decided.** At most one push a week during a layoff, counting rather than naming. Tile markers and the inbox carry the detail.

**Why.** One warning per skill per week across fifteen skills reaches fifteen pushes a week. Cardio grace lapses at seven days and strength at twenty-one, so the barrage begins in week two and peaks around weeks four to six.

## 24. Corrections are a second kind of notification

**Decided.** One push per correction event rather than one per affected skill, naming the cause — *you changed Monday's bench press; chest is 58* — so it reads as the user's own edit. The stone banner shows the largest level-up and counts the rest, since a run now levels five skills at once.

## 25. The Watch shows live cardio XP

**Decided.** During a Watch-recorded cardio workout the Watch displays XP accrued and the distance to the next level. The Live Activities rejection was reasoned from lifting, where the webhook fires only at the end; cardio has a start event and live heart-rate data.

**Guards.** The live figure is provisional and the finalised score is the authority; a level-up banner never fires from the preview. No haptics, no audio, and the figure updates on wrist-raise rather than ticking continuously.

**Superseded on the Watch, 28 December 2026:** three taps on the wrist (the end of a rest, a record, and going past the ghost) and a badge that counts live replace "no haptics" and "updates on wrist-raise". No sound, and no level-up from a live figure, both stand.

**Accepted risk.** Distance-to-next-level is a target rather than a record, displayed at high heart rate.

## 26. Accounts: friends see the grid, and are ranked on total level

**Decided.** A second user sees a friend's total level and skill grid, with leaderboards among friends ranked on total level.

**Also true.** The claim that accounts are a change to one resolver holds for data scoping only. Authentication, per-user Hevy credentials, webhook routing, push tokens, deletion paths and a privacy policy sit outside it, and webhooks are registered by hand — so the second user costs an afternoon rather than a signup. Hevy's API requires a Pro subscription, so the addressable population is Hevy's paying users rather than its users.

## What round two made false

| Passage | Status |
|---|---|
| §5.7 — "one immutable outcome per workout" | False; corrections are a second kind of notification (24) |
| Appendix A — `Cardio = max(MEP × 60, 480 × kcal / bodyMass)` | The kcal path is a fallback for missing heart rate, not an alternative method (16) |
| §5.1 — "No hand-maintained mapping" | True for lifting; the cardio modality map is authored (17) |
| §4 — "a legs bonus of 2 per cent per 100 m of ascent" | Replaced by full cardio attribution (17) |
| §5.5 — "Hit points come from your fitness level" | From lifting skills and body mass; fitness level drives nothing (19) |
| §5.3 — clue scrolls with a seven-day expiry | No expiry; one open at a time, own container (20) |
| §5.3 — "Hevy's exercise library is the item table" | A curated table of ~200 canonical movements (21) |
| §5.4 — "Coins come only from selling loot; buying costs four times selling" | Coins deleted; Move Points throughout, spread retained (22) |
| §4 — decay warning "at most one per skill per week" | One weekly digest, counting rather than naming (23) |
| §8.5 — "Live Activities and active-workout tracking" rejected | Reversed for cardio, which does have a start event (25) |
| §0 — "No accounts, no sharing" | Friends see the grid; leaderboards on total level (26) |

---

# Round three

## A correction to round one

My round-one time-to-level table modelled a **specialist** — two or three sessions a week on a single skill — and presented it as the general arc. Nobody trains eleven muscle groups that way. Recomputed for a five-day-a-week lifter hitting each muscle about 1.4 times a week, the original configuration reached level 80 in 5.1 years, 90 in 11.4 and 99 in 23.8. Round one understated the real timeline by roughly a factor of five, and decision 27 exists because of it.

## 27. The earn rate is recalibrated to a five-year max

**Decided.** The lifting base constant rises 2.5×, and `P` becomes `1 + 9 × (level/99)²` — a maximum multiplier of ten rather than five.

> **September 9 amendment:** Ollie accepted the current formula and deferred
> pacing calibration. The timing examples below remain historical estimates,
> not workout-slice release targets. The [decision and actual fixture outputs](../operations/2026-09-09-xp-calibration-deferred.md)
> preserve the earlier mismatch without changing formulas or claiming calibration.

**What it produces** for a five-day lifter: level 80 at 1.1 years, 90 at 2.5, 95 at 3.6, 99 at 5.0. A specialist training one muscle three times a week reaches 99 in 2.3 years. A first-ever session moves from level 13 to 20, pulled back to about 17 by the beginner's bodyweight factor.

**Why.** Someone training hard and consistently is in the top few per cent of the population inside five years, and a game whose curve says twenty-four should not claim to be a readout of that body. RuneScape is a grind and people still max in about five.

**Maxing is not an ending here**, which is what makes it safe. Atrophy means a maxed grid must be held, the character follows current level, and the world keeps generating.

**Knock-on.** Move Points are one per thousand base XP, so income rises 2.5× uniformly and its career span widens from 5× to 10×. Lamps were checked and still behave: at level 94 the `grade × nextLevelCost` term gives 41,347 against the session term's 4,315.

## 28. Cardio rises to 50 XP per MyZone point and is pinned by a test

**Decided.** Cardio moves to 50 XP per point, remains flat with no level multiplier, and a test asserts the cardio and lifting arcs stay within a stated tolerance.

> **September 15 amendment:** superseded for cardio from scoring version 4 by
> decision 39, which gives endurance and conditioning the level multiplier at
> 35 a point and retires the arc pin. Versions 2 and 3 keep this rule.

**Why.** `P` appears only inside `setXP`. With lifting accelerating tenfold, a flat cardio rate would fall behind by a factor of twenty-five across a career. At 50 XP a point a runner doing five hours a week at zone three reaches 80 in 0.85 years, 90 in 2.3, 95 in 3.7 and 99 in 5.6, against the lifter's 1.1, 2.5, 3.6 and 5.0. Two unrelated mechanisms tracing the same arc is a coincidence, not a design, which is why it needs a test around it.

## 29. Prayer and flexibility get the full level multiplier; prayer stays at 136

**Decided.** Both minute-denominated skills take `P = 1 + 9 × (level/99)²`. Prayer's rate remains 136 XP per minute.

**Why the multiplier was needed.** Flat, a twenty-minute daily practice reached 99 in 13.2 years and a ten-minute one in 26.3, against lifting's 5.0. Both skills would have become a permanent tail and total level 1,485 arithmetically closed.

**What the combination produces.** Ten minutes a day reaches level 83 in year one and 99 in 3.3 years, making prayer the fastest skill in the game. Decision 30 is what balances it.

## 30. Prayer and flexibility decay steeply

**Decided.** Grace 7 days, half-life 21 days, floor 30 levels below peak — against strength's 21-day grace, four-week half-life and twelve-level floor.

**What it costs** someone holding prayer 99 who stops: nothing after a week, 96 after a fortnight, 91 after a month, 76 after three months, the floor at 69 after six. Strength loses 2 levels in a month, 9 in three and 11 in six, so prayer decays about two and a half times faster in level terms.

**Why this is the right lever.** A fast-earning skill that must be held daily is honest — the level then means *I meditate*, present tense. It gives the losable prayer halo something real to track, and muscle memory makes the return quick, so the shape is easy come, easy go, easy back. Balancing through decay rather than rate keeps a genuine practice properly rewarded while making a lapsed one visible.

## 31. The five prayers change kind and timing, never magnitude

**Decided.** **Stone Skin** negates the telegraphed heavy move. **Iron Grip** makes your next attack read your highest lifting skill instead of the two the weapon names. **Second Wind** turns Chi into hit points. **Quickening** takes the turn order. The fifth is a **converter** trading Stamina for Chi in both directions, so a runner can power prayers and a meditator can afford actions.

**Why.** The thesis is that the body you built decides the outcome. If a prayer multiplies damage, two people with identical bodies get different results because one is better at card games, and the gym stops being the controller. That is why *play chooses, it never multiplies* is a good rule here where it would be strange in Slay the Spire. The converter also makes the three combat resources interact and rewards hybrid training.

## 32. The equipment catalogue expands; reforging is cut

**Decided.** A full tier ladder on the five heavy slots — torso, legs, head, hands, feet — and a smaller set of distinctive pieces on the six light ones. Roughly 60 to 70 items, authored one tier per region. Reforging is removed.

**Why thirty-nine were not enough.** Seven drop entries a session at four sessions a week is 28 rolls, so the catalogue is seen inside a year against a five-year game. Decision 27 also retired the equip requirements: calibrated when level 80 took 5.1 years, they now arrive at 1.1, so *back 60* is met inside eight months.

**The constraint is art.** *(Assumption: decomposing an estimate I cannot see.)* If twenty to thirty artist days covers the body plus thirty-nine garments and garments are about 60 per cent of that, each item costs roughly four-tenths of a day. A full ladder across all eleven slots is about a hundred pieces and 38 days; the heavy-slot ladder lands near 25. The 0.35 growth-transmission requirement only bites on slots covering muscle, which is why rings and amulets are nearly free.

**Reforging** was the coin sink; coins were deleted in decision 22 and catalogue depth replaces reforged depth. It has no job left.

## 33. The world generator reads a rolling 90-day window

**Decided.** `generate(seed, levels[15])` becomes a function of the last ninety days of XP by skill rather than lifetime totals.

**Why.** At max every player's vector is fifteen nines, so every maxed world would be identical — and decision 27 brings that from never to year five. A rolling window always has shape, because nobody trains everything equally in a quarter. A maxed lifter who spends a winter swimming watches a coast arrive. The world becomes a living readout rather than a monument.

## 34. The world may explain itself retrospectively, never prospectively

**Decided.** A biome simply appears the first time; afterwards the compendium may say what it follows.

**Why.** Friend visibility means a group will reverse-engineer the affinities regardless, and an app that stays coy while a group chat explains it looks evasive rather than mysterious. The affinity floors make this safe: every biome is reachable from every vector, so knowing the mapping shifts a tendency and gates nothing.

## 35. Body mass enters as a 7-day rolling average

**Decided.** A seven-day rolling average, falling back to the last known figure when no weigh-in has occurred.

**Why.** Body mass swings one to two kilos across a day — about 2.5 per cent on 80 kg, halved by the square root to roughly 1.25 per cent of XP. Raw, the same session scores differently depending on whether you weighed yourself before or after breakfast, and because decision 4 makes XP a projection, every weigh-in re-scores the sessions since the last one. Seven days kills the noise and bounds any replay to a week.

**Struck by the owner.** Section 8.5's rejection row *"Body mass in XP — rewards cutting"* and Section 8.2's *"weigh-ins that reward the act of measuring and never the number"* are withdrawn as premises. A 2.7 per cent XP effect is not a plausible driver of behaviour, and the pitch should not carry a rejection its own formula contradicts.

## 36. Fights use shunt-forward motion; creatures are two drawings each

**Amended 2026-09-08:** Ollie adopted intent-only. The numeric-telegraph
paragraph below is historical, superseded by
`docs/product/2026-09-08-intent-only-combat.md`: pose + attack-kind icon,
learned name, no predicted damage; actual splats after resolution and genuine
Max Hit in the bestiary. Creature asset scope and shunt-forward presentation
remain; the current visual standard defines accessible static alternatives.

**Decided.** Creatures do not have attack animations. They translate forward and back to strike, jolt backward when hit, and fade rather than playing a death animation — the Slay the Spire and Pokémon convention. Each creature needs an idle drawing and a wound-up drawing, and nothing else.

**Why, in cost terms.** Fully animating eighteen species and nine bosses means idle, wind-up, attack, hit reaction and death for each: 135 clips. Two drawings each is 54 assets, and they double as the BG3-style bestiary cards Section 8.3 already proposes, so the art has two jobs.

**The telegraph is stated three ways at once:** the wound-up pose, a small intent icon naming the kind of move, and the exact damage number. Complete information is required rather than generous, because if a telegraph can be missed then noticing becomes a skill and outcomes turn on attention rather than on the body — which would break *play chooses, it never multiplies*. Levels set the amounts anyway, so the player could compute the number; stating it removes arithmetic rather than removing danger.

**Reduce Motion** turns the translation into a scale pulse and keeps the pose swap, at no additional cost.

## 37. The character has two rendering treatments

**Decided.** The same geometry is rendered two ways. In the **open world**: perspective follow-camera, hourly dynamic light, weather, cloth simulation on the cape, idle fidgets — a figure in a place. In a **fight**: orthographic camera, flat key light, heavy painterly pass with thicker outline, flattened shading and specular killed — an illustrated card. Creatures are hand-drawn over rough 3D blockouts so that perspective, proportion and line weight match the flat-rendered character exactly.

**Why the fight character is rendered rather than drawn.** Appearance is a pure function of fifteen levels and eleven worn items across five continuous axes, which is why it had to be generated geometry in the first place. A genuinely drawn fight character either shows a generic figure — breaking the product's promise at the exact moment the player is using the body they built — or requires the 3,125-plus drawings that decision 11 ruled out.

**A bonus.** The contract requires armour to transmit at least 0.35 of the growth beneath it. Under a flat orthographic camera with a strong outline, silhouette carries almost all the information, so flattening is likely to make growth *more* legible than a perspective camera with soft light rather than less.

**Cost.** One rough blockout per creature, an hour or two each, on top of the two drawings.

## 38. Cardio bands measure heart-rate reserve; the points table rises to the top

**Decided (Ollie, 2026-09-15).** The five cardio bands are placed on heart-rate reserve, `(rate − resting) ÷ (maximum − resting)`, the scale Fitness measures its zones on, with Fitness's boundaries for bands two to five (60, 70, 80 and 90 per cent) and a floor at 30 per cent below which a minute earns nothing. Points a minute are 2, 3, 4, 5 and 6 through the five bands: MyZone's own points, read off at the heart rates each reserve band covers, then made to rise through the top two bands. The rate and the multiplier were then settled the same day by decision 39 (35 a point, with `P`). Scoring version 4 carries both changes; awards already recorded stand. The resting rate is Health's fortnight median; a hand-set figure comes first, an assumed 60 is the fallback when Health has none, and the figure used is written beside every award.

**Why.** MyZone's bands and Fitness's zones are not the same scale. The same 136 bpm against a maximum of 190 is 72 per cent of maximum and, from a resting rate of 50, 61 per cent of reserve; every heart rate below the maximum reads lower on reserve. Moving to reserve with MyZone's own 1-2-3-4-4 table would have paid every session less, the opposite of what the change was for. Reading MyZone's points off at the heart rates each reserve band covers keeps the moderate efforts where decision 28 put them, so a steady run still pays three points a minute and the runner's arc that decision pinned is unchanged, while the two hardest bands pay a quarter and a half more, which is what Ollie asked for. A gentle walk in band one pays two points rather than one because Fitness's zone one is wide; recorded here as the known cost rather than hidden.

**How MyZone does it, for the record.** Five bands at 50, 60, 70, 80 and 90 per cent of maximum heart rate paying 1, 2, 3, 4 and 4 points a minute (red pays no more than yellow, by design); a whole minute in a band before it pays, the minute coloured by its average; a starting maximum from 211 − 0.64 × age, raised by up to 10 bpm each time the wearer exceeds it three times for a minute or more. Fitness: five zones on heart-rate reserve at 60, 70, 80 and 90 per cent, zone one everything below, resting rate from Health, maximum estimated from age and refreshed monthly. Ironroad keeps its own sustained in-workout maximum (pr-cardio-maximum-heart-rate) and pays fractional minutes.

**Settled the same day.** The table's tilt towards volume is intended. Per minute, hard intervals pay about half again what a steady run does (band five's 6 against band two's 3, less heart-rate lag and recoveries), and per week the runner wins because nobody does five hours of intervals; three interval sessions a week take Conditioning to 99 in about 5.2 years, five steady hours a week take Endurance there in 1.6. Ollie's ruling: Endurance is the volume skill, Conditioning the intensity skill, and a runner who puts in more hours reaches 99 sooner. No steeper top and no duration taper.

**Settled by decision 39.** Band one stays at two points, the conditioning split at band two, and the rate and multiplier are as decision 39 states. The arithmetic that framed the choice follows, kept for the record.

**The question as it stood.** Whether band one should pay one point rather than two; whether the conditioning split sits at band two (the nearest boundary to the old 70 per cent of maximum) or at Fitness's zone three; and the larger question of the rate and the level multiplier. Cardio is flat while every other skill takes `P` (decisions 27 and 29), so the same ride is worth 1.7 working sets to a level-1 lifter and a sixth of one at 99; decision 28 matched the five-year arcs, not the sessions. The three ways out, with a hard working set modelled as five reps at 85 per cent of a 100 kg bench at 80 kg: raise the flat rate (57 a point equalises 45 hard minutes with one exercise's five sets at lifting level 40, and drifts again as levels rise); give cardio `P` at its own level and keep decision 28's arc (6.4 a point, a ten-minute ride worth 219 XP at level 10); or give cardio `P` at its own level at 23 a point, session parity at equal levels (45 hard minutes equal one exercise's five sets at any level, a five-hours-a-week runner reaches 99 in 1.6 years against a muscle's 4.9). The third is recommended; it supersedes decision 28's arc pin and its test.

## 39. Cardio takes the level multiplier at 35 a point

**Decided (Ollie, 2026-09-15).** From scoring version 4, endurance and conditioning take `P = 1 + 9 × (level/99)²` at the skill's own level, as every other skill does (decisions 27 and 29), and the rate falls from 50 to 35 XP a point. Band one stays at two points and the conditioning split at band two. Decision 28's arc pin is retired.

**Why.** With lifting under `P` and cardio flat, the same ten hard minutes were worth 1.7 working sets to a level-1 lifter and a sixth of one at 99, and no flat rate can hold that ratio: raising it fixes the feel at one level and drifts again. Under the same multiplier the ratio is fixed. At 35 a point, ten hard minutes are worth about 1.2 of a working set (five reps at 85 per cent of a 100 kg bench by an 80 kg lifter) at any pair of equal levels, and a hard cardio minute pays about half a gym minute for one muscle before the multiplier, the gym minute spreading its XP over several muscles and the cardio minute putting all of it into one skill.

**What it produces.** Skill names follow the split, which under v4 sits at band two: a steady session whose median is at band two or above credits Conditioning, and Endurance is fed by band-one sessions and by every walk and hike whatever its heart rate. So five hours a week at band two reach Conditioning 99 in about a year; three interval sessions a week reach Conditioning 99 in 3.4 years; two ten-minute rides a week in 14.5 years, against 80 years under the flat rule; five hours a week of band-one walking or hiking reach Endurance 99 in about 1.6 years; a muscle trained twice a week reaches 99 in 4.9. The "1.2 of a working set" figure is for the 14 September ride as Fitness banded it, 31.6 points over 10.1 minutes, about 3.1 points a minute; a steadier or harder ten minutes lands nearby but not on it. These are arithmetic from the constants, not runs of the career simulator, which models v2 only until `pr-xp-pacing-calibration` extends it. Volume out-levelling lifting is intended (decision 38's ruling). The cost sits at the start: the 14 September ride pays 1,062 base XP against the flat rule's 1,580 until Conditioning passes about level 22, the same start every new muscle gets. Ollie's own words: it is fine for XP to mean you have used the app for a long time; that is how RuneScape works too.

**Mechanics.** The phone still submits base XP; the server's `WorkoutScoring.grade` applies `P` to a derived award for every skill the stamped version lists, so the change is two skills added to v4's list and one rate constant. Prayer's and flexibility's rows are untouched. The offline calibration runner (`pr-xp-pacing-calibration`) should report the cardio-parity ratio and the years-to-99 figures above under v4 to confirm them; the flat rule, and `P` at 23 or 50 a point, are the alternatives it measures against.

**Amended (v6, stage 5, applied 28 September 2026).** Unchanged in rate: a reference minute (measured performance's fixed unit, `qa/calibration/activity-scoring/report.md`) is priced at 35 a point on the activity's own published intensity, so ten reference minutes are 1.5 working sets rowing or swimming, 2.2 running, 0.7 walking (working set 946.6 base XP by the lifting formula). The Conditioning/Endurance split moves from the heart-rate band to the activity and its length: 10 active minutes or less, intervals and stop-start sports credit Conditioning; longer continuous efforts credit Endurance; walks and hikes stay Endurance regardless. See `docs/product/2026-09-22-activity-scoring-amendment.md`.

## 40. Gear is the engine across the late gaps; pacing is counted in workouts

**Decided (Ollie, 2026-09-15),** answering the questions the E0 calibration
left for the equipment contracts (E1, `it-progression-contracts`), in his own
order:

1. **Gear's role.** Gear is the engine that lets a player bridge the long gaps
   in the late curve, where the experience to the next level would otherwise
   take months to span. It is not a small bonus on top.
2. **Grades.** There are grades of gear for early-, mid-, late- and end-game
   content. The strongest gear is unlocked late; what drops early is never
   best in slot. End-game gear may be strong enough that a hardcore trainee,
   five to seven solid hour-plus workouts a week, could reach 99 in about a
   year; read in the unit that matters, that is roughly 260 to 365 hard
   workouts' worth of effort under end-game gear, not a calendar promise.
3. **The unit is the workout, not the calendar.** A first wearable item, even
   a cosmetic or a minor upgrade, arrives within the first few workouts; strong
   gear takes many. Every logged workout is a roll on the drop table, so
   someone training seven days a week rolls seven times as often as someone
   training once. Pacing, calibration and any promise about "when" are stated
   in workouts logged, never in days; time is a nonsensical unit because a lot
   or a little can be done in the same stretch of it.
4. **Wearing gear follows best-ever level.** Requirements are judged on the
   peak level a skill has held, so atrophy never strips equipment, and the
   gear helps the rebuild alongside muscle memory. `ItemCatalog.canEquip`
   currently reads current levels and must change.
5. **No fixed starting reward.** The calibration's "five to ten starting
   Kinetics" target is withdrawn. What a first workout banks depends on what
   was done in it, at the unchanged 4,000 eligible XP per Kinetic (decision in
   `pr-kinetics-conversion-contract`); asking for a fixed number is like asking
   how many calories a first run should burn without knowing whether it was
   an ultramarathon or a jog to the nearest lamp post.

**What it settles.** Of the eight rows in the amendment's table of decisions
calibration and contracts must resolve, this closes the current-versus-peak
row (peak), the starting-reward part of the first row (no target), and the
framing of tier requirements (grades, workout-counted). EP1's direction that
early workout XP is reduced so that acquired gear supplies career growth
stands unless Ollie says otherwise; gear as the late-gap engine is consistent
with it.

**No assumed cadence (Ollie, same day).** Calibration must not assume a
training schedule as if one user stood for fifty thousand; everyone trains
differently, and it is a play style, exactly as one RuneScape player is
tick-efficient while another kills monsters for fun in fashion gear. Results
are therefore reported against workouts logged and the effort in them (the
eligible XP a workout earned, the rolls it produced), never against weeks or
years, and any population figure states its spread across play styles rather
than a single schedule's median. The "about a year" above is illustrative for
the hardcore end of that spread, not a target the maths is tuned to.

**Still to select in E1, in workouts and effort.** The numeric strength of
each grade; how many workouts, on average and in spread, the first minor item
and the first mid-game item should take; and the loot basis rows the table
already lists.

**Selected for lifting (Ollie, 2026-12-22).** Option B of the
[measured gear options](../analysis/2026-12-22-gear-grade-options.md): levels and
gear share the climb. The same sets pay a quarter of today's XP, the automatic
bonus grows to ×5 at level 99 instead of ×10, and a full outfit gives ×1.5, ×2.5,
×4.5 or ×7 by grade. A hard trainee wears a first piece after about 6 workouts and
a first mid-game piece after about 12. The other skills still need their own check.

**On by default, nobody starts dressed (Ollie, same day).** "Building something and
switching it off is a sure way for it to be forgotten forever. You should build it
and turn it on." Existing players start with nothing on. The four outfits and the
calls made while turning it on, including how cardio pays leg, back and core skills,
are in the [gear engine note](../superpowers/specs/2026-12-22-gear-engine-design.md).

## What round three made false

| Passage | Status |
|---|---|
| Appendix A — `P = 1 + 4 × (skillLevel / 99)²` | Becomes `1 + 9 × (level / 99)²`, max 10 (27) |
| Appendix A — `setXP = reps × 100 × …` | Base constant rises 2.5× (27) |
| §5.1 — "a level at 94 falls from 2.4 years to 0.5" | Recalibrated; 99 in five years for a hard trainee (27) |
| Appendix A — cardio at 60 XP per point, later 20 | 50 XP per point, flat, pinned by a test (28) |
| Prayer and flexibility as flat, unmultiplied skills | Both take the full level multiplier (29) |
| §5.1 — atrophy "per-system grace and half-life" | Prayer and flexibility: 7-day grace, 21-day half-life, floor 30 below peak (30) |
| §5.5 — "five prayers as lit toggles that drain Chi" | Five named effects, none of which changes a number (31) |
| §5.5 — "thirty-nine catalogue items" | 60 to 70, laddered on heavy slots, phased one tier per region (32) |
| §5.5 — "per-skill equip requirements" | Met inside eight months under the new curve; no longer a meaningful gate (32) |
| §8.2 — "reforging as the shop's one service and the economy's coin sink" | Cut; no coins to sink and catalogue depth replaces it (32) |
| §5.4 — `generate(seed, levels[15]) → region` | Reads a rolling 90-day window, not lifetime totals (33) |
| Commitment 7 — "the app never explains why the coast appeared" | Retrospective explanation permitted; prospective still banned (34) |
| §8.2 — "weigh-ins that reward the act of measuring and never the number" | Withdrawn by the owner (35) |
| §8.5 — "Body mass in XP — rewards cutting" | Withdrawn by the owner (35) |

---

## Consistency findings across three rounds

**Resolved.** The round-two contradiction between prayer at 136 XP a minute and cardio at 20 is closed by decision 28. At 50 XP a point a gentle walk pays 50 a minute, a brisk hike 100, a steady run 150 and hard intervals 200, so prayer at 136 sits between a hike and a run.

**Two systems need re-tuning against decision 27.** Tiered terrain costs must span a 10× career range rather than 5×, on top of a uniform 2.5× rise in Move Point income. And the drop table's 1,250 XP quality cap is cleared by an even wider margin, strengthening the suspicion that it is saturated by every real session and therefore inert.

**Reinforcing, unplanned.** Cardio attributing to muscle groups (17) and damage reading lifting skills (18) mean an endurance athlete's legs now level and therefore now fight; decision 31's converter extends the same logic to prayer, so all four training domains have a route into combat.

**Withdrawn as a design frame.** Three rounds of recommendations were partly shaped by treating the user as a likely cheat, most heavily around prayer. The owner rejected that frame, correctly: every input is fakeable by typing a false set into Hevy, prayer is not special, and a single-player game with one user does not need adversarial design. Where a recommendation rested on that argument alone it is withdrawn; where it stands on its own merits, as decision 31 does, it has been rewritten to say so.

## New work created

**Round one.** Formula-version column and registry. Projection engine, replay job, rollback notifications. Move Point balance as a projection with negative balances. Unopened-drop re-rolling. Body mass at ingest. Region tiering and respawning encounters. The open-encounter object and the Flee roll with per-species pursuit ratings. The RealityKit render path. The scripted prologue. A narrowed vocabulary scan covering prologue strings.

**Round two.** The cardio modality-to-muscle map. Recorded-workout gating on Health reads. Per-weapon damage tables. Hit points from lifting and body mass. A scroll container and the one-open rule. A curated 200-movement collection table. Removal of coins, fixed-point fractional Move Point pricing, Move Point pricing on the death pile. The weekly decay digest. Correction notifications. The Watch live cardio surface. Accounts, authentication, per-user Hevy credentials, webhook routing, friend graphs and leaderboards.

**Round three.** Recalibrated base and multiplier across lifting, prayer and flexibility. Cardio rate change and the cardio-versus-lifting tolerance test. Per-system atrophy parameters for prayer and flexibility. Five prayer effects including the two-way Stamina-Chi converter. An expanded 60-to-70-piece equipment ladder, phased per region. Removal of reforging. A rolling 90-day window feeding the world generator. Retrospective biome explanations. A seven-day rolling body-mass average. A second shader treatment and orthographic fight camera on the existing geometry. Fifty-four creature drawings over twenty-seven 3D blockouts. Shunt-forward combat motion with intent icons and stated damage.

## Still open

The flexibility rate, which has never been set. The exact bonus-weekend figure within the ≤ 2× ceiling. Whether the drop table's 1,250 XP cap is inert — checkable in the code. Re-pricing tiered terrain against the new Move Point span.

(The endurance level at which Flee unlocks was closed 28 September 2026 — see decision 10a's amendment.)

**Accepted risks, carried forward:** no invariant test on loot-derived Move Points; distance-to-next-level shown on the wrist at high heart rate; friend leaderboards ranked on total level.

**Not yet grilled:** the eighteen species and nine bosses as *encounters* — their behaviour, tiering and difficulty curve, as distinct from their visual treatment, which decisions 36 and 37 settle — the diaries in seven domains, the compendium's four reveal states, onboarding's HealthKit consent sequence, and the Adventure Log.

**Companion document:** `ironroad-art-brief.md` — a self-contained brief for a game art agent, carrying the character contract, both rendering treatments, and two scenes to render: the fight screen and the open world.


### Decision 39 qualification — laptop continuation, 15 September

The earlier figures above remain the arithmetic used to discuss the decision.
`CardioV4ProgressionTests` now scores recorded-workout fixtures and folds each
award through `Projection.Accumulator` with the registered rules. All skills
start at zero XP; maximum/resting rates are 190/50, body mass 80 kg, samples
are five seconds apart, weeks repeat without absences, and no equipment,
lamps, grants or extra workouts contribute. A year is 365 days. These
schedules incur no decay under the existing grace periods.

| Schedule | Credited skill | Base XP per workout | Workouts to 99 | Years |
|---|---|---:|---:|---:|
| Five 60-minute rides/week at 140 bpm, days 0–4 (band 2) | Conditioning | 6,300 | 265 | 1.0083 |
| Five 60-minute walks/week at 120 bpm, days 0–4 (band 1) | Endurance | 4,200 | 396 | 1.5152 |
| Three 30-minute mixed rides/week, days 0/2/4: 20 minutes at 140, 4 at 168, 5 at 120, 1 at 80 bpm (90 points) | Conditioning | 3,150 | 528 | 3.3672 |
| Two 10-minute rides/week at 140 bpm, days 0/3, v4 | Conditioning | 1,050 | 1,580 | 15.1397 |
| The same two rides under historical v2 | Conditioning | 1,500 | 8,690 | 83.3178 |

The mixed ride is an explicit qualification fixture, not a recovered personal
workout or an assertion about every interval session. The 14.5/80-year
estimates depended on a different average points rate; the declared steady
profile above yields 15.14/83.32. This qualifies the implemented v4 progression
without changing any approved constants or relabelling E0's v2 experiment.


**15 October 2026 amendment — bonus weekends:** the earlier monthly/Friday-announced proposal is superseded. Six surprise weekends each year are shared globally, at least 28 days apart across years, Saturday 00:00–Monday 00:00 UTC. All training XP receives 1.5×; lamps are excluded. There is one optional start notification under Bonus events and no advance announcement. Production activation remains separately gated.

**22 December 2026 amendment — bonus weekends on:** Ollie switched them on for the release after December's, with the lifting outfits (`pr-bonus-weekends-on`). The rules above are unchanged. A weekend multiplies what a worn outfit pays and does not raise the odds of finding a piece.
