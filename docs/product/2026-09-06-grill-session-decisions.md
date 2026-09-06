# Grill session — decisions taken

**Date:** 6 September 2026 · **Status:** decided by Ollie; binding · **Origin:** an
adversarial walk through `docs/product/2026-09-06-ironroad-pitch.md` and its Appendix B.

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

## Still open

The endurance level at which Flee unlocks. The flexibility rate and its credited-minute curve. The exact bonus-weekend figure within the ≤ 2× ceiling. Whether the drop table's 1,250 XP quality cap already neutralises XP inflation on drops — checkable in the code, not in the document. Reforging as the coin sink. Accounts and per-user Hevy keys, which still need a product design that does not exist.

Not yet grilled: the fight system in detail, the collection log and clue scrolls, the notification outbox, the shop economy and the four-to-one buy-sell spread, the Watch's role beyond push, and the cardio calibration between the MyZone and kilocalorie paths.
