# Hit points from lifting and body mass (fi-hit-points)

Approved by Ollie, 14 October 2026, in the session that built it.

## What changes for the player

Maximum hit points, shown as the heart on the resource bar and used by every new fight, come from the lifting skills and body weight instead of fitness level:

    hitPoints = 20 + floor(4 × mean(lifting) × √(bodyMass / 80 kg))

- **mean(lifting)** is the mean of the eleven lifting skills, the same integer mean `maxHit` already uses.
- **bodyMass** is the seven-day rolling average (decision 35), held between 40 and 160 kg. It is the same figure the XP formula uses, falling back to the server's configured body mass when the player has never weighed in. Where no body-weight store exists at all (previews built on the phone, tests), the 80 kg reference is used, which makes the weight factor exactly 1.
- Fitness level reads nothing in combat (decision 19).

Decision 19 settles the inputs. The shape and the constants 20 and 4 are Assumption A7. They were inherited from the per-fitness-level formula and kept after the balance check below.

## Balance check

`docs/superpowers/specs/2026-10-14-fi-hit-points-balance.md` has the full tables. In summary:

- A player with every skill at the same level, weighing 80 kg, has exactly today's hit points at every level.
- Lifting-focused players get about 1.4 to 1.5 times today's hit points and survive about 40% more enemy turns. Cardio-focused players get 0.6 to 0.8 times and survive about 35% fewer, while keeping their Stamina, Flee and defence. This is decision 19's intent: muscle absorbs damage, and cardio buys Stamina and escape.
- Body weight moves hit points by about −13% at 60 kg and +22% at 120 kg.

The checker's alternative, blending cardio back into hit points, was not taken because it reverses decision 19.

## How it is built

- **Fight rules v5.** This is `CombatRules.v4` plus `hitPointsFromLiftingAndMass`. v2 to v4 stay frozen, so a fight already open keeps the hit points it was opened with (they live in its snapshot), and a phone that can only play v4 is still served v4. `default` becomes v5. The phone already announces `CombatRules.default.schemaVersion` as the newest rules it can play, so a build carrying this change asks for v5 with no other edit.
- **`CombatStatistics.project`** takes `bodyMassKilograms: Double?` and applies the formula under v5 only.
- **Server.** Fight open and preview, and `/watch/character`, which feeds the resource bar's heart, read the player's body-mass state and pass its average through. `FightStore.open` and `preview` gain the parameter beside `levelsBySkill`.
- **Release log.** "Hit points now come from your lifting and body weight."

## Tests

- v5 reproduces today's hit points for uniform levels at 80 kg.
- The worked figures: mean lifting 50 at 60, 80 and 120 kg gives 193, 220 and 264, and mean lifting 1 at 80 kg gives 24.
- Body mass is clamped at 40 and 160 kg, and a missing body mass reads as 80 kg.
- v4 and earlier ignore body mass and keep the fitness formula.
- Under v5, cardio levels no longer move hit points.
- `forClient` serves v5 only to a phone that says it can play v5.
- Fight open and `/watch/character` use the stored body-mass average.
