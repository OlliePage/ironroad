# Hit-point change: fight impact analysis (14 Oct 2026)

Model: a pure Python re-implementation of the engine's damage rules, by exact enumeration (kept outside the repository). Sources read: `Sources/IronroadCore` on master, 14 Oct 2026.

## Rules read (file:line)
- Old HP: CombatStatistics.swift:67 `baseHitPoints(20) + hitPointsPerFitnessLevel(4) * fitness`; fitness = HeadlineNumbers.legacyCombatLevel (HeadlineNumbers.swift:53-66) = floor(0.5*((mean lifting + min lifting)/2) + 0.4*mean(endurance,conditioning) + 0.1*mean(flexibility,prayer)). Constants CombatRules.swift (defaults 20 / 4, shared by v2, v3, v4).
- Player defence = mean(endurance, flexibility), integer division (CombatStatistics.swift:63). Eleven lifting skills (Skill.swift, 11 cases).
- Enemy hit chance = clamp(70 + (enemy accuracy - player defence), 10, 95) percent (FightState.swift:451-455). Crit chance = min(30, 5 + accuracy/5) (DamageArithmetic.swift:21-27).
- Enemy damage on a hit (DamageArithmetic.swift:44-56): power*(100 + 3*enemyMaxHit)/100, then * variance (uniform 85..100 percent), * 1.5 on a crit, then * 100/(100 + defence + armour), minimum 1. Block subtracts afterwards (FightState.swift:405); assumed not used. Armour assumed 0 (conservative for HP; armour would only lengthen fights equally old and new).
- Move choice (FightState.swift:367-382): uniform = 50/50; cycle = alternate; heaviestEvery(n) = heavy move every nth turn, the other move otherwise. Enemy acts every turn. Stagger ignored.
- Species (SpeciesRegistry.swift): no level-to-tier mapping exists in the engine; WildEncounter.swift:21 uses the region's tier as a ceiling. I assumed level under 25 meets tier 1, 25-59 tier 2, 60+ tier 3 [ASSUMPTION]. Tier-1 lesser: Moor Bandit (maxHit 8, acc 14, moves Cut 6 / Lunge 9, uniform), Bog Zombie (14, 6, 7/11, cycle), Grove Sprite (6, 9, 5/8, uniform). Tier 2: Quarry Ghoul, Dark Wizard, Fell Wolf. Tier 3: Iron Golem, Drowned Knight, Hart Stalker. Bosses also in the registry.

Expected enemy damage per turn (no Block) against defence 0 / 10 / 25 / 50 / 99:
Moor Bandit 6.8/5.2/3.6/1.8/0.4; Bog Zombie 8.3/6.2/4.3/1.8/0.5; Grove Sprite 4.8/3.5/2.5/1.0/0.3; Quarry Ghoul 18.4/14.4/10.1/4.9/1.1; Fell Wolf 19.1/15.0/10.8/5.7/1.0; Iron Golem 33.4/26.8/19.1/9.8/1.8; Drowned Knight 37.5/30.5/22.1/11.9/1.9; Hart Stalker 33.5/30.0/23.1/13.4/1.7.

## New HP
floor(20 + 4 * meanLifting * sqrt(clamp(bodyMass,40,160)/80)). At 80 kg this equals old HP exactly for the balanced profile (legacy fitness = L when every skill is L). Mass multiplier: 60 kg 0.866, 100 kg 1.118, 120 kg 1.225.

## Results (turns to KO = exact expected enemy turns; species = first listed per level band)
Balanced (all skills L):
| L | mass | old HP | new HP | ratio | turns old -> new vs Moor Bandit / Quarry Ghoul / Iron Golem |
|---|---|---|---|---|---|
| 1 | 60/80+ | 24 | 23/24 | 0.96/1.00 | bandit 4.7 -> 4.4 / 4.7 |
| 10 | 60 | 60 | 54 | 0.90 | bandit 12.1 -> 10.9 |
| 10 | 100 / 120 | 60 | 64 / 68 | 1.07 / 1.13 | bandit 12.1 -> 12.9 / 13.6 |
| 25 | 60 / 120 | 120 | 106 / 142 | 0.88 / 1.18 | ghoul 12.8 -> 11.5 / 15.0 |
| 50 | 60 / 100 / 120 | 220 | 193 / 243 / 264 | 0.88 / 1.10 / 1.20 | ghoul 46.9 -> 41.4 / 51.7 / 56.0 |
| 75 | 60 / 120 | 320 | 279 / 387 | 0.87 / 1.21 | golem 106 -> 93 / 128 |
| 99 | 60 / 120 | 416 | 362 / 504 | 0.87 / 1.21 | golem 232 -> 203 / 280 |
(80 kg: identical to today at every level.)

Lifting-heavy (lifting L, others L/3):
| L | old HP | new HP at 60/80/100/120 kg | ratio at 80 kg | turns old -> new (80 kg) |
|---|---|---|---|---|
| 10 | 44 | 54/60/64/68 | 1.36 | bandit 8.2 -> 11.0 |
| 25 | 84 | 106/120/131/142 | 1.43 | ghoul 6.4 -> 8.8 |
| 50 | 152 | 193/220/243/264 | 1.45 | ghoul 13.0 -> 18.4 |
| 75 | 220 | 279/320/355/387 | 1.45 | golem 12.4 -> 17.7 |
| 99 | 284 | 362/416/462/504 | 1.46 | golem 19.1 -> 27.6 |
Ratio range across masses 1.23 (60 kg, L10) to 1.77 (120 kg, L99).

Cardio-heavy (cardio L, lifting and passives L/3):
| L | old HP | new HP at 60/80/100/120 kg | ratio at 80 kg | turns old -> new (80 kg) |
|---|---|---|---|---|
| 10 | 40 | 30/32/33/34 | 0.80 | bandit 7.8 -> 6.4 |
| 25 | 76 | 47/52/55/59 | 0.68 | ghoul 7.0 -> 4.8 |
| 50 | 136 | 75/84/91/98 | 0.62 | ghoul 17.8 -> 11.4 |
| 75 | 200 | 106/120/131/142 | 0.60 | golem 21.8 -> 13.6 |
| 99 | 256 | 134/152/167/181 | 0.59 | golem 51.0 -> 31.1 |
Ratio range 0.52 (60 kg, L99) to 0.85 (120 kg, L10). Defence (endurance+flexibility) is unchanged by the proposal, so these players keep their mitigation.

Level-1 players are barely affected (24 HP either way; 23 at 60 kg). Tier-1 monsters hit for 5-9 against a 24 HP level-1 player, so a first fight lasts 4-7 turns regardless.

## Verdict
Fights do not change for a balanced 80 kg player (old and new HP are identical at every level). Everything else moves because the new formula counts only lifting and ignores cardio and passive skills, which currently contribute 50% of fitness weight outside the lifting mix. A lifting-heavy player gets about 1.4-1.5x today's HP at 80 kg (fights last 40-45% more turns); a cardio-heavy player loses 20-40% of HP at 80 kg (down to 0.52 at 60 kg, level 99), surviving about 35-40% fewer enemy turns. Body mass adds a second, independent swing of -13% (60 kg) to +22% (120 kg) with the square-root curve: heavier players get easier fights, lighter harder, which at 60 kg pushes even a balanced player to 0.87-0.90. So: easier for lifters and heavy players, harder for cardio-focused and light players, neutral for balanced 80 kg players. Net effect depends on the player base; since this is a fitness RPG where players mostly lift, expect fights to be easier on average.

## Constants
Base 20 / perLevel 4 are not badly off: with the new formula the balanced 80 kg curve matches today exactly, so no retune is needed for that anchor. The residual problems are structural, not constants: (1) mass exponent 0.5 exceeds the +/-10% band at 60 kg (0.866) and 120 kg (1.225); exponent 0.25 gives 60 kg 0.931, 100 kg 1.057, 120 kg 1.107, all within +/-11% (clamp 40-160 gives 0.84-1.19 at the extremes); exponent 0.35 gives 0.904 / 1.081 / 1.152. (2) Cardio-heavy and lifting-heavy divergence is caused by dropping cardio from the formula; to keep a balanced player unchanged while narrowing it, use meanLifting for the lifting share only, e.g. fitness' = floor(0.6*meanLifting + 0.4*cardioMean) then multiply by the mass factor: cardio-heavy at L99, 80 kg would be 0.6*33 + 0.4*99 = 59 -> 256 HP (same as today) and a lifting-heavy one 0.6*99 + 0.4*33 = 72 -> 308 HP (about 1.08x). That, plus exponent 0.25, keeps every profile at 80 kg within about 10% of today's HP.
