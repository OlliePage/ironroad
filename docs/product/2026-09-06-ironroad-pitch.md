# Ironroad

> Scope amendment, 28 September 2026: Ollie removed the aerobic-efficiency card,
> trend lines and accompanying VO2 max display. References below record the
> earlier proposal and are superseded by `ironroad-app-spec.md#headline-numbers`.

## The pitch, for a panel that intends to break it

*Prepared 6 September 2026 from the repository, its design documents, its build history and its working notes. Every number below is taken from a file in the repo or from a recorded test run, and the source is named in Appendix C. Anything marked **proposal** has not been decided by the owner and is offered to the panel to improve or reject.*

*In the repository this document is descriptive, not binding. `ironroad-app-spec.md` and the product documents under `docs/product/` win on mechanics; `docs/roadmap/tech-tree.json` is the truth on status. Appendix D maps every idea here onto that tree and names the ones no node covers.*

---

### In one breath

Ironroad is an iPhone and Apple Watch game whose only input is the training you already do. You finish a workout in your logging app; before you have left the gym your phone tells you Chest is now level 61. Fifteen skills on a RuneScape level curve. A character whose body is a pure function of those levels. A world generated from what you actually trained, so a swimmer's Ironroad does not look like a lifter's. And a game you play on rest days: loot, fights, pets, quests, a shop, a road to walk.

It never tells you what to train. It has no streaks. It has no sync button. Levels fall if you stop, and come back faster when you return, because that is what bodies do.

### The line we want the panel to leave with

Every gamified fitness product so far has had to invent something for you to do. Ironroad invents nothing. The gym is the game controller, and the game is the receipt.

---

## 0. What is true today, so the rest can be believed

Before the vision, the state. The panel should grill the vision against this.

| Fact | Detail |
|---|---|
| Age | First commit 1 September 2026. Six days old. |
| Volume | 342 commits on master, 22 pull requests, 415 Swift files, 111,817 lines of Swift, 38,423 lines of design and operations prose. |
| Tests | 1,775 Swift tests across 198 suites at the last recorded Linux run (5 September); 1,822 test declarations in the tree today. Plus 35 iPhone, 12 Watch and 7 UI tests, and 974 Python tests for the character, world and bake tooling on a branch. Test code is 0.77 of product code by line. |
| Production | Live on Fly.io in London, one 256 MB machine (the server; the app targets a current-generation iPhone), one 1 GB encrypted volume, SQLite. A real workout posted through the real webhook moved total level from 15 to 96. |
| Users | One. The owner. Friends are decided: a second user sees a friend's grid and is ranked on total level, which needs accounts and a TestFlight build; every table is already scoped by a user id. |
| Team | One founder directing a fleet of AI agents in defined roles, with a machine-enforced roadmap contract and a written record of every mistake that cost time. |

That last row is part of the pitch, not a footnote. Section 6 explains why.

---

## 1. The problem

Gamified fitness has been tried many times and it fails in the same three ways.

**It nags.** Streaks, reminders and guilt copy turn rest into failure. The design notes put it in one sentence: *"a streak mechanic is an anti-rest-day mechanic."* The people who train seriously rest deliberately, and an app that punishes that is deleted.

**It rewards what can be farmed.** Steps, minutes, check-ins, "log a workout" buttons. Anything a person can do without effort becomes the dominant source of points, and the game stops meaning anything. Step-count idle games have this problem built in.

**It goes flat.** A bar that creeps a pixel a week is not a reason to show up. Training is scale-free: a hard session at level 40 and a hard session at level 90 feel the same, so the curve has to be designed, not borrowed.

Meanwhile the people we are building for already produce the data. Lifters log every set in apps like Hevy. Runners and swimmers already wear a Watch. The record of the work exists in detail. Nothing turns it into something you would want to open on a Sunday.

---

## 2. What Ironroad is

**The loop.**

```
Hevy workout ──webhook──▶ server scores it ──▶ XP appended to 15 skills ──▶ push: "Chest 61"
                                    │
                                    ├─▶ Energy debited (recovery), restored by rest and sleep
                                    ├─▶ Move Points banked (1 per 1,000 base XP)
                                    ├─▶ loot rolled: lamps, potions, fragments, a pet, a clue scroll
                                    └─▶ the character's body, the world and the camp state re-derive

Rest day ──▶ walk the road ──▶ campfire, merchant, treasure, den ──▶ fight on a hand of cards
                                                                       └─▶ spoils to the bag, never XP
```

**The fifteen skills.** Eleven lifting skills, one per muscle group Hevy attributes (chest, back, shoulders, biceps, triceps, forearms, quads, hamstrings, glutes, calves, core). Two cardio skills from heart rate (endurance, conditioning). Flexibility from yoga and mobility minutes. Prayer from mindful minutes. Level 99 is 13,034,431 XP on the RuneScape formula. Max total level is 1,485.

**Three inputs, none of them a form.** Hevy's webhook for lifting, Apple Health for cardio, flexibility and mindfulness, and sleep from Apple Health if the user opts in. Raw Health data never leaves the phone; the phone computes XP and submits a finished figure.

**What you see.** A fifteen-tile skill grid with a level and a progress ring per tile. A skill detail that shows which exercises fed it, down to the set. An Adventure Log of every session with the XP split. A Home card with Energy as a golden boot and sleep as a moon. A world map with your character on a road. A bag, an equipment screen, a fight screen. A Watch app that runs independently of the phone.

**What you never see.** A message telling you what to train.

---

## 3. Seven commitments that make it different

These are settled in the repo and enforced by tests, not aspirations.

**1. Training is the only way to earn.** Fights never write XP. Sleep is not a skill. Gathering, buying, dying and resting never touch the ledger. The one place the ledger is written is the scoring transaction for a real session. This is what keeps every other system honest: you cannot grind the game to avoid the gym.

**2. No screen names a training action.** No exercise, load, rep count, frequency or session ever appears on a surface, enforced by a scan over every display string. The world may state requirements about itself, and the user draws the inference: a requirement is a fact about the world; a prescription is a fact about your programme, and only the second is banned. An earlier version banned the economy from paying differently for different training; it was withdrawn on 6 September because the core formula already failed it.

**3. Rest is designed in, not punished.** Energy is a 0 to 100 recovery resource, spent by workouts and restored by time and sleep. It never blocks a workout. There are no streaks. The first session back after a week pays double. And the in-app game is built for what the design calls *the rest-day player*: the person opening a fight is most often the one who trained yesterday, so a fight reads no session, no day and no Energy balance. Its inputs are the smoothed sum of months: levels, gear, prayer.

**4. Physiology, not vibes.** Set XP is `reps × 250 × I^2.5 × P × S`, where `I` is the weight over your own rolling best, `P` scales with the receiving skill's level and `S` is the absolute-strength term (decisions 6, 27). The 2.5 exponent is what stops light-weight farming: a set at 90 per cent of max pays 5.6 times per rep what a set at 50 per cent pays. Atrophy rates differ by system because detraining does: aerobic capacity falls fast (7-day grace), strength is sticky (21-day grace, 4-week half-life, floor 12 levels below peak), calibrated to Coyle 1984 and the Mujika and Padilla reviews. Muscle memory pays 2× on the way back to a level you once held, because retained myonuclei make regaining faster than gaining. Strength standards are judged on a real working set against body mass on the day of the lift, never a max single, because *"if a badge is the reason you go for a one-rep max, the badge caused the injury."*

**5. Nothing is ever taken from training that actually happened.** XP is a projection of the raw workout stream, replayed under the scoring version stamped on each workout, so a mistyped weight is corrected by correcting it in Hevy. The world, once played, is never unplayed. Atrophy has a floor so a layoff costs real levels but never your history.

**6. Freedom to combine.** Lamps do not expire and are not capped. Move Points never expire. Nothing interlocks. *"The good RuneScape strategies are ones the developers didn't plan for, and interlocks are what prevent them."*

**7. Delight is unannounced.** The world's biomes, weather, light and music are generated from the fifteen levels, and the app never explains in advance why the coast appeared; afterwards the compendium may (34). *"Variety is not a hierarchy."* *"The delight dies the moment it is explained."*

---

## 4. A week with Ironroad

The numbers are the spec's own.

**Monday, heavy legs.** A 60-minute session logged in Hevy. Hevy fires a webhook; the server acknowledges in under a millisecond and scores it: 9,200 base XP across quads, hamstrings, glutes, calves and core. Energy was at 100, so the tier is *Fresh legs 1.10×*. The session costs 20 Energy. Nine Move Points are banked. The server rolls the drop table against the base XP: the Ironbound Barbell at its 25 per cent cap, each skill's pet at its conditional odds, seven loot entries independently, a clue scroll at 10 per cent. Everything commits in one SQLite transaction with the XP, so a webhook retry can never mint it twice. Before you have racked the bar, the Watch shows a stone banner: *Quads 58 → 59*.

**Tuesday, rest.** Energy is back to 88 by morning. You open the app. Your character is standing on the road with a pack on. You spend six Move Points and walk six legs: past a banner, to a hearth where the campfire becomes your respawn point, through an orchard where a gather rolls bread and stew into your bag, past a pedlar whose stock rotates daily, to the moor. There is a bandit den. You tap it. The server issues a seed. Your hand is your gear: a weapon's two attacks, Block, Catch Breath, and a card for each food stack you carry. Damage comes from the weapon's named lifting skills, hit points from lifting and body mass, Stamina and Flee from cardio, Chi from prayer (decisions 18, 19, 10a). The bandit telegraphs its heavy move the turn before. You win; the spoils land in the bag. Or you are knocked out: you keep your three most valuable items, the rest sit in a pile on the moor that rots one item every three days, and you respawn at the hearth. Nothing about Monday's XP changes.

**Tuesday night.** Sleep is on. 7 hours 42 minutes asleep, 18 minutes awake. The phone computes +27 Energy, applies +12 because the balance clamps at 100, and shows both. Raw sleep intervals never leave the phone. The Watch receives a balance and at most twenty history rows.

**Wednesday, bench.** Fresh legs again, 1.10×. The Ironbound Barbell you found on Monday is equipped and adds 5 per cent to barbell chest XP. Chest reaches 61. The session drops a Standard lamp: worth 5 per cent of your next level in whatever skill you spend it on, so at high levels a lamp stays meaningful for life instead of decaying into confetti.

**Saturday, a long hike.** Four hours, 1,400 kcal, mostly low heart-rate bands, recorded as a workout throughout. The phone scores it from heart rate at 50 XP per MyZone point — about 300 points, 15,000 XP — with the kilocalorie path standing by only for a session that arrives without heart-rate data, never a second method to take the higher of (decision 16). The modality map spreads that XP into endurance and legs, the way hiking always has (decision 17). A clue scroll issued on Monday, *"Log 3 sessions"*, completes itself — scrolls never expire and one is open at a time (decision 20) — and the casket is waiting on Saturday's row. *"Drops are opened, not revealed."*

**The fortnight you skip.** Nothing nags. On day two the character shifts weight and looks down the road. On day four it sits. On day seven the pack comes off, which is the day cardio grace lapses. A warning arrives 48 hours before endurance drops a level, not after, and at most one digest a week, counting the skills at risk (decision 23). On day twenty-one the bedroll is out. The character is *"patient, never reproachful"* and *"never looks at camera."* When you come back, the first session pays double, the character kicks the fire out and shoulders the pack, and the pet rises first. *"The return is the point."*

---

## 5. The systems, and where each one stands

Status words are the roadmap's: **live** means deployed to production or buildable onto the phone from master; **merged** means on master with tests but not yet deployed or proven on a device; **branch** means built and verified off master; **designed** means an approved design exists and no code.

### 5.1 Progression (live, with `P` outstanding)

| Piece | What it does |
|---|---|
| Level curve | RuneScape's formula verbatim; level 92 is halfway to 99 in XP. |
| Set XP | `reps × 250 × I^2.5 × P × S`, Epley e1RM, rolling best held 21 days then decayed 4 per cent a month, floored 15 per cent below peak (decision 27). |
| Level scaling `P` | `1 + 9 × (level/99)²`, max ten, base 250: a five-day lifter maxes in five years, 80 at 1.1 (decision 27; the earlier "a level at 94 falls from 2.4 years to 0.5" modelled a specialist and is withdrawn). Binding in the spec and **not yet in the engine**: a test pins base set XP as level-independent, because Move Points must read it before `P`. |
| Attribution | Primary muscle 100 per cent, each secondary 33 per cent, straight from Hevy's template data, for lifting. Cardio attributes through one authored table, the modality map (decision 17). |
| Atrophy | Per-system grace and half-life, evaluated nightly, append-only decay log, downward marker on the tile. |
| Muscle memory | 2× on regained XP below a level once held, as its own auditable ledger line. |
| Fitness level | The combat-level analogue: weighted so balance matters and your worst lifting skill drags. |
| Headline numbers | Total level (max 1,485), fitness level, aerobic efficiency as a trend line. |

Cardio, flexibility and prayer formulas exist in the shared core and the server accepts on-device derived awards idempotently; the on-device HealthKit path that computes them is designed and not yet built. Cardio reads recorded workouts only and attributes to muscle groups by an authored modality map at 50 XP a point (decisions 16, 17, 28).

### 5.2 Energy and sleep (merged, not yet deployed)

A golden boot for the balance, a moon for sleep. Workout cost `clamp(8, 35, 8 + minutes/5)`. One passive point per three hours. Up to 24 points for eight hours' sleep plus 4 for continuity, and a 10 per cent top-up for 90 minutes of deep sleep. Tiers read the balance the instant before the workout started: 100 is *Fresh legs 1.10×*, 30 to 99 is 1.00×, 10 to 29 is 0.75×, 0 to 9 is 0.25×. Missing or late evidence finalises neutral at 1.00× and can never be read as a penalty. Two-phase finalisation between server and phone makes every tier exactly-once. Proven against a real Health sample in a signed Simulator run.

### 5.3 Loot and collections (server merged; screens designed)

- **Session drop table.** Seven entries rolled independently, no pity, no smoothing, quality scaling with session XP and capping at 1,250 XP so a junk session rolls a junk table.
- **Lamps in four grades.** `max(grade × nextLevelCost, multiplier × sessionXP)`: 2, 5, 10 and 25 per cent of the next level. A Radiant lamp at level 94 is nearly three weeks of training arriving at once — computed at the pre-decision-27 base and not yet recalibrated — *"and an event is what an ultra-rare drop should be."*
- **Skill pets.** One per skill. Chance rises with progress on an exact conditional curve and reaches certainty at 99, so nobody hits 200 million XP without one. Level 92 is the coin flip.
- **Clue scrolls.** Generated micro-challenges with no expiry, one open at a time, in its own container (decision 20), judged automatically from later workouts, rewarded with a casket. *"This is the quest system, but earned rather than prescribed, so the app never nags."*
- **Collection log.** A curated table of about 200 canonical movements is the item table, with variant marks (decision 21); tiers at 1, 10 and 100 sessions. The empty slots quietly point out that you have trained hamstrings with nothing but a leg curl for two years.
- **Strength standards.** Bodyweight bench and press, 1.5× squat, 2× deadlift, ten strict pull-ups. Locked to body mass on the day of the lift so losing weight never unlocks a badge.
- **Diaries, widgets, complication.** Designed, not built.

### 5.4 The world and the journey (shell live; journey server merged; phone wiring pending)

The map is the app's base layer and is never dismissed; every other screen is an overlay. One authored region, the Lowlands: twelve legs from a gate to a boss called The Anvil, with a hearth, a pedlar, an orchard, a cache, a cairn, a den, a spring and a causeway on the way. Move Points are `round(baseSessionXP × energyMultiplier / 1,000)`, one per leg, never expiring, and movement is the only sink. Arriving at a node does something: campfires set respawn, treasure pays once, events pay a lamp or a scroll, gathers roll food and potions once per arrival, merchants open a shop whose stock is a pure function of the user and the day. Coins are gone (decision 22): Move Points are the one currency, junk sells for fractional points, buying costs four times selling, and the death pile is priced in points. Leg cost rises by region tier; each boss defeated opens the next terrain, and the current region never runs dry (decision 9).

The Watch never gets the map. *"The wrist is the wrong place to make a spending decision."*

On a branch: a procedural generator (`generate(seed, levels[15]) → region`) from the last ninety days (decision 33) with eight biomes, weather and light rigs by hour, a four-layer adaptive music mix, forks, skill-gated shortcuts (Climb · 70, Haul · 60: the verb is the name, the skill is never spoken) and nine bosses across three tiers. It is integer-only with a committed PRNG so Python and Swift agree byte for byte. 273 tests pass.

### 5.5 Fights (engine, routes and screens merged; end-to-end on phone pending)

Ollie's framing, which the design adopted: *OSRS spine, Slay the Spire turn. One collection: gear is the deck.* The fight is a pure function `fight(character, gear, prayers, bag, species, seed, plays) → log`, compiled into both the app and the server. The server issues the seed so luck cannot be rerolled; the phone plays offline; the server replays the play list and pays out only if the fingerprint matches. Levels set amounts, gear sets kinds, play sets timing; play chooses, it never multiplies. A property test proves that for every species there is a naked-win level and a strictly lower geared-win level, so *"gear moves the needle."* Eighteen species, five prayers that change kind and timing, never magnitude — Stone Skin, Iron Grip, Second Wind, Quickening and a Stamina-Chi converter (decision 31) — a sixty-to-seventy-piece equipment ladder, no equip requirements (decision 32). Death keeps three items, four with the Protect Item perk. *"Nothing is owed in a fight."*

### 5.6 The character (contract and pipeline on branch; painterly chosen)

Appearance is a pure function of the fifteen levels and the eleven worn items. *"There is no stored appearance state anywhere."* Five growth axes (mass, leanness, proportion, bearing, weathering) drive shape keys with contract-bound magnitudes: at full upper mass the chest widens 20 to 45 per cent, forearms 20 to 60 per cent, while height never changes. *"Growth is width, depth and definition, never stature."* Skip legs for eight months and the character is visibly top-heavy: *"leg day, or its absence."* The body follows current level, not peak, because *"a visual that can only ratchet upward stops carrying information."* Prayer is light in five tiers up to a halo at 99, hidden by a helmet, so *"every time you gear up you choose between showing your helm and showing what you have become."* Armour must transmit at least 0.35 of the growth beneath it: *"plate conceals detail and transmits bulk."*

Built on the branch: a 26-joint skeleton, 17 regions, 11 slots, 17 animation clips, a deterministic bake to sprites at two profiles, a Swift port that matches the Python golden vectors, and the atlas loader in the app. The reference body is still a mannequin, but the look itself is no longer missing: the owner has chosen painterly from the three style candidates (decision 11, AD-010), so geometry work can start. The same geometry renders live in RealityKit under two treatments (decision 37): the open world's perspective follow-camera with hourly light and cloth, and the fight's orthographic, flat, heavily outlined card; the bake keeps every still.

### 5.7 Notifications (code-complete; Apple-side setup pending)

One immutable outcome per workout, created only after Energy is terminal so a push can never state the wrong XP. A durable outbox with leases, retries and redacted dead letters; provider failure never rolls back a workout. At most one alert per workout, level-up outranking summary. A stone banner in the foreground, an inbox for anything missed, a Watch that owns its own token and reveal. *"APNs is transport, not authority."* A correction after a replay is a second kind of notification, one per event, naming the cause (decision 24).

---

## 6. Evidence: how it was built, and why that is part of the pitch

### 6.1 The architecture in one paragraph

Swift end to end, one deployable, hosted on Fly. The reason is the ledger: because XP is appended and never recomputed, any drift between two implementations of the level curve would be baked into training history forever. So the maths lives in one dependency-free module compiled into the server, the iPhone and the Watch. Hummingbird 2 serves 39 authenticated routes over GRDB and SQLite with 22 additive migrations. Three credentials with least privilege (read, phone-write, notification-write) plus the Hevy secret, all checked for strength at boot; the server refuses to start without them. Six external dependencies in total.

### 6.2 Discipline the panel can verify

- **Determinism as an axiom.** Every drop, fight, shop rotation, gather and scroll draws from a named seeded stream. A golden fingerprint pins the fight engine's draw order and may only move in a commit that names the number that changed.
- **Idempotency everywhere it matters.** Ingest is idempotent on workout id inside Hevy's five-second retry window. Derived awards, shop transactions and journey spends carry client ids and answer `duplicate: true` on replay and 409 on conflict. Once-only node rewards are database constraints, not checks in code.
- **Migrations learned the hard way.** A migration that passed 504 tests crash-looped production on Ubuntu's older SQLite. The fix was not a comment but a test that reads the migration file as text and forbids the construct. It caught the same mistake again the same day.
- **A QA rig with a controllable clock and no cheats.** A second server composed from the same libraries as production, with a persisted clock offset and a fixture stash in place of Hevy. Sixty replays of one real captured session took total level from 15 to 418 through the real scorer in a couple of minutes, with the clock at +119 days. There is deliberately no set-level or grant-item route: *"a cheat produces a level with no history beneath it."* The production binary structurally cannot contain the dev routes, and a test proves it.
- **Multi-user seams before multi-user.** Every user-owned row carries a user id; one resolver decides identity and today ignores the request.
- **Privacy by construction.** HealthKit is read-only for sleep; raw intervals never leave the phone; both targets ship an audited privacy manifest; push tokens are redacted in every log line.
- **Zero `TODO` and zero `fatalError` in product code.**

### 6.3 The way of working

One founder directs a fleet of AI agents with a fixed division of labour: the strongest model writes the specification and the plan, a cheaper model implements the plan task by task in its own git worktree, and a separate model reviews the result against the plan. *"Do not let the implementer also grade its own work."* Twenty-five written plans, 28,000 lines of them, are the acceptance trail.

Every piece of work moves one node on a 132-node tech tree. Hooks refuse an edit without a claimed node, refuse a push when the graph did not move, refuse a merge with an unreleased claim. The published page shows who moved what, in which session, and how long ago.

A lessons-learned file records every mistake that cost time, with the remedy: a merge that looked clean and was not, a stash that reached into another agent's work, a prompt that staged empty secrets, a filtered test run that matched nothing and exited green. The most common defect on long builds, *"prose asserting a mechanism the code does not have"*, has its own rule: a comment claiming a safety mechanism is a claim requiring a citation, and for every test the author must name the one-line change to production code that would make it fail.

The point for an investor is not the tooling. It is that the founder has demonstrated a repeatable way to turn a written decision into tested, deployed software in hours, and to keep a fleet honest while doing it. That is the capability being invested in.

---

## 7. Where it stands: the eight gates

The roadmap defines production-ready as eight gates. It does not mean the App Store. The eighth, the living world, was added on 6 September after this document's coverage check found the first seven did not reach it.

| Tier | Gate | Status | What unblocks it |
|---|---|---|---|
| 1 | Production runs master | Blocked | The Fly server runs the pre-Energy build. Energy, outcomes and push are merged and need a deploy window the owner authorises. |
| 1 | Proven on the owner's devices | Blocked | Apple developer setup: push on both App IDs, an APNs key, signed builds on a real iPhone and Watch, one closed-app workout arriving as a push on both. |
| 1 | Master is the only truth | In progress | Two long-lived branches (avatar, 84 commits; fights, 54) are off master; the avatar merge has been rehearsed conflict by conflict. Hosted CI is off by decision: the gates are the local hooks and the test script, which run in every session and cost nothing. The Python suites still need a local runner. |
| 2 | Every XP source live | Designed | The on-device HealthKit path for cardio, flexibility and prayer. |
| 2 | The game loop on the phone | In progress | Fight screens are merged; the first hand-played fight against a local server is the next task. Phone wiring for Move Points is Xcode-gated. |
| 2 | The collections | Server built | Drops, pets, quests, collection log and standards exist as routes; the screens are designed. |
| 2 | Companion surfaces | Designed | Onboarding, the complication, the widget, the morning restoration moment, accessibility. |
| 2 | The living world | Designed and blocked | The generator port, composer, route map, shortcuts, drawn props, music, bosses, shop, compendium, skillcapes, the pet on the road. Two of its nodes wait on the owner. |

Tree today: 22 nodes live, 45 merged, 13 on a branch, 14 designed, 22 open, 13 blocked, 3 out of scope. The three Tier 1 gates are each one operator action away.

Decisions waiting on the owner, each of which unblocks a named node: which of the three concept renders becomes the fixed reference image, `design/style/character.png` — the style anchor itself is decided, painterly over the 3D-authored geometry (decision 11, AD-010) — the Energy deploy window, Apple setup.

---

## 8. The ideas we have had

The panel asked for the ideas. Here they all are, grouped by how far each has travelled. The rejected list is included on purpose: it is the best evidence that the design has a spine.

### 8.1 Built or merged

Fifteen skills and the curve · level-scaled set XP · atrophy · muscle memory · Energy and sleep restoration with the Fresh-legs tier · immutable workout outcomes and push · the Ironbound Barbell as the first server-authoritative drop with a +5 per cent chest effect · the session drop table · lamps in four grades (dropping, not yet spending) · skill pets on the conditional curve · clue scrolls with four templates · collection log · strength standards · derived awards from Health · the world map as base layer · Move Points and the spend log · node behaviours (campfire, treasure, event, merchant) · gathering nodes · coins and the shop · the fight engine, hand, prayers, death and pile · the fight screens · the compendium read model · workout reconciliation against Hevy edits · nine-signal monitoring · the QA rig · multi-user seams.

### 8.2 Designed and waiting on a decision or a device

Cardio XP from MyZone bands with the low-intensity "AFK path" so a gentle walk is never worth nothing · flexibility and prayer on device · comeback bonus (2× after seven idle days) · neglect bonus (a lagging skill borrows the average's multiplier, self-scaling with the gap) · bonus weekends, roughly monthly, announced Friday · the pause toggle for injury, capped at four weeks a year · decay warnings 48 hours before, rate-limited · the workout log screen with the unopened drop on its row · the bag as a 28-slot OSRS inventory · pets as a fifteen-card grid, one active in the header · diaries in seven domains and four tiers that tick themselves · weigh-ins as an input to lifting XP, hit points and fitness level (decision 35) · the Watch complication (pick which skill) and the iPhone widget (total level plus the five lowest) · onboarding · boss encounters at the region's last node · the compendium's four reveal states as a card screen.

### 8.3 Proposed, not yet binding

- **Charged XP items as the late-game carrot.** A doubler denominated in levels, not XP, so it halves the remaining grind at every level forever; charged rather than permanent so *"the carrot survives being caught."* Rarity rising with the grind on the pet curve, so it appears when it is needed. *"The chase is the mechanic."*
- **The journey view as home.** A close follow-camera behind the walking character; the top-down map becomes a parchment chart you consult. *"The map stops being a chart you read and becomes a place you live in."*
- **A world generated from the skill vector.** Eight biomes with skill affinities and floors so every biome is reachable from every vector; weather, light and a four-layer music mix that shifts with training. *"A change of training is a change of mix, never a switch."*
- **The character's camp.** Six states over twenty-one idle days, thresholds mirroring the grace periods, so the scene is an ambient picture of what is at risk without a word of reproach.
- **Skillcapes** at 99 in the cape slot, equipped on peak; the prayer halo, which follows current level and can be lost.
- **The living world's NPCs**, keyed only to worn set, aura and kill counts, with valence limited to neutral or admiring. *"A smith impressed by your hammer is allowed; a shopkeeper disappointed in your programme cannot be expressed."*
- **Boss weaknesses by gear type** as the first genuinely actionable thing the app can say: *"bring the maul"* is not training advice.
- **Wild encounters** rolled per leg from the spend-log entry so a replay reproduces them.
- **Death pile priced in Move Points**, rotting one item every three days, the dearest first. Fall again before fetching it and it is gone for good (both corrected 29 December 2026).
- **Skill-gated shortcuts that unlock forever, in every region**, deliberately late because an unlock needs several regions to feel like anything.
- **The art pipeline as a repeatable method.** Concept by image model with a human choosing; geometry as Blender scripts, never a `.blend` file; integration by a different session; the game's own camera as the only admissible evidence; a stranger session scoring blind against a rubric written first (ship at mean 8 with nothing below 6); a decision log with every row marked USER or AI. *"A person chooses the look, code makes the geometry, the game's own camera is the judge, and every choice is written down with its author."*
- **A rendering amendment**: drawn 2D props and monsters over a 3D-authored character (Hades, Disco Elysium as precedents), and BG3-style bestiary cards.

### 8.4 Sparks not yet designed

Multiple lamp variants (echo, banked echo, focused, amplified, best-session, average-session) · a drawn deck as a future lever, so dilution caps stacking · live 3D on device via RealityKit as an alternative to baked sprites · a Reduce Motion world with static motes and no walk cycle · hair as an occludable feature · a pet rig with its own contract · a sixth growth channel · a twelfth equipment slot · localisation through a signed remote content catalogue · a paging service behind the health report · accounts and per-user Hevy keys, which need a product design that does not exist.

### 8.5 Rejected, and why

| Idea | Why it was rejected |
|---|---|
| Consecutive-day streaks | An anti-rest-day mechanic; decay already handles "keep showing up" honestly. |
| XP for rest or sleep | Gamifies not training. Rest became strategically valuable through Energy and campfires without a single point of XP. |
| A Sleeping skill with streaks | Sleep quality is only partly controllable and a poor night should not feel like failed training. |
| Route affinity, a cardio bonus on Move Points, hard skill gates, boss weaknesses naming a skill | Rejected under the economy rule, then reversed on 6 September when the rule was withdrawn: `P` already pays different training differently. See the grill decisions. |
| Hit points filled from Energy | The rest-day player would open a fight with a half-full bar on exactly the day they play. Energy left combat entirely. |
| A flat 1.5× neglect bonus | Under a quadratic level multiplier a flat bonus left the lagging skill still falling behind. Replaced by borrowing the average's multiplier. |
| Scaling XP on lift progress instead of level | Rewards starting weak and is fragile to one light exploratory session. Level is accumulated progress with the gaming removed. |
| Session-sized lamps only | At level 94 a session-sized lamp is 1.5 per cent of a level: confetti — computed at the pre-decision-27 base and not yet recalibrated. Lamp grades pay a percentage of the next level. |
| Achievements for a max single | The badge would cause the injury. Standards are judged on working sets of two or more reps. |
| Permadeath or hardcore mode | The character keeps every level it has earned. Things can be lost for good (corrected 29 December 2026). |
| A "cooler biome" ban | Would have forbidden variety itself. Variety is not a hierarchy. |
| A god-mode toggle or a second QA app | A toggle writes cheat rows into an append-only ledger of real training; a second app does not help because the server owns the state. Replay reaches every state legitimately. |
| Live Activities and active-workout tracking | Ironroad receives no trustworthy start event; nothing to show. Reversed for cardio on the Watch (decision 25; since 28 December 2026 a run there counts live and taps the wrist as you pass the ghost); lifting has no start event and stays out. |
| The map on the Watch | The wrist is the wrong place to make a spending decision. |
| Cloudflare Workers | Swift cannot run there; a second language means a second implementation of the maths, and drift is permanent. |
| Interlocks between items | The good strategies are the ones the developers did not plan for. |

---

## 9. Why it has value

*Everything in this section is a **proposal** for the panel. The repository contains no business plan; it contains a product, a design and a method. The founder's view, recorded in the notes, is that the app's effect on anyone's real programme is a rounding error against every other factor, and that the product should be argued as a game people want to open, not as a behavioural intervention.*

**Who it is for.** People who already train and already log: lifters on Hevy and its peers, anyone who wears a Watch to run, swim, cycle or hike. They have the habit. They lack a reason to look at the record afterwards. Ironroad gives them one that compounds over years. Friends are decided (decision 26): the grid and a total-level board among friends, on Hevy Pro accounts.

**The wedge.** Hevy lifters first, because the webhook gives the one moment no other product has: a level-up push while you are still in the gym, from an app that was closed. Nothing about the user's routine changes. The onboarding is a Hevy key and a Watch pairing.

**Why it can hold.** Three things compound and are hard to copy. The progression model, which took real arithmetic to get right and is specified down to the constant. The append-only ledger with a per-set trace, which becomes more valuable to its owner every month and cannot be recreated by switching apps. And the world, which after a year of training is a place only that person has.

**Monetisation options consistent with the design.** A subscription for the game layer, with the skill grid free so the core loop is never paywalled. Cosmetic-only purchases: fragment sets, tile frames, capes. Never XP, never lamps, never anything that touches the ledger; the design's freedom-to-combine and no-farming principles would break the moment progression could be bought, and so would trust. No advertising, which the privacy manifest already declares.

**Cost structure.** Production today is one 256 MB machine. The scoring transaction is milliseconds. The expensive parts are art and Apple, not compute. The single-writer SQLite store is a stated limit with the persistence layer behind protocols so a move to Postgres or CloudKit is contained.

**Expansion paths.** More sources: each logger is one adapter feeding the same pure XP engine. More platforms: the Watch already runs independently; the shared core is dependency-free. Friends trying it is the next step the spec itself anticipates, and the seams are cut for it.

**Data.** Every scored set is an immutable trace with intensity relative to the user's own best. Over a cohort that is a rare dataset about how people actually train, held with Health data kept on the device by construction.

---

## 10. What the panel should grill us on, and our current answers

**"You have one user and no retention data."** Correct. The QA rig can simulate four months of training in minutes, but it cannot simulate a person deciding to open the app. The honest next step is a small closed cohort of friends on TestFlight, which needs the Tier 1 gates and a privacy policy. We would rather show the panel a design that survives that cohort than a chart from a user of one. Accounts and a friends board are now decided; the technical design for authentication and per-user Hevy keys is the next document.

**"It is a RuneScape clone."** The level curve formula and the vocabulary are inspired by Old School RuneScape and the design says so. The font in the prototype is marked local-only. Before anything commercial, the font goes, the name stays Ironroad, and the vocabulary is already the game's own: Stamina, Chi, Fresh legs, Flee. What is not borrowed is everything that matters: intensity-relative XP, atrophy, muscle memory, Energy, the rest-day rule, the character as a function of training. The panel should still ask a lawyer.

**"You depend on Hevy."** Yes. Hevy's public API requires a Pro subscription and webhooks are registered by hand. Mitigations already in the design: the adapter is one module; a six-hourly reconciliation pass catches missed or edited deliveries; HealthKit is the second source and needs no partner. A second lifting logger as an adapter is the obvious hedge.

**"Where is the art?"** The character is a mannequin because the machine was built before a look was chosen, and the founder's own note is *"say what a deliverable will look like before building it."* The pipeline to go from a chosen look to a shipped, conformance-tested body is built and scored; the estimate on the punch card is twenty to thirty artist days for the body, garments and props. That is the largest single cost in the plan.

**"Is it a game or a fitness app?"** It is a progression layer over training. The training is the only input; the game is what the input buys. If the panel thinks the game half is too much, the skill grid, Energy and drops stand alone and were shipped first. If the panel thinks the fitness half is too thin, the answer is that no screen will ever prescribe a specific lift, load or rep count, and that refusal is what makes the game safe to put in front of someone who trains hard.

**"Apple and health claims."** The app makes none. Energy is *"an app-derived game resource"*, not a readiness score. The privacy audit lists six App Store blockers, all administrative: labels, a privacy policy, log retention, a deletion path.

**"SQLite on one machine."** A stated MVP decision with the migration path named. It will hold a closed cohort comfortably; it will not hold a launch.

**"One founder and a fleet of agents."** The bus-factor answer is the documentation: a hundred-thousand-word handover, twenty-five plans, a lessons file and a roadmap that any new session, human or agent, reads first. The capability answer is Section 6.

---

## 11. What backing would buy

*Proposal. Ninety days, mapped to the roadmap's own gates.*

1. **Weeks 1 to 2: close Tier 1.** Deploy Energy, outcomes and push. Sign real devices, prove one closed-app workout as a push on iPhone and Watch. Merge the avatar and fight branches and put the Python suites under the local gate. Wire an alert to the health report so a silent Hevy failure pages someone.
2. **Weeks 2 to 6: the game loop on the phone.** Move Points on the map, the first hand-played fight, the bag, death and the walk back. Lamps spent, pets shown, quests and drops opened from the workout log.
3. **Weeks 3 to 10: the look.** Painterly is chosen (decision 11, AD-010); pick which concept render becomes the fixed reference image, commission or script the body and three garments through the pipeline, pass the blind rubric, ship the baked character and the camp states.
4. **Weeks 6 to 12: every XP source live.** HealthKit cardio, flexibility and prayer on device; decay warnings; the comeback and neglect bonuses, now that multiplier stacking is decided (decision 2).
5. **Week 12: a closed cohort.** Privacy policy, deletion path, TestFlight for a dozen people who train and log. The first retention numbers.

---

## Appendix A. The formulas the panel may want to check

The constants below are `docs/superpowers/plans/2026-09-06-grill-session-pivots.md`'s *Global Constraints*, binding across every corrected document.

- The speech rule: no display string names a training action (exercise, load, rep count, frequency, session). Skill names, verbs and world requirements are allowed. The fight surface speaks in Hit points, Stamina and Chi and names a skill only on a lock label. The scan enforces the rule; a failing string fails the build (decision 1).
- Nothing is ever taken from training that actually happened. World state never replays. Every workout carries its scoring version (decisions 4, 5).
- `setXP = reps × 250 × I^2.5 × P × (e1RM / bodyMass)^0.5`, `P = 1 + 9 × (level/99)²` (decisions 6, 27). Cardio is 50 XP per MyZone point, flat, inside recorded workouts only, attributed by an authored modality map (decisions 16, 17, 28). Prayer is 136 XP per credited minute with `P`; flexibility takes `P` at a rate not yet set (decisions 8, 29). Prayer and flexibility decay at grace 7, half-life 21, floor 30 (decision 30). Body mass is a seven-day rolling average (decision 35).
- Session multipliers multiply, uncapped; weekends 1.5×, never above 2× (decision 2). Lamps never merge (decision 3).
- Damage reads the weapon's named lifting skills; hit points read lifting and body mass; Stamina and Flee read cardio; Chi reads prayer; no prayer changes a number; fitness level reads nothing (decisions 18, 19, 31). Fights never write XP.
- One open encounter at a time (decision 10). The telegraph is stated three ways, always (decision 36).
- Scrolls never expire, one open at a time (decision 20). The collection log is a curated movement table (decision 21). One currency, Move Points, in fixed-point thousandths (decision 22). Reforging is cut; equip requirements are retired (decision 32).
- At most one decay push a week (decision 23); a correction is one push per event naming the cause (decision 24).
- The generator reads ninety days (decision 33); the world explains itself only retrospectively (decision 34).
- One geometry, two treatments; creatures are two drawings over a blockout (decisions 36, 37). Painterly; the body follows current level (decisions 11, 12).
- Friends see the grid and are ranked on total level (decision 26).
- Every fixed number lives in a named constant on a versioned rules struct; every open number is marked **Assumption** in code, commit and node.
- The anti-cheat frame is withdrawn (round three). No recommendation rests on treating the user as a likely cheat.

Unchanged supporting formulas: `e1RM = weight × (1 + reps / 30)`; `I = weight / e1RM_best`; `XP(L) = floor(¼ × Σ[n=1..L-1] floor(n + 300 × 2^(n/7)))`, level 99 = 13,034,431 XP, level 92 = 6,517,253 (half way); `Energy cost = clamp(8, 35, 8 + round(minutes / 5))`; Energy tiers 100 → 1.10×, 30..99 → 1.00×, 10..29 → 0.75×, 0..9 → 0.25×; `Move Points = round(baseSessionXP × energyMultiplier / 1,000)`; `Pet: F(x) = min(1, peakXP / 13,034,431); P(session) = (F(b) − F(a)) / (1 − F(a))`; `Lamp = max(grade × nextLevelCost, gradeMultiplier × sessionXP)`, grades 2 / 5 / 10 / 25 per cent; `Barbell drop = min(25 %, baseWorkoutXP / 5,000)`, once; `Fitness level = 0.5 × (mean(lifting) + min(lifting))/2 + 0.4 × (endurance + conditioning)/2 + 0.1 × (flexibility + prayer)/2`; `hitPoints = base + perLevel × mean(lifting) × (bodyMass / 80)^0.5` (**Assumption** A7); `P(escape) = clamp(0.15, 0.90, 0.5 + (endurance − pursuit) × 0.01)` (decision 10a).

## Appendix B. Decisions waiting on the owner

All nine closed on 6 September 2026 by `docs/product/2026-09-06-grill-session-decisions.md`.

Still open: the flexibility rate; the endurance level at which Flee unlocks;
the exact weekend figure under 2×; whether the drop table's 1,250 XP cap is
inert (it is: every real session clears it under decision 27, so re-basing
the cap or accepting flat odds is the open call); re-pricing tiered terrain
against the 10× Move Point span. Plus the plan's own assumption table, A1 to
A9 (`docs/superpowers/plans/2026-09-06-grill-session-pivots.md`).

## Appendix C. Sources

All paths relative to the repository root.

- `ironroad-app-spec.md`: skills, formulas, curve, atrophy, drops, lamps, pets, screens, the no-coaching boundary.
- `README.md`: routes, environment, deployment, the settled and open lists.
- `HANDOVER.md`: what exists, what is deliberately absent, the standing rules, verification tables.
- `docs/product/2026-09-02-energy-and-sleep-recovery.md` (binding); `2026-09-02-world-map-and-journey-progression.md`, `2026-09-03-journey-view-and-living-world.md`, `2026-09-03-fights-monsters-and-loot.md` (proposed); `2026-09-02-privacy-manifest-audit.md`.
- `docs/superpowers/plans/` (25 plans, 1 to 6 September) and `docs/superpowers/specs/`.
- `docs/character/character-contract.md`, `docs/world/world-contract.md`, `docs/art/art-pipeline-contract.md`, `docs/art/critique-rubric.md`, `docs/art/decision-log.md`, `docs/superpowers/plans/2026-09-04-production-avatar-punch-card.md` (branch `avatar-p1-texcoords-wip`).
- `docs/operations/production-runbook.md`, `qa-rig.md`, `push-notifications.md`; `docs/lessons-learned.md`.
- `docs/roadmap/production-schematic.md` and `tech-tree.json` (132 nodes, as of 6 September).
- `design/`: the fight reference frame and addendum, the world plates, the equipment glyphs, the app icon, the demo captures.
- Code counts from `Sources/`, `Apps/`, `Tests/`, `AppsTests/`; git history from `git log` on master at `6471a35`.

## Appendix D. Coverage against the tech tree

*Method. Every system, screen and idea named in this document was matched to the node in `docs/roadmap/tech-tree.json` (133 nodes on 6 September 2026) whose "done" would deliver it. **Covered** means a node's title or summary includes it, whatever its status. **Partial** means a node touches it but leaves the named piece out. **None** means no node. The counts at the end are of the rows below.*

### D.1 The map

| Idea in this document | Node(s) | Coverage |
|---|---|---|
| **5.1 Progression** | | |
| Fifteen skills, the curve, total and fitness level | `pr-skills` | covered |
| Set XP, e1RM, attribution, warm-ups, failure sets, the trace | `in-xp-engine`, `in-ledger` | covered |
| Level scaling `P` | `pr-level-multiplier` | covered |
| Atrophy | `pr-decay` | covered |
| The pause toggle, four weeks a year | | none |
| Muscle memory | `pr-muscle-memory` | covered |
| Comeback and neglect bonuses | `pr-comeback-neglect` | covered (multiplier stacking decided, decision 2) |
| Bonus weekends | `pr-bonus-events` | covered (the multiplier itself is decided, decision 2; the exact weekend figure under 2× is still open) |
| Cardio XP on device, the AFK path, the ascent bonus | `pr-cardio` | covered |
| Flexibility and prayer on device | `pr-flex-prayer` | covered |
| Derived-award route | `pr-derived-awards` | covered |
| Aerobic efficiency as a trend line, VO2 max alongside | `sh-onboarding` (names where it lives) | partial: nothing computes or shows it |
| Strength standards | `pr-strength-standards` | covered |
| Weigh-ins: reward measuring, stale mass greys out, the consistency entry | `pr-strength-standards` (title only) | partial: staleness built, weigh-ins not |
| Daily step XP | `pr-steps` | covered (out) |
| **5.2 Energy** | | |
| Ledger, workout cost, passive restoration | `en-ledger` | covered |
| Server debits and the XP tier | `en-debits`, `en-finalisation` | covered |
| Sleep restoration and the deep-sleep top-up | `en-sleep` | covered |
| Watch replica | `en-watch` | covered |
| Morning restoration moment, calibration | `en-polish` | covered |
| **5.3 Loot and collections** | | |
| Session drop table and fragment sets | `it-drop-table` | covered |
| Lamp grades and spending a lamp | `it-lamps` | covered (lamp stacking decided, decision 3: lamps never merge) |
| Drinking the Preservation and Bonus XP potions | | none |
| Charged XP items, the late-game carrot | | none |
| Cosmetics applied: tile frames, icon sets, palettes, diary borders | | none |
| Skill pets, server and card grid | `it-pets-server`, `it-pets` | covered |
| Clue scrolls on the server | `it-quests` | covered |
| The Quests tab on the phone | `it-quests` (marked merged; the tab is unbuilt) | partial |
| A completed scroll pushes like a level-up | | none |
| Collection log, server and screen | `it-collection-log-server`, `it-collection-log` | covered |
| Strength-standards strip on the phone | `it-collection-log` (the spec places it there) | partial |
| Diaries | `it-diaries` | covered |
| Drops opened from the workout row | `sh-workout-log` | covered |
| The bag, 28 slots, worn slots, the catalogue | `it-equipment-screen`, `it-bag-server`, `it-bag-ui`, `it-catalogue` | covered |
| The Ironbound Barbell | `it-barbell` | covered |
| Widget and complication | `sh-widget`, `sh-complication` | covered |
| **5.4 World and journey** | | |
| The map as base layer, the Lowlands | `wd-shell` | covered |
| Move Points and the spend log on the server | `wd-move-points` | covered |
| Move Points on the phone: spend by tapping the road, the avatar's leg from the server | (`go-game-loop` names it; gates hold no work) | none |
| Node behaviours | `wd-nodes` | covered |
| Gathering | `fi-gathering` | covered |
| Coins and the shop on the server | `wd-coins-shop` | covered |
| The shop screen | | none |
| Reforging | `wd-reforge` | covered (cut, decision 32 — coins are gone and catalogue depth replaces its job; the node is retired, not blocked) |
| World contract, generator, Swift port | `wd-contract`, `wd-generator`, `wd-generator-swift` | covered |
| Journey view, route map, composer, shortcuts, drawn props | `wd-journey-view`, `wd-route-map`, `wd-composer`, `wd-shortcuts`, `wd-props-2d` | covered |
| Weather and light rigs in the app | `wd-contract`, `wd-composer` | partial: in the contract, no app node |
| Adaptive music mix | | none |
| NPCs and their reactions | `wd-composer` (node stages) | partial |
| Wild encounters interrupting the walk | `fi-core` (the roll) | partial: the per-leg wiring has no node |
| Campfire services beyond respawn (restore, upgrade) | | none, and an open question against "Energy is recovery" |
| Region lifecycle: archive or persist | | none (owner decision) |
| **5.5 Fights** | | |
| Engine, persistence, routes, client, session model, den, screens, the first hand-played fight | `fi-design`, `fi-core`, `fi-persistence`, `fi-routes`, `fi-dev-replay`, `fi-client`, `fi-session-model`, `fi-den`, `fi-screens`, `fi-e2e`, `qa-fight-suite` | covered |
| Death, the pile and the walk back | `fi-death` | covered |
| Compendium and bestiary cards | `fi-compendium` | covered |
| Boss encounters | `fi-bosses` | covered |
| World contract amendments owed by the fight design | `fi-world-amendments` | covered |
| Species and item art | `wd-props-2d` | covered |
| **5.6 Character** | | |
| Contract, pipeline, texcoords, sculpted loader, bake, renderer, Swift port, app loader, bake location | `ch-contract`, `ch-pipeline`, `ch-texcoords`, `ch-sculpted-loader`, `ch-bake`, `ch-renderer`, `ch-swift-port`, `ch-app-loader`, `ch-bake-location` | covered |
| The art pipeline, rubric and decision log | `ch-art-contract`, `qa-art-validator` | covered |
| Style anchor, body script, garments, animation, gates and sign-off | `ch-style-anchor`, `ch-body-script`, `ch-garments`, `ch-animation`, `ch-gate2`, `ch-signoff` | covered |
| Aura and halo | `ch-renderer` | covered |
| Camp states | `ch-swift-port`, `ch-app-loader` | covered |
| Skillcapes | | none |
| The pet on the road and rising first at the camp | | none |
| Reduce Motion, VoiceOver, never colour alone | | none |
| **5.7 Notifications** | | |
| Outcomes, outbox, APNs | `nt-outcomes`, `nt-outbox`, `nt-apns` | covered |
| iPhone banner, inbox, reveal; Watch reveal | `nt-iphone`, `nt-watch` | covered |
| Apple setup and the closed-app proof | `nt-apple-setup`, `nt-closed-app-proof` | covered |
| Live Activities | `nt-live-activities` | covered (out) |
| Decay warnings 48 hours before, batched level-down notice | | none |
| Sealed reward and clue casket in the push and the reveal | | none |
| **6 Evidence** | | |
| Suites, the QA rig, fixtures, fleet docs, the roadmap contract and pages, the Linux workbench | `qa-swift-suite`, `qa-rig`, `qa-fixtures`, `qa-fleet-docs`, `qa-roadmap-contract`, `qa-roadmap-history`, `qa-roadmap-pages`, `qa-character-suites`, `qa-world-suite`, `qa-linux-workbench`, `qa-python-toolchain`, `qa-branch-merge` | covered |
| Fly, secrets, runbook, backups, monitoring, seams, privacy, reconciliation, retries | `pl-fly`, `pl-secrets`, `pl-runbook`, `pl-backups`, `pl-monitoring`, `pl-user-seams`, `pl-notification-scoping`, `pl-privacy`, `in-reconcile`, `in-retry` | covered |
| An alert that pages when Hevy deliveries stop | `pl-monitoring` (report built; its summary says no alert is wired) | none: the gate `go-server-current` requires it |
| **7 Gates** | `go-server-current`, `go-devices`, `go-master-truth`, `go-progression`, `go-game-loop`, `go-collections`, `go-companions`, `go-prod-ready` | covered |
| **9 to 11 Business** | | |
| Privacy policy, a deletion and export path | `pl-privacy` (records them as blockers) | partial |
| A closed TestFlight cohort | | none, and outside "production-ready" as the schematic defines it |
| A second lifting logger as an adapter | | none, outside scope today |
| Replacing the prototype font | | none |
| Monetisation | | none, outside scope |

### D.2 The count

| Coverage | Rows |
|---|---|
| Covered | 52 |
| Partial | 9 |
| None | 20 |

Roughly two thirds of what this document describes has a node; the built and designed cores (progression, Energy, fights, character, notifications, evidence) map one to one. What the tree does not carry clusters in four places: **the phone side of things the server already does** (Move Points on the road, the shop, the Quests tab, the standards strip); **the small progression pieces the spec names** (`P`, the pause toggle, weigh-ins, aerobic efficiency, potions); **the ambient layer** (music, weather in the app, cosmetics, skillcapes, the pet on the road, accessibility); and **the four notifications the spec promises** (decay warnings, level-down, the sealed reward, the completed scroll). Everything under business is outside the tree by the schematic's own definition of the goal.

### D.3 Nodes this document suggests

Filed on 6 September 2026 as the nodes below, in the same change that added the eighth gate; statuses as of filing. `depends` means "cannot be built until".

| Proposed id | Area | Size | Depends | Summary |
|---|---|---|---|---|
| `pr-level-multiplier` | PR | M | `in-xp-engine` | `P = 1 + 9 × (level/99)²`, max ten, with the lifting base raised 2.5× (100 to 250); evaluated against the level at that moment under the stamped scoring version, not written once — a replay reproduces it exactly. Move Points keep reading base XP before it (decisions 27, 29). |
| `pr-pause` | PR | S | `pr-decay` | The decay pause for injury, illness or a planned deload, capped at four weeks a year, with its settings surface and the year-boundary rule. |
| `pr-aerobic-efficiency` | PR | M | `pr-cardio` | Power or pace per heartbeat as a trend line, VO2 max alongside; measured, never levelled, and where it lives in the shell. |
| `pr-weigh-ins` | PR | S | `pr-strength-standards` | Body mass readings with a date from Health; stale mass greys out standards; the twelve-week consistency entry in the collection log. |
| `it-potions` | IT | S | `it-drop-table` | Drinking the Preservation potion (one skill's decay paused three days) and the Bonus XP potion (the next session doubled), from the bag and nowhere else. |
| `it-charged-items` | IT | M | `it-lamps` | Charged XP items denominated in levels, re-winnable, rarity on the pet curve. Blocked: Ollie, charge size, 2× or 3×, naming. |
| `it-cosmetics` | IT | M | `it-drop-table` | Fragment sets unlocking tile frames, icon sets and palettes; a diary border at 100 per cent; applied on the skill grid. |
| `it-quests-ui` | IT | M | `it-quests` | The Quests tab: condition, days remaining, countable progress, perished scrolls, the casket-opening flow. |
| `nt-reward-reveal` | NT | M | `nt-outcomes`, `it-drop-table` | Outcome content version 2: the sealed drop and a completed clue scroll in the push and the reveal. |
| `nt-decay-warnings` | NT | M | `pr-decay`, `nt-outcomes` | The 48-hour warning and the batched level-down notice, at most one per skill per week; the reserved preference keys. |
| `wd-journey-phone` | WD | M | `wd-move-points`, `wd-nodes` | The phone reads `/journey`, the avatar's leg comes from the server, a spend is a tap on the road; `IRONROAD_DEMO_LEG` retired. |
| `wd-shop-ui` | WD | S | `wd-coins-shop` | The merchant screen: stock, coins, sell and buy. |
| `wd-audio` | WD | M | `wd-composer` | The four-layer music mix and its floors, driven by the skill vector, in the app. |
| `wd-campfire-services` | WD | S | `wd-nodes` | What a campfire does beyond respawn. The world design says restore and upgrade; the Energy rule says recovery is not the world's to write. A decision first. |
| `wd-region-lifecycle` | WD | S | `wd-generator-swift` | Archive or persist a finished region; a killed boss's region is never regenerated. |
| `fi-wild-encounters` | FI | S | `fi-core`, `wd-nodes` | The per-leg roll off the spend-log entry interrupting the walk, reproducible on replay. |
| `ch-skillcapes` | CH | S | `ch-garments` | Fifteen skillcapes in the cape slot, equipped on peak level. |
| `ch-pet-rig` | CH | M | `ch-app-loader`, `it-pets` | The active pet 0.9 m behind on the road, rising first at the camp. |
| `sh-accessibility` | SH | M | `sh-iphone` | Reduce Motion (static motes, no walk cycle), VoiceOver equivalents for the grid, Energy, fights and the road; never colour alone, as a checked rule. |
| `pl-alerting` | PL | S | `pl-monitoring` | An external monitor polling `/health/report` that pages on 503: the gate's "an alert fires when Hevy deliveries stop". |
| `pl-data-deletion` | PL | M | `pl-privacy` | A user-facing export and deletion path for the ledger, the privacy audit's blocker. Needed before any cohort. |

Outside the tree by design, listed so the panel's questions have a home: a TestFlight cohort, a second logger adapter, the font replacement, monetisation. Each is a product decision that would change the goal the schematic defines.


**15 October 2026 amendment — bonus weekends:** the earlier monthly/Friday-announced proposal is superseded. Six surprise weekends each year are shared globally, at least 28 days apart across years, Saturday 00:00–Monday 00:00 UTC. All training XP receives 1.5×; lamps are excluded. There is one optional start notification under Bonus events and no advance announcement. Production activation remains separately gated.
