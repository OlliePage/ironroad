# Energy and Sleep Recovery — Product Design

**Date:** 2026-09-02

**Status:** Approved product direction. Energy, sleep recovery, the Deep-sleep top-up, and workout-XP v1 semantics below are binding; later calibration requires an explicit formula-version change.

**Related product authority:** `ironroad-app-spec.md`, especially Bonus XP Events, Atrophy, Screens, Architecture, and the no-coaching boundary.

## Summary

Ironroad will have a single `0...100` **Energy** resource inspired by Old School RuneScape's run-energy indicator. Workouts spend Energy. Time and rest restore it, with sleep acting as the clearest and most important restorative signal when Apple Health sleep data is available.

Energy is represented by a **golden boot**. Sleep and overnight restoration are represented by a **moon**. They are complementary assets with different jobs:

```text
Moon restores the boot

Sleep and rest -> Energy restored -> Workout -> Energy spent
```

Sleep is not a skill. It does not have levels, XP, streak bonuses, or a place in the skill grid. Sleep and restoration never award skill XP directly. A completed workout's base XP is finalised from the Energy balance immediately before that workout began, using the explicit version-1 tiers below; Energy does not change drops, achievements, workout acceptance, or the underlying exercise-scoring formula.

Energy is descriptive rather than prescriptive. It gives rest a visible place in the product without turning Ironroad into a coach or making a synthetic readiness score sound medical.

## Product rationale

Training progress is not produced by workouts alone. Making recovery visible completes the product loop and creates a useful morning interaction, while keeping the core premise intact: real activity trains skills and earns XP.

A sleep skill would introduce the wrong incentives. Sleep quality is only partly controllable, wearable estimates are imperfect, and a poor night should not feel like failed training. Restoring a resource is a better metaphor: every night helps, a stronger night can restore more, and the result is useful without becoming another leaderboard or grind.

The Energy resource also makes the iPhone and Apple Watch experiences more coherent. A compact value can live in the persistent HUD, while the moon creates a distinct visual moment when sleep data arrives and Energy is restored.

## Concept-art synthesis

The two supplied concept directions solve different halves of the experience and should be combined rather than selected between:

- The **moon-led recovery concept** supplies the emotional and explanatory layer: sleep connection, overnight restoration, the morning summary, and the Energy detail view.
- The **golden-boot resource concept** supplies the persistent HUD layer: a compact OSRS reference, a glanceable `0...100` balance, state bands, and workout spending.

The moon-led concept must lose its Sleeping skill, sleep XP, and sleep streak. Its useful surfaces become restoration and history surfaces. The boot-led concept must lose running-specific copy, speculative XP-rate tables, performance claims, and injury-risk claims. Its useful surfaces become the canonical representation of the shared Energy resource and the settled, auditable workout-XP tiers in this document.

The result is one resource with two complementary visual roles, not two parallel systems.

## Canonical terminology and assets

### Energy

- User-facing name: **Energy**.
- Explanatory name where additional clarity is needed: **Recovery Energy**.
- Range: `0...100`.
- Canonical asset: a RuneScape-inspired pixel-art **golden boot**.
- Meaning: the user's current, app-derived recovery resource.
- Shown on the iPhone home screen, Apple Watch HUD, widgets, complications, workout outcomes, and the Energy detail screen.

Do not use **Run Energy** as the primary user-facing name. The OSRS reference is intentional, but “run” makes the resource sound specific to cardio when every supported workout can spend it.

In code and persistence, prefer an unambiguous name such as `RecoveryEnergy` so the game resource cannot be confused with HealthKit active-energy-burned samples.

### Sleep and restoration

- Canonical asset: a pixel-art **moon**.
- Meaning: sleep, rest, and an Energy-restoration event.
- Shown in morning summaries, sleep-data connection states, restoration history, and rest-related messaging.
- Not shown as a skill icon or permanent second resource.

### Asset rules

The boot remains gold at every Energy level so it is always recognisable as the same resource. State is communicated through the number, surrounding ring or border, a text label, and colour as a redundant cue.

The moon must not display a second balance. It explains why the boot balance increased.

| Context | Primary asset | Example |
|---|---|---|
| Persistent status | Golden boot | `83/100` |
| Workout result | Golden boot | `-22 Energy` |
| Morning restoration | Moon, then boot | `+27 Energy · 61 -> 88` |
| Sleep-data connection | Moon | `Apple Health connected` |
| Energy history | Moon for restoration; boot for spending | `Sleep +27`, `Push workout -22` |

## Behavioural model

At its simplest:

```text
newEnergy = clamp(0, 100, currentEnergy - workoutCost + restoration)
```

This is a resource ledger rather than a score recalculated from scratch. Every change has a source, effective date, signed amount, and resulting balance. The user must be able to understand why the current number changed.

Energy cannot be banked above 100 and cannot become debt below 0. User-facing change amounts reflect the amount actually applied after clamping. For example, a night capable of restoring 27 points at a balance of 88 reports `+12 Energy` and a new balance of 100, not an unreconciled `+27`.

### Workouts spend Energy and use pre-workout Energy for XP

Every completed, supported workout produces a non-negative Energy cost. The cost is applied after the pre-workout balance has been captured, so a workout never reduces its own XP tier. This naturally means that after full recovery only the first workout receives **Fresh legs**, unless Energy returns to exactly `100` before a later workout begins.

Workout XP formula v1 applies one multiplier to the existing base workout XP. The input is the authoritative Energy balance immediately before the Hevy workout's `startedAt`, never its end balance and never the balance when a delayed webhook happens to arrive:

| Pre-workout Energy | History label | XP multiplier |
|---:|---|---:|
| `100` only | Fresh legs | `1.10x` |
| `30...99` | Normal Energy | `1.00x` |
| `10...29` | Low Energy | `0.75x` |
| `0...9` | Exhausted | `0.25x` |

These thresholds are exact. `99` is not Fresh legs, `30` is normal, `29` is Low Energy, `10` is Low Energy, and `9` is Exhausted. The multiplier changes only the XP awarded by that workout. It does not change its Energy cost, its recorded exercises or performance facts, rolling-best observations, drops, achievements, or whether the workout is accepted.

The asymmetry is deliberate. Fresh legs is a modest re-entry reward: reaching a full `100` generally means the user has taken time away from training, so the first session back receives a small habit-forming boost. Exhausted is intentionally a dramatic progression penalty below `10`, making recovery matter without turning Energy into a workout lockout. The intermediate `0.75x` tier warns earlier without making one low-Energy session feel pointless.

Energy can never prevent the user from starting or completing a workout. A workout at Energy `0` is still ingested, remains visible, spends as much of its requested cost as the lower clamp permits, and receives `25%` of its base XP when complete evidence is available.

The completed-workout outcome may report the change:

> Push workout complete
>
> 497 XP awarded · 452 base XP · Fresh legs 1.10x · 22 Energy spent
>
> Energy: 85 -> 63

If a planned workout has a trustworthy estimated cost, the UI may display it as an estimate. It must not imply a guarantee when the eventual workout duration or intensity is unknown.

### Rest restores Energy

Energy recovers over elapsed time. A rest day is mechanically meaningful because it contains restoration without a workout cost. It still earns no XP and does not pause or reset the existing skill-decay rules.

Sleep is the primary modifier of overnight restoration when authorised data is available. The recovery model favours understandable inputs. Version 1 uses:

1. Total time asleep.
2. Sleep continuity or time awake, when the samples support it.
3. One small, categorical Deep-sleep top-up when exact automatic stage data supports it.

Consistency relative to the user's recent sleep schedule remains a possible later formula-version input; it is not inferred or scored in version 1.

Ironroad must not present a clinical sleep score or imply that Apple Watch sleep stages diagnose recovery. Avoid false precision such as `82% quality` until the app has a transparent, validated definition that is useful to this user.

Every valid night restores some Energy. A short or interrupted night may restore less, but the interface must not frame it as failure or remove previously earned progress.

### Deep-sleep top-up

There is one canonical night bucket and one selected source for that night. The ordinary duration-and-continuity recovery is calculated first. If the selected, automatically recorded HealthKit source contains at least `90 minutes` (`5,400` unioned seconds) of exact `.asleepDeep` intervals in that same bucket, the app adds a separate visible top-up worth approximately ten percent of the base recovery:

```text
boostedRecovery = round(baseRecovery * 1.10)
deepTopUp = boostedRecovery - baseRecovery
```

Rounding is to the nearest whole Energy point with halves away from zero. A base recovery of `27` therefore remains a `+27` sleep event and gains a separate `+3 Deep sleep bonus` event. Both belong to the same canonical night; the top-up does not create a second night, a second sleep score, or a permanent resource.

Duplicate and overlapping automatic Deep intervals from the selected source are unioned rather than summed. Time that conflicts with exact automatic Core or REM intervals is not counted as unambiguous Deep sleep. Deep intervals from competing trackers are never combined. User-entered stages are ignored by the bonus calculation—they can neither add qualifying time nor subtract from automatic time. User-entered, unspecified-asleep, unknown future, or missing stage data, and automatic totals below `90 minutes`, receive the ordinary base recovery with no top-up and no penalty.

The product does not show a Deep percentage, trend, target streak, clinical quality score, or good/bad judgement. It may state the factual top-up and its source. If HealthKit later corrects or deletes samples, the base event and stable Deep-top-up event for that same bucket are reconciled, replaced, or removed and the Energy ledger is replayed.

### Missing sleep data

HealthKit access is optional. If permission is denied, no supported tracker is present, the watch was not worn, or the night's data is incomplete:

- passive time-based restoration still occurs;
- while Sleep recovery is switched off (from Energy rules v3), a standard 8-hour night (+24) is credited at 07:00 local time each morning;
- while it is on, the same standard night counts until Apple Health shows the first real one, and again once no real one has ended for 36 hours (see 27 December 2026, below). A shorter gap is not topped up;
- no Deep top-up is invented and no Energy is removed because data is missing;
- missing, stale, unavailable, or incomplete recovery evidence must never be interpreted as any applied Energy tier, including Fresh legs, Low Energy, or Exhausted; after the grace window the server finalises that workout at the neutral `1.00x` fallback;
- the app reports that no sleep contribution was available without repeatedly asking for permission;
- manual sleep entry is not required for the Energy system to function.

This ensures that connecting a tracker improves the fidelity of restoration rather than unlocking a mandatory source of progression.

An explicit user choice to leave sleep recovery disabled is different from an
enabled source that unexpectedly returns no usable sleep. With sleep disabled,
the complete workout-and-passive-rest ledger is authoritative and may produce
an Energy tier. From Energy rules v3, that ledger also credits a standard
8-hour night each morning while sleep recovery is disabled (Ollie, 14 Oct 2026:
"if there's no sleep toggled, it should assume a standard 8 hours flat"); see
`docs/superpowers/plans/2026-10-14-tf-energy-assumed-sleep.md`. With sleep enabled, a usable canonical asleep night must end no
more than `20 hours` before workout start; older, awake-only, failed, or
incomplete results keep the claim pending and can only reach the neutral
fallback. A workout from a stretch with no recorded sleep is the exception: it
waits until a standard night has been credited there, and until 19:00 that day
in case the real one is late, and is then claimed with that night counted. This `20-hour` bound is an evidence-freshness safety policy,
not a sleep recommendation or physiological score.

### Corrections and duplicate data

HealthKit sleep samples can arrive late, overlap, or be revised. The app must treat one night's sleep as one logical, idempotent contribution represented by its base row and optional Deep-top-up row:

- overlapping source samples must not double-count time asleep;
- a repeated background delivery must not restore Energy twice;
- an updated night replaces or adjusts the previous base contribution and Deep top-up by the difference;
- the history must retain enough explanation to reconcile the visible balance;
- timezone and day-boundary changes must not create a second restoration event for the same sleep interval.

Apple Watch, manually entered sleep, and third-party trackers can all write sleep analysis to HealthKit. The binding implementation selects one source per canonical night: automatic before user-entered, staged before unspecified, Apple Watch before other sources, then larger unioned duration and stable lexical key. Competing sources are never summed.

### Offline and delayed workout finalisation

The Hevy webhook and the iPhone do not share the same facts at the same instant: the server owns base workout scoring, while the iPhone owns the combined Energy ledger. Workout XP therefore uses two-phase finalisation. The server first records the immutable base score, workout trace, rolling-best observations, Energy debit, and a pending XP outcome exactly once. The cursor feed supplies a server-issued debit high-water mark. The iPhone later supplies a narrowly scoped, derived pre-workout Energy claim only after its server-scoped ledger has caught up through that mark, not merely through the target workout. In the terminal transaction, the server rejects the claim as stale if its current debit high-water mark has advanced; the phone must resynchronise or the neutral deadline remains available.

If the phone is offline, on the wrong server scope, behind the required workout cursor, unable to open its protected ledger, missing a valid workout start, or otherwise cannot provide complete evidence, the absence is never treated as a zero balance. The server waits for a bounded finalisation window and then records `Neutral XP · 1.00x · Energy evidence unavailable`. It does not fabricate a Normal Energy balance or label. For legacy timeout awards, a late claim cannot reduce an already finalised neutral award. Under cached scoring, a provisional full-XP award remains open for an Energy check for seven days from its start; complete evidence can lower XP, while a granted credit preserves every skill level already shown. The original result stays unchanged and the check appears separately. Workout history distinguishes an applied tier from this neutral fallback.

Finalisation is idempotent. A repeated Hevy webhook cannot create another base score or debit; an exact retry of the phone's claim is a no-op; a contradictory claim for an already finalised workout is rejected. The first terminal outcome wins a race between a valid phone claim and the neutral-timeout finaliser.

This write requires a distinct iPhone-only `APP_WRITE_API_KEY`. The existing `READ_API_KEY` remains read-only and may continue to be copied to the Watch; the write key never leaves the iPhone Keychain, never enters WatchConnectivity, and is not interchangeable with the Hevy webhook secret. The validated origin, two logically distinct app credentials, and connection generation are committed atomically in one device-only iPhone Keychain record so a failed or interrupted Settings save cannot persist new secrets beside an old origin. Without the separate write authority, Energy-aware XP remains pending and the deployed product must retain neutral XP rather than accepting an unauthenticated balance.

## Energy states

The initial presentation uses four descriptive bands. Thresholds are design defaults and may be calibrated, but labels must remain neutral.

| Energy | State | Meaning shown by the product |
|---:|---|---|
| `80...100` | Energized | Energy is high |
| `60...79` | Ready | Energy is in its normal range |
| `30...59` | Recovering | Energy is below its normal range |
| `0...29` | Low | Energy is low |

Do not use claims such as “peak performance,” “reduced performance,” or “high injury risk.” Energy is an app-derived game resource, not a medical assessment.

The app reports the state and its causes. In keeping with the established no-coaching boundary, it does not tell the user which muscle group to train, prescribe a deload, or direct them to skip a workout.

These descriptive HUD states are distinct from the workout-history XP labels. In particular, the v1 Fresh legs tier requires a balance of exactly `100`, not merely the `Energized` HUD band.

## Experience design

### Morning restoration moment

When the night's sleep data has settled, the moon appears as the source of restoration and visually transfers light into the golden boot's ring.

Recommended compact copy:

> **Energy restored**
>
> 7h 42m asleep · +27 Energy
>
> Energy: 61 -> 88

The duration line is omitted when restoration came only from elapsed time and no trustworthy sleep sample exists. The animation is short, skippable, and replaced by a static transition when Reduce Motion is enabled.

A morning notification is optional and separately configurable. The durable restoration event remains visible in the app whether or not the system delivers a notification.

### iPhone home screen

Energy is a prominent status card near the existing headline numbers, not a permanent navigation tab.

The collapsed card contains:

- golden boot;
- current balance, such as `88/100`;
- state label, such as `Energized`;
- latest material change, such as `Moon · +27 last night`.

Tapping the card opens the Energy detail screen. Energy should not displace Skills, Log, Stats, or Settings in primary navigation.

### Apple Watch

Energy appears as a compact golden-boot tile in the persistent status tray. The tile prioritises the whole-number balance; `/100` can be omitted at the smallest sizes.

The Watch experience should support:

- a HUD tile in the main app;
- a complication or widget showing the boot, balance, and state ring;
- a tap-through detail with the latest spend and restoration events;
- a short morning restoration presentation when the app is opened after new sleep data arrives.

Raw sleep samples do not need to move to the Watch merely to render the current balance. The phone can sync the derived Energy state and bounded event summaries.

### Energy detail screen

The detail screen explains rather than judges. It contains:

- the golden boot, current balance, and state;
- a simple recent-balance chart;
- a reverse-chronological ledger of workout costs and restoration events;
- a short “How Energy works” explanation;
- HealthKit connection status and a path to system permission guidance.

Example history:

| When | Event | Change | Balance |
|---|---|---:|---:|
| Today, 08:04 | Moon · 7h 42m asleep | `+27` | `88` |
| Yesterday, 18:31 | Boot · Push workout | `-22` | `61` |
| Yesterday, 08:11 | Moon · overnight recovery | `+24` | `83` |

## HealthKit integration

Sleep data is read on-device from HealthKit's `sleepAnalysis` category. HealthKit can represent time in bed and the awake, core, deep, REM, or unspecified-asleep states. The app can derive total time asleep and continuity from the sample intervals rather than trusting a single third-party “quality” number.

An observer query with HealthKit background delivery can tell the app that sleep samples changed. That notification is a prompt to query and reconcile the relevant samples; it does not itself contain the changed data and must not be treated as an exactly-once event.

Implementation must preserve the project's existing health-data boundary:

- raw sleep intervals, stages, sources, and HealthKit metadata remain on the user's devices;
- only the derived Energy balance and bounded presentation summaries may be shared with the Watch;
- the server may receive only the derived pre-workout Energy claim and its non-HealthKit freshness/version envelope for XP finalisation; it never receives sleep duration, Deep duration, stages, sources, sample identifiers, query anchors, or HealthKit metadata;
- request read access only when the user enables sleep-based recovery;
- the product remains useful when access is denied or later revoked;
- background delivery is best-effort, so opening the app must also reconcile missed changes.

Apple platform references:

- [Sleep analysis categories](https://developer.apple.com/documentation/healthkit/hkcategoryvaluesleepanalysis)
- [Reading data from HealthKit](https://developer.apple.com/documentation/healthkit/reading-data-from-healthkit)
- [Executing observer queries](https://developer.apple.com/documentation/healthkit/executing-observer-queries)
- [Enabling background delivery](https://developer.apple.com/documentation/healthkit/hkhealthstore/enablebackgrounddelivery%28for%3Afrequency%3Awithcompletion%3A%29)

## Product invariants

These are settled and must survive implementation:

1. The golden boot always means Energy; the moon always means sleep or restoration.
2. There is one Energy balance and no separate Sleep balance.
3. Sleep is not a skill and never appears in the skill grid.
4. Sleep, passive rest, and the Deep-sleep top-up never award skill XP directly; only completed-workout base XP is multiplied.
5. Workout XP v1 uses only the Energy balance immediately before `startedAt`: `100 -> 1.10x`, `30...99 -> 1.00x`, `10...29 -> 0.75x`, and `0...9 -> 0.25x`.
6. Energy never blocks a workout or causes a workout to be discarded, including at balance `0`.
7. Without a usable cached reading, new cached-path scores award provisional `1.00x` XP immediately. Later complete evidence can change XP within the seven-day check window, but the check preserves every level already shown and records its full signed effect separately. Unavailable evidence alone never applies a lower tier; legacy pending rows retain their neutral timeout.
8. There is one canonical event bucket per night. Exact automatic Deep sleep at or above `90 minutes` adds a separate rounded top-up in that bucket; manual or unavailable stage data is neutral.
9. A HealthKit update cannot restore the same base night or Deep top-up twice, and explicit corrections/deletions replace prior derived events.
10. Raw HealthKit sleep data remains on-device; the XP endpoint accepts only a derived balance and non-HealthKit version/freshness facts.
11. Energy language is descriptive, non-clinical, and consistent with the no-coaching product boundary.
12. State is never communicated by colour alone.
13. Reduce Motion and small Watch layouts receive equivalent information without depending on animation.
14. Webhook delivery, phone retries, timeout finalisation, and their races produce exactly one terminal XP outcome per workout.

## MVP sequence

### Phase 1 — Energy foundation

- Add the `0...100` Energy model and auditable change ledger.
- Define and calibrate workout-cost rules against representative lifting and cardio sessions.
- Add passive time-based restoration and correct clamping at both bounds.
- Add the golden-boot HUD treatment on iPhone and Apple Watch.
- Report Energy spent in completed-workout outcomes.

### Phase 2 — Sleep restoration

- Add optional HealthKit sleep-analysis permission and reconciliation.
- Define source selection, interval deduplication, night identity, and correction behaviour.
- Add sleep-adjusted overnight restoration.
- Add the same-night `90-minute` automatic Deep threshold and separate rounded ten-percent top-up.
- Add the moon asset, morning restoration card, and Energy-history entries.
- Sync the derived state to Apple Watch without syncing raw sleep samples.

### Phase 2B — Energy-aware workout XP

- Persist immutable base scoring and a pending Energy-XP outcome in the Hevy ingest transaction.
- Let the iPhone calculate the balance immediately before workout start only after its scoped Energy ledger is complete through a server-issued debit high-water mark, and revalidate that mark atomically when finalising.
- Add an iPhone-only authenticated claim route and keep its write credential off Apple Watch.
- Finalise exactly one v1 tier or the neutral unavailable-evidence fallback.
- Show the stored Fresh legs, Normal Energy, Low Energy, Exhausted, pending, or neutral-fallback outcome in workout history.

### Phase 3 — Personalisation and polish

- Calibrate restoration relative to the user's own sleep baseline rather than a universal ideal.
- Validate whether consistency and continuity improve the usefulness of the number.
- Add configurable morning notifications.
- Add widgets and Watch complications.
- Consider internal per-muscle fatigue only if it improves reporting without introducing coaching.

## Open calibration decisions

The product model is approved. The workout-XP v1 tier boundaries and multipliers, the `90-minute` Deep threshold, and its rounded `1.10x` top-up are binding. These remaining constants and technical policies need evidence before later formula versions become binding:

- workout-cost formula and maximum cost per session;
- passive restoration rate and maximum restoration per day;
- later-version calibration of sleep duration, consistency, and continuity;
- initial Energy value for a new installation;
- later-version calibration of descriptive HUD state thresholds;
- definition of a night across naps, split sleep, travel, and timezone changes;
- when a night's data is settled enough to present the morning restoration moment (decided 28 December 2026, below);
- the duration of the bounded server-side XP-finalisation window before neutral fallback.

### Decided 10 October 2026: Energy rules v2

TestFlight feedback of 8 October 2026 found a hard session barely dented Energy (a 54-minute Lower Body session cost 19) and passive recovery was too fast. Ollie settled these calibration decisions on 10 October 2026 (plan `docs/superpowers/plans/2026-10-10-tf-energy-balance-tuning.md`):

- **Workout cost (formula v2):** `round(110 x E / Eref)`, clamped to 2-150, where `E` is the workout's XP before equipment boosts, the level multiplier, muscle memory and Energy, and `Eref` is the median `E` of the player's previous Hevy sessions (the last 10 within 42 days). With fewer than 3 such sessions, or no effort XP, the v1 duration cost applies. The cost, `E` and `Eref` are stored with the debit and never recalculated.
- **Energy debt:** the balance may fall to `-25`. Debt is shown as the negative number in the decay colour on every Energy surface. The workout-XP tier table and multipliers are unchanged; any balance below 10, including debt, is Exhausted.
- **Passive restoration:** one point per six hours. Sleep restoration is unchanged.

These form `RecoveryEnergyRules` v2 beside the frozen v1. The server records the moment it switches as a dated rules epoch; every fact keeps the rules in force at its own time, so earlier workouts and balances are never recalculated. The iPhone build that understands v2 ships before the server switches.

### Decided 14 October 2026: rules v2's drain is undone (Energy rules v3)

Rules v2 cut the second day of a split routine to Exhausted x0.25 (Day 1 Upper cost 107, Day 2 Lower the next morning was paid a quarter), although a split trains different muscles each day so that a player can train daily without fatigue. Energy is one shared resource, not per skill or per muscle, so Ollie ruled on 14 October 2026 that it must not punish a split week:

- **Workout cost and passive restoration return to v1:** duration cost 8-35, one passive point per three hours. The `-25` floor stays but is rarely reached at these prices.
- **The two workouts priced under v2 (13 and 14 October) are re-priced at v1 and rescored**, as an explicit, recorded correction. This is the one exception to "earlier workouts are never recalculated", because the rules themselves were withdrawn.
- **With sleep recovery disabled, a standard 8-hour night (+24) is credited each morning.**
- Per-skill or per-muscle Energy remains possible future work.

Plan: `docs/superpowers/plans/2026-10-14-tf-energy-assumed-sleep.md`.

### Decided 27 December 2026: standard nights come back

With Sleep recovery on, a night the Watch did not record used to restore nothing but the slow rest, so a Watch that had stopped recording cost about 24 points a night. Asked whether standard nights should come back after about 36 hours without a real one, Ollie said "bring them back". A real night that arrives later takes the standard one's place. The accepted cost: a night on which the player really did not sleep, and nothing was recorded, counts as a normal one. The full rules are in `docs/superpowers/specs/2026-12-26-ipad-native-notes/two-devices.md`.

Mockup balances and workout costs such as `-22` or `83/100` remain illustrative. The documented `27 -> +3` Deep-top-up example and workout-XP v1 tier table are normative formula fixtures.

### Decided 28 December 2026: the morning moment

Built on iPhone, iPad and Apple Watch (`en-polish`; decision D55):

- **When:** from one hour after waking, the same hour after which two devices treat a night as whole. A standard night with Sleep recovery off has nothing on its way, so it shows at once. It shows until twelve hours after waking, and not once a workout has been paid for since.
- **Which nights:** every one that was measured, by the rules of 29 December below. A nap counts and stays in the list of changes, without a moment.
- **Once:** each device shows a night once. A night that is lengthened or replaced within six hours of being shown is the same night. The device remembers when it showed one, never when the player woke.
- **Where:** over the top of Home on iPhone and iPad, after a result; over the launcher on the Watch. It goes after six seconds, on a tap, or when the player leaves Home. Never over a workout.
- **The top-up:** a Deep sleep bonus has its own line, and the figures and the ring include it. After a poor night it is only in the title's figure.
- **The Watch:** the iPhone never sends how long the player slept, so the Watch shows the points alone. It waits for a copy of Energy sent after the night had settled, because an older one may hold half a night. The iPhone sends one new copy at its first look after that hour, even with nothing in it changed.
- **A device that follows another's Energy** has no night of its own to show, so it shows no moment.

### Decided 29 December 2026: the morning says how the night was

As first built, the moment came only after a night worth 12 points or more, and always said "Energy restored". Ollie, 28 December 2026: "I don't like how you're making these soft parenting decisions for me." So a loss is shown, and by how much (`en-morning-straight`). This replaces "a poor night should not feel like failed training" above for this moment. What a night pays has not changed.

| The night | Title | Under it |
|---|---|---|
| Restored Energy | Energy restored | 7h 42m asleep · +27 Energy |
| Worth under three quarters of the player's usual night, or under 12 points | A poor night: 4 Energy | 1h 20m asleep; A usual night gives you 26 |
| Good, into full Energy | Energy already full | 7h 42m asleep · +0 Energy |
| Sleep recovery on, and Apple Health has shown no sleep | No sleep recorded | Last night · +0 Energy, or Standard night · +24 Energy once those count again |

- **A usual night** is the middle one of the player's last 14 measured nights. Before there are five, the line says "A standard night gives 24", and a night is judged against that.
- **No comfort and no advice.** The figures are all it says.
- **A missing measurement is never called a poor night.** "No sleep recorded" shows from 26 hours after the last recorded sleep ended, but not before 08:00, until 36 hours, when standard nights count again. It shows only after a read of Apple Health that worked. If the night turns up later, it still gets its own moment.
- **Naps:** a sleep worth under 12 points that ended at noon or later, or within 12 hours of another, is not a night. Outside the UK the row that ends at 12:00 UTC can cut a night in two, so a night with two rows is never called poor.
- **The Watch** holds too few nights to know a usual one, so the iPhone sends that figure (`usualNight`), in points and never in hours.
- **Levels lost** are not in it. They have a page of their own (`sh-level-lost`). When several things are due as the app opens, the order is the morning, a level lost, a visitor, a finished diary. It is written once, in `OpeningMoment`.

The morning notification and measuring a night's Energy against the player's usual sleep are not built. They are questions 58 and 59 in the [questions for Ollie](2026-12-22-questions-for-ollie.md).

## Acceptance criteria for the finished feature

- After a completed workout is ingested, the Energy balance decreases once and the event appears in history.
- After authorised sleep data arrives, Energy increases once and the morning presentation uses the moon as its source icon.
- Reprocessing the same workout or sleep samples leaves the balance unchanged.
- An automatic selected source with exactly `90 minutes` of unioned, unambiguous HealthKit Deep sleep adds a separate rounded top-up; `89m59s`, manual data, and unavailable stage data do not.
- Correcting or deleting a sleep sample reconciles the base restoration and any same-bucket Deep top-up, then replays the ledger without duplicating the night.
- With sleep permission denied, Energy continues to recover passively and all workout/XP functionality remains intact.
- A workout beginning at exactly `100` Energy finalises at Fresh legs `1.10x`; a later workout naturally uses its lower pre-start balance after the first cost.
- Exact XP boundaries are honoured at `100`, `99`, `30`, `29`, `10`, `9`, and `0`.
- A workout begun at zero Energy is still accepted and finalises at Exhausted `0.25x` when complete evidence is available.
- Without a usable cached reading, cached-path scoring awards provisional `1.00x`; a later complete Energy check may correct XP with the level floor. Missing or unavailable evidence itself never means Low Energy or Exhausted; legacy rows keep their neutral fallback.
- A phone that has seen the target workout but has not reached the server's debit high-water mark cannot submit an applied tier.
- A repeated webhook, repeated phone claim, or claim/timeout race leaves one base workout, one Energy debit, and one terminal XP outcome.
- Workout history shows the server-stored pre-workout tier and distinguishes an applied tier from neutral unavailable evidence.
- iPhone and Apple Watch show the same derived balance after sync.
- VoiceOver communicates the resource name, balance, state, and latest change without relying on iconography or colour.
- No surface describes Energy as a diagnosis, predicts injury, or instructs the user what to train.
