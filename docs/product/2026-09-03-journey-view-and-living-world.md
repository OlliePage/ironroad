# Journey View and the Living World — Product Design

**Date:** 2026-09-03

**Status:** Proposed. Supersedes the **Interface** section and the bird's-eye map
framing of `docs/product/2026-09-02-world-map-and-journey-progression.md`. That
document's mechanics — Move Points, legs, the spend log, the reveal requirement,
the ledger-projection rule and the Watch exclusion — all still stand and are not
reopened here. Nothing here overrides `ironroad-app-spec.md`.

**Related:** `docs/superpowers/specs/2026-09-03-avatar-asset-pipeline-design.md`,
whose 85 px budget and 2D compositor are made obsolete by this document; its
spec/manifest/fingerprint discipline is not.

## Summary

The map stops being a chart you read and becomes a place you live in. The
character stops being a marker and becomes the point.

Three things follow from that. The app opens on a **close view of your character
walking a road**, not on a top-down plate. Route choice moves to a **parchment map
you consult**, a diegetic object rather than a camera position. And the world
itself is **generated from what you actually trained**, so a swimmer's Ironroad
does not look like a lifter's.

The character grows with you. It starts scrawny and fills out as real training
accumulates, wears the eleven equipment slots the app already defines, and carries
an aura that grows with prayer.

## What changed, and why

The previous design put one camera on a single painted plate and asked it to do
two incompatible jobs: show enough route to make a spending decision real, and be
the stage where the character lives. Those want opposite distances. Every
constraint that has bitten — a 96 px avatar, a 132 pt strip that the figure fills,
zoom that breaks the reveal radius — came from that collision rather than from any
fact about maps.

Splitting the jobs dissolves all of them at once.

## The two surfaces

### Journey view — home

A close follow-camera behind the character, at a low three-quarter angle, with the
road receding up the screen. Portrait, because the phone is portrait: a side
elevation wants width and would letterbox.

The character is large enough that a cloak, a pet and a gesture all read. This is
where the app opens, where it sits while you are doing anything else, and where
travel is watched.

Two properties of this camera that the bird's-eye did not have. Perspective gives
route visibility away for free — a receding road shows the horizon, which is more
distance than a flat overhead window ever showed. And it is the only angle at
which the character is worth looking at.

### Route map — consulted

A parchment chart, opened as an object in the fiction rather than reached by
pulling the camera back. It carries route choice: legs, branches, node kinds, the
reveal radius.

This is what makes the reveal requirement easy again. A chart can show three legs
and every branch inside them trivially, because it is a diagram and not a camera.
The world view no longer has to satisfy it.

The two need not share an orientation. The chart runs bottom-to-top as the concept
plates draw it; the world runs however it runs.

## The character

### Growth

The avatar starts scrawny, pale and unequipped, and fills out as real training
accumulates — the Fable arc, and the oldest satisfying structure in games. The
difference here is that the levelling is real.

Five axes, all derived from data the skill grid already produces. No new tracking.

| Axis | Driven by | Reads as |
|---|---|---|
| **Mass** | Mean of the ten lifting skills | Broader, thicker silhouette |
| **Leanness** | Endurance + Conditioning | Definition |
| **Proportion** | Upper six vs lower four lifting skills | Leg day, or the lack of it |
| **Bearing** | Core + Flexibility | How upright the character stands |
| **Weathering** | Endurance | Pallor giving way to sun and wind |

Mass shares its input with **max hit**, which the world map doc already defines as
the mean of the lifting levels. The avatar therefore looks as strong as it hits,
for nothing.

The proportion axis is the one worth protecting in review. A character visibly
top-heavy after eight months of skipped legs is specific, earned, true, and a joke
the gym already tells about itself. It is this product's version of Fable's horns.

**Make the starting state read as eager and unequipped, not unwell.** Low-level
Luke Skywalker, not a before-photo. Same arc, better character design.

### Growth uses peak XP, never current

Skills decay. The body does not.

`ironroad-app-spec.md` already sets this precedent for pets: *"Use peak XP for the
skill, not current, so atrophy never rolls back your progress."* The same spec
warns that decay messaging must not be a telling-off — *"A message saying endurance
drops to 58 in two days is actionable; one saying it already dropped is just a
telling-off."* An avatar that visibly shrinks is a permanent, visible telling-off.

It is also physiologically defensible. Muscle memory is real; nobody returns to an
untrained baseline.

Combat statistics continue to follow **current** levels, so decay keeps its teeth
exactly where the existing design put them. The body simply does not un-happen.

### Prayer is light, not mass

Prayer is the one skill with no physique expression — meditation does not show in a
body. It gets an **aura** instead, growing with level.

The glow already exists. `WorldMapAvatarMarker` draws a gold ellipse at the feet,
and its own comment explains why: it "is what separates the avatar from the scenery
at map scale." Prayer driving it turns a UI affordance into something diegetic — the
character's spirit, which happens to still do the marker's job.

**The glow keeps a floor.** It never falls below the readability threshold it serves
today, because a low-prayer character must not be harder to find than a high-prayer
one. Prayer grows it beyond that floor; everything above the floor is expression.

The escalation: a pool of light at the feet, then a rim-light catching the
silhouette, then motes and a visible aura, then light that falls on the ground and
props nearby. It is at its most striking at night and in weather, and it is the only
growth axis legible at any distance — mass needs the close view, an aura shows up
even in a strip of map.

### Equipment

`PhoneWornSlot` already defines eleven slots: head, cape, neck, ammunition, weapon,
body, shield, legs, hands, feet, ring. Eight of them change the silhouette at journey
distance.

Note the gap between intent and implementation: `EquipmentSlot` in `IronroadCore` has
one case, `weapon`, and one item. The eleven-slot interface is drawn over a stub.

### Gait

How the character walks is itself an axis, and nearly free once the character is a
rig: a heavy lifter carries weight through the hips with a shorter stride, a runner
is light and quick. Never announced, noticed in month three.

## The living world

The skill grid is fifteen skills with XP. That vector is already produced, and it is
the input to world generation.

A swimmer sees coasts, flooded causeways, rain on stone. A lifter sees quarries,
basalt, forge-light and weight. High prayer brings groves, shrines, still water and
dawn mist. The traversal verbs in the world map doc already imply these landscapes —
"walk on water", "climb", "cross a moor with nowhere to stop." Half the terrain
vocabulary is written.

Ranked by expression per unit of work:

- **Weather and light.** The most expressive, because it recolours everything
  already built. Same terrain, different world.
- **Music.** Percussion and weight for the lifter, drones and space for prayer,
  tempo for the runner.
- **Terrain and props.** Biome selection, prop tables, wildlife.
- **Landmark names.** Places carrying the history that produced them.
- **NPCs.** A smith visibly impressed by your hammer is good, and it is Fable. A
  shopkeeper disappointed in your programme is merely tacky.

### It is never announced

No notification, no copy, no unlock toast. Not as a safety rule — because **the
delight dies the moment it is explained.** "You've unlocked the coral biome for
swimming" turns a secret into a chore. Fable never told you the horns were coming;
you looked in a mirror one day and there they were. Noticing it yourself is the
entire pleasure.

### Variety is not a hierarchy

Some biomes will appeal more than others, and that is personal preference, exactly as
it is in No Man's Sky. An earlier draft of this design tried to forbid any biome from
being cooler than another, which would have forbidden variety itself. Discarded.

The narrow thing that survives is the spec's own line — the app never issues an
instruction — and it survives because of what Ironroad is, not because a cosmetic
feature would move anybody's training.

## Combat

The world map doc already defines three statistics: **max hit** from the lifting
levels, **accuracy** from core, forearms and conditioning, **defence** from endurance
and flexibility, with prayer extending a per-region blessing. That architecture is
kept.

**Moves** are its natural extension rather than a new system:

| Group | Move |
|---|---|
| Defence high | Parry, evade |
| Accuracy high | Precise strike, crit chains |
| Max hit high | Heavy blow, stagger |
| Prayer | The blessing, already specified |

**Bosses differ by profile, never by requirement.** An armoured boss shrugs off raw
power and folds to accuracy; a fast one punishes low defence. Whatever you have
trained, some bosses suit you and some are a grind — variety, not a gate. The long way
round is always available: more attempts, or a blessing.

## What this requires

### The character must be authored in 3D

Not for animation quality. For combinatorics.

Continuous body composition across five axes, multiplied by eleven equipment slots, is
impossible as 2D sprites — every body shape against every garment against every frame,
and the moment body shape is continuous rather than tiered the set is infinite.

With a rig it is standard practice: body composition is blend shapes on the skeleton,
and armour is skinned to the same skeleton so it deforms with the body. Fitting armour
across body shapes is real work — it is the classic MMO problem — but it is solved
work with known technique, against an impossibility.

Sprites may still be **baked** from that rig for shipping, as Dead Cells does. The
authoring medium is what this section fixes, not the shipping format.

### The world must be composed procedurally

A world generated from a skill vector cannot be hand-painted, because there is no
fixed set of plates to paint. But the concept art is beautiful precisely because it is
*composed* — framing pines, layered depth, a focal landmark on the vanishing point —
and a freely scrolling camera destroys composition.

The resolution is to write a composer rather than abandon composition: place the
framing trees, choose the focal landmark, layer the depth bands. This is what
world-of-claudecraft does — terrain, water, weather, sky and town layouts "generated at
runtime from the sim's own data."

## Still binding from the previous design

Move Points and their derivation. Legs and their cost. The append-only spend log. The
requirement to reveal at least three legs and every branch inside them, now carried by
the route map. The rule that the map is a projection over the ledger and never a source
of truth. Apple Watch never renders the map.

## Open questions

- Whether the boss encounter is a third surface or the journey view at a different
  camera. The previous design wants it "front-facing and full-bleed", which the journey
  camera cannot do.
- Where pets sit between the fifteen-pet collection the spec defines and the single
  companion walking beside the character.
- Whether regions persist and reopen, or archive and regenerate — reopened here because
  a generated world changes the answer.
- How armour is authored so it fits across the full range of body composition.
- Whether the journey view scrolls continuously or moves through composed vistas. The
  composer above makes continuous scrolling viable, but it is not yet proven.
