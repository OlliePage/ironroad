# Intent-only combat

2026-09-08 · Binding USER decision: “yes adopt intent-only” (AD-019).

This amends decision 36's numeric telegraph, the fight art brief and any earlier
exact-incoming-damage requirement. It changes presentation and bestiary
information, **not** the combat RNG, balance, draw order or damage formula.

## Before an enemy acts

Show its wound-up pose and an always-readable attack-kind icon/accessible
label (heavy attack, guard, etc.). Show a move name/gloss only when the existing
compendium reveal rules allow it. Do not show predicted damage, a numeric
range, a precomputed roll or an exact incoming-HP preview, including in
VoiceOver labels/tooltips. No timing challenge: intent remains visible while
the player chooses. “HAMMERFALL” is a learned name, not an early reveal.

After the strike resolves, show actual damage, Block absorption, MISS or CRIT
from the resolved event. Health, player card power/costs, and the stated Flee
chance remain numeric. Intent-only is not a ban on useful numbers elsewhere.

## Bestiary Max Hit

Within the existing reveal policy, explain **Max Hit** as the move's maximum
single-hit damage under stated baseline conditions, including a possible crit,
before the player's defence and Block. Show the creature ceiling and per-move
ceilings where learned. Label conditional buffs/multi-hit totals separately;
do not present a normal hit as an absolute ceiling.

The registry's `maxHit` is currently an offensive scaling stat, not this damage
ceiling. Implement the ceiling as a pure calculation shared with the engine's
damage arithmetic and integer rounding, under a named rules version. It must
not consume random draws or sample/peek at the pending attack. Tests enumerate
variance endpoints and crit/non-crit cases against actual resolved damage.
For illustration only, current default Anvil Hammerfall (power 14, scaling
stat 34) has an unmitigated normal maximum of 28 and critical maximum of 42;
do not hard-code either into UI or content.

## Acceptance and scope

- `fi-telegraph`: known/unknown move states, attack kinds, no incoming numeric
  damage or accessibility leak; icon and text remain without colour/motion.
- `fi-bestiary-max-hit`: shared ceiling arithmetic, reveal gates, crit and
  rounding coverage, conditional/multi-hit labels, no RNG consumption.
- `fi-stage-motion`: actual damage appears at resolved contact, never on the
  pre-action badge; interrupted animation cannot reroll or apply damage twice.
- Preserve existing seeded replay fingerprints and hit → variance → crit draw
  order. Current variation/misses/crits already provide uncertainty. A wider
  OSRS-like roll range or altered crit rate requires a separate balance decision.

The corrected [fight anchor](../../design/style/fight.png) removes only the
old “28” intent prediction. See the [visual standard](../art/visual-standard.md)
for stage composition and motion requirements.
