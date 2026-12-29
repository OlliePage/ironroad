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

> **Amended 2026-09-06 (grill decisions 33, 37).** The close view described
> below is one of two rendering treatments on the same live RealityKit
> geometry: the open world's perspective follow-camera, with hourly dynamic
> light, weather and cloth simulation, against the fight's orthographic,
> flat, heavily outlined card. Both are driven by the same fifteen levels and
> eleven worn items; nothing about the character is stored (decision 37). The
> world the character walks through is generated from the last ninety days
> of XP by skill, not lifetime totals, so a maxed grid still has shape and a
> season of different training visibly changes what appears (decision 33).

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

**Built 29 December 2026 (`wd-route-map`), behind the closed world.** The chart lies folded at the edge of the
3D road and opens nowhere else. The Lowlands have their painted chart. A later region is on bare paper, with its
road, stops and short cuts drawn on it, until there is a chart composed for its kind of country
(`wd-region-charts`). A way is chosen on it and walked on the road.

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

### Growth follows current level, and so does loss

Skills decay. So does the body.

Driving the build from peak XP so the avatar never shrinks was considered and
rejected. A visual that can only ratchet upward stops carrying information — it says
*you once trained*, not *you train*. Someone who reaches 70 strength, takes a year
off, decays to level 1 and still looks carved has been paid permanently for temporary
work, and the mirror this whole design rests on is broken.

`ironroad-app-spec.md` settles this in principle already: *"Unlike RuneScape, levels
fall. Standing still requires work, which is the whole point."* An avatar exempt from
that is an avatar exempt from the point.

### Muscle memory is a bonus, not an exemption

Muscle memory is real, but it is not what an unshrinking avatar models. Retained
myonuclei make lost tissue **faster to regain**; they do not preserve it. The mechanic
therefore belongs on the way back up, not on the way down.

**This mechanic already exists and needs nothing built.** `ironroad-app-spec.md`
specifies it under Atrophy: *"XP earned toward a level you've previously held pays 2×
until you're back at peak. This isn't a sop — retained myonuclei mean regaining lost
mass and strength genuinely is faster than building it the first time."* Same
reasoning, already binding, already calibrated.

What this design adds is only the connection. Because the body now follows current
level rather than peak, that existing 2× is what brings the physique back — a lapsed
user regains the look at twice the rate they earned it. The mechanic was always there;
tying the body to current level is what gives it something visible to do.

It would be worth naming the bonus in the interface where it applies, since this is the
rare case where the honest mechanic and the encouraging one are the same thing.

### Trophies keep what the body loses

The division that falls out is clean, and the spec already runs it:

| | Follows | Why |
|---|---|---|
| Body composition, aura | **Current level** | It is a mirror. A mirror that lags is broken |
| Skillcapes, pets | **Peak** | An achievement records that a thing was done |

*"Pets are never lost to decay either"*, and pet progress already reads peak XP.
Skillcapes join the pets. The body joins the levels.

Combat statistics follow current levels, as the world map doc already has them.

### Skillcapes

Ninety-nine is the cap, and OSRS's answer to reaching it is lore rather than
invention: a cape per skill. Fifteen skills, fifteen skillcapes, worn in the cape slot
the app already defines.

They earn the place on their own merits. A cape is the largest silhouette element at
journey distance and the thing that moves most in wind and motion — it is legible from
much further away than any body axis, including from the route map.

Wearing one is a choice rather than an accumulation: there is one cape slot, and a
skillcape in it means no other cape. Four skills at 99 does not make a character four
times as decorated.

**Not every skill needs a second mark.** Prayer's halo is a favourite child, and that
asymmetry is fine — OSRS is itself uneven about which achievements get something
extra. Fifteen bespoke capstone visuals would be invention for its own sake; fifteen
capes plus one halo is a system with a favourite.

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

### The halo

At the top of that escalation the diffuse aura resolves into a **halo**. A definite
form is a better endpoint than a glow that simply keeps growing, and it gives the
one skill with no physique expression a "you have arrived" moment that the body axes
get for free.

**Emergent, never an item.** OSRS halos are loot, wearable by a player with no prayer
at all. That would be hollow here, where the entire thesis is that the character is
fed by real training. A halo earned by meditating means something; one that dropped
from a chest is a hat. Consequence, not reward — the same framing as Fable's horns.

**A helmet hides it.** This is the point that makes it interesting rather than
additive: occupying the head slot covers the halo, so every time you gear up you
choose between showing your helm and showing what you have become. That is precisely
the kind of trade-off a wardrobe needs to be more than an accumulation.

**Form: a nimbus, not a ring.** A bright golden hoop belongs to Fable's storybook
register and would fight this world's basalt and overcast. The Byzantine nimbus — a
flat gold disc behind the head — is iconographically older, sits properly in a dark
register, and is also the correct technical choice: a three-dimensional torus seen
from a low camera behind the character foreshortens to a thin ellipse and clips
through the skull, failing at exactly the angle this design uses. A billboarded disc
faces camera always and reads at any distance.

**The halo can be lost. The prayer cape cannot.** The aura tracks current level like
the body does, so it dims and recedes if prayer decays — it is a mirror, and it says
what you are. The cape is a trophy and says what you did. Between them a lapsed
99-prayer character carries the record of having arrived while no longer glowing with
it, which is exactly the right pair of statements to make about someone who stopped.

Like everything else here, it is never announced. It is on your own character; you
will notice.

### Equipment

`PhoneWornSlot` already defines eleven slots: head, cape, neck, ammunition, weapon,
body, shield, legs, hands, feet, ring. Eight of them change the silhouette at journey
distance.

Note the gap between intent and implementation: `EquipmentSlot` in `IronroadCore` has
one case, `weapon`, and one item. The eleven-slot interface is drawn over a stub.

### Armour is moulded to the physique

Garments are bound to the **same skeleton and the same blend shapes as the body**, so
they deform with it. A scrawny character and a heavily trained one wearing the same
white tunic do not look alike, in exactly the way they would not in life.

This resolves what would otherwise be the design's worst tension: armour does not hide
the growth arc, it **transmits** it. Cloth arguably transmits it better than bare skin,
because drape and strain give shadow and fold cues that read at distance where flat
skin tone does not.

Two consequences worth designing for rather than discovering:

**Identical gear looks different on different characters.** Fashionscape becomes
personal rather than a uniform. Note the limit, though: the spec is explicit that
Ironroad *"serves one person today"* with no accounts, no sharing, and none planned.
The audience for a character's appearance is the person who trained it. That is a
real reason to care — single-player games have always worked this way — but it is a
smaller claim than the social one, and this design should not lean on an audience that
does not exist.

**Early gear stays interesting.** A day-one tunic on a year-three physique reads
nothing like the day it was issued, so the oldest item in the bag becomes a way to show
how far the body has come. Free nostalgia, no new art, and players will wear beginner
kit deliberately to show off.

That turns coverage into a genuine choice. Plate conceals, cloth reveals: armour up or
show off, which is the gym's own stringer-versus-hoodie question rendered in steel.

**Two deformation models, not one.** Cloth stretches over a frame; steel does not. A
larger wearer's cuirass is a bigger piece of steel, not a stretched one, so rigid pieces
want scaling and repositioning where soft ones want deformation. Blend-shaping a rigid
mesh naively produces the wobbly-rubber-armour failure that body sliders are known for.

**The base mesh is a decide-once asset.** Every garment ever made is authored against
that specific topology and those specific blend shapes. Changing the base body later
breaks every piece of gear in the game, and generic third-party armour cannot simply be
dropped in — it has to be modelled on this body. This is the classic MMO pipeline
constraint, it is the real cost of the approach, and it is the strongest argument for
getting the base character right before any wardrobe work begins.

### The character makes camp

Left alone, the character stops waiting politely and settles in. After four days
without a session it sits down cross-legged on the road, having plainly concluded it
will be here a while.

The escalation tracks the grace periods `ironroad-app-spec.md` already defines, so the
camp is an ambient picture of what is actually at risk:

| Since the last session | The character |
|---|---|
| 0–1 days | Standing, pack on, ready |
| 2–3 days | Shifts weight, looks off down the road |
| **4 days** | **Sits down cross-legged** |
| 7 days | Endurance and conditioning grace lapses — pack comes off |
| 14 days | Prayer grace lapses — a small fire going |
| 21 days | Lifting grace lapses — bedroll out, properly camped |

Four days is deliberately *before* anything is at stake, so the first beat is pure
character rather than warning. The spec's 48-hour decay notification remains the
actionable signal; this is the one you feel. No number appears anywhere near it.

**The return is the point.** Train after three weeks away and the character scrambles
up, kicks the fire out and shoulders the pack — the longer the settlement, the bigger
the pack-up. It is a reward for coming back that costs nothing and says nothing. The
pet should be on its feet before they are, and should carry more of this than the
character does; dogs are unmatched at conveying *we're not going anywhere, are we*.

**Patient, never reproachful.** The character is making itself comfortable, not
sulking, and it never looks at camera. That is the entire difference between funny and
nagging. It also agrees with the spec rather than undercutting it — *"a streak mechanic
is an anti-rest-day mechanic"* — so a character that sits down to rest is not a
criticism of resting.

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

> **Amended 2026-09-03** by `docs/product/2026-09-03-fights-monsters-and-loot.md`:
> the table below is superseded. Attacks are carried by the weapon and typed,
> Parry is always present, and prayers cast from a pool replace the blessing.
> The three statistics and their sources are kept.

| Group | Move |
|---|---|
| Defence high | Parry, evade |
| Accuracy high | Precise strike, crit chains |
| Max hit high | Heavy blow, stagger |
| Prayer | The blessing, already specified |

### Bosses have weaknesses

**Reinstated deliberately, reversing a recorded rejection.** The world map doc rejected
boss weaknesses — *"'Armoured against cardio, brittle to sets above 85%' is the same
objection in a costume"* — and product invariant 6 forbade them: *"No boss is resistant
or vulnerable to a kind of training."* Both are amended here, and both carry notes
pointing at this section rather than being quietly overwritten.

**Why.** A boss that differs from another only in artwork is a reskin, not an encounter.
OSRS monsters are interesting because they demand different answers, and a bestiary is
only worth building if there is something in it to read. The prescriptive risk being
traded is real but small: the influence of a cosmetic layer in a training app on what a
person does in a gym is negligible against everything else that governs that decision,
and designing as though it were large produced a boss roster with nothing to say.

**Two layers of answer.**

*Gear.* A boss is vulnerable to a weapon type — crush, pierce, fire — answered by what
you bring. **This costs no invariant at all.** It rides the `gearDamage` term the damage
formula already carries, and the item table already grants gear a boss-damage stat that
never touches the XP ledger. It is also what OSRS actually does: the weakness is
tactical, not biographical.

*Combat statistics.* A boss additionally leans toward one of the three statistics, so
max hit, accuracy or defence matters more against it. **This is the prospective part**,
since the statistics derive from training, and it is what is being deliberately traded.

**Four constraints keep the trade small.**

1. **Never a blocker.** The lean shifts odds, it never gates. More attempts always work
   and a blessing is always available. Invariants 7 through 10 are untouched — no map
   outcome costs XP, a level, a collection log entry, a pet or a strength standard.
2. **Modest magnitude.** Large enough that a matchup is interesting; never large enough
   that a boss is impractical for someone trained the other way.
3. **The roster covers the spread.** Bosses within a region collectively lean on all
   three statistics, so no training pattern is systematically advantaged across a
   playthrough. Balance the roster, not the individual boss.
4. **Surfaces name statistics, never training.** A card may say *"favours accuracy"* or
   *"vulnerable to crush."* It may never name the skills that feed accuracy, name a
   muscle group or modality, or suggest a session. Invariant 18 survives intact.

**The bestiary.** Weaknesses, resistances, recommended loadout, drop table, attempts
made, kill count — a Pokédex for the things that fight back. The loadout half is
guidance the app is plainly allowed to give: *"bring the maul"* is not training advice,
and it is the first genuinely actionable thing Ironroad has ever been able to say.

## The compendium

A wiki tab holding everything countable: monsters, weapons, armour and sets, pets.
Unobtained entries are silhouettes — already this app's idiom rather than a new one, since
the pets tab specifies *"unobtained slots are silhouettes"* and the collection log greys
its unfilled entries.

It also sits comfortably inside the no-coaching boundary without needing an argument: a
bestiary points at game content, where the collection log the spec already ships points at
exercises the user has not done. This is the less prescriptive of the two.

### Four reveal states, not two

| State | Shows |
|---|---|
| Undiscovered | A silhouette, and nothing else |
| Encountered | Art, name, **and its weakness** |
| Killed | The drops actually seen |
| Killed *n* times | Full drop table and rates |

Revealing the **weakness on first encounter** is what gives the surface a job beyond
record-keeping. You meet something, it goes badly, the card now tells you what to bring,
and the rematch is where that knowledge pays. Die, learn, return geared correctly — the
OSRS loop, and it makes the second encounter meaningful rather than only the first.

### What it counts

**Countable:** monsters, weapons, armour, sets, pets. Finite and authored, so "12 / 60" is
an honest number.

**Not countable:** regions. A world composed procedurally from training history has no
fixed number of them. The compendium counts species, not routes — as the Pokédex does.

### Armour set pages do the most work

Fashionscape runs on wanting a thing you can see and do not have, and a silhouetted set is
exactly that itch. A set page should render the set **on the viewer's own physique** rather
than on a mannequin, which is the moulded-armour system earning its keep a second time: the
same set previewed on a year-one and a year-three body are visibly different goals.

### A sparse grid is the point

For a shipping product an almost-empty bestiary would say the world is small. Ironroad has
one user, who is also its author. An empty slot is therefore a backlog item with a good
interface, and the surface is deliberately built *before* the content it will hold, because
it is the thing that makes authoring that content worth doing.

### It renders from the content spec

Following the pipeline discipline adopted below, a monster is a spec entry and the
compendium is that entry rendered. Authoring a monster is one edit in one place; the wiki
cannot drift from what the game contains, because it has no separate copy to drift from.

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

## Precedent and prior art

This document proposes a large scope, and the argument that it is achievable rests on
a single claim: **almost none of it is novel technique.** Every major mechanic here
has a working precedent, most of them decades old. What follows is the research this
design draws on, recorded so the next person does not have to rediscover it — and so
that the rejections are as legible as the adoptions.

### The pipeline

**[world-of-claudecraft](https://github.com/levy-street/world-of-claudecraft)** is the
most useful single reference found, and the closest analogue: a browser MMO built with
Claude, whose assets are not generated by image models but authored as deterministic
code. Taken from it —

- `specs/*.json` declare *what* to build, scripts declare *how*: "a new asset pack is a
  new spec JSON, never hardcoded paths in the script."
- A sha256 **fingerprint over a pinned input list** — factory, exporter, spec, the build
  script, reference art, even the lockfile — stamped into the asset, with tests that
  recompute it live. Ironroad writes asset hashes today and verifies none of them.
- **Budgets locked before building**: triangle and byte ceilings, material counts,
  dimensions, with named exemplars.
- A three-level **detail inventory** — identity-critical, supporting, omit — and
  adversarial verification where "a global average never excuses a failed identity
  feature."
- The asset pipeline is **run by hand and never part of the build**; output is committed.
- Image generation is admitted only for **reference art**, with full provenance
  recorded; generated images are never the shipped asset.
- Terrain, water, weather, sky and town layouts are "generated at runtime from the sim's
  own data" — the precedent for the composer this design needs.

Its `image-to-glb` skill also carries an explicit warning worth honouring: that pipeline
"fits static, stylized world objects. Characters, deforming meshes, and animation-heavy
content need rigging and a different performance contract." Our character is exactly the
case it declines, so its archetype is borrowed for discipline, not copied for characters.

### The games

| Precedent | What it establishes |
|---|---|
| **Fable** | A character that visibly reflects behaviour — halo and butterflies, horns and flies. Crucially: consequences, never framed as unlocks. Also the scrawny-to-formidable growth arc |
| **Pokémon** | Evolution as visible growth into a larger, more imposing form — the arc reads without explanation |
| **Dead Cells** | 3D models rigged and animated, baked out to 2D pixel sprites. The proven route to rich animation inside a pixel style |
| **Donkey Kong Country** | The original of that technique — pre-rendered 3D to sprites, on hardware that could not dream of 3D |
| **Old School RuneScape** | Already the spec's spine: eleven worn slots, the 28-slot bag, the collection log, skills to 99, prayer as a resource rather than a combat statistic |
| **No Man's Sky** | Procedural biome variety where preference is personal. Variety is not a hierarchy |
| **Slay the Spire, Total War** | The two-view structure — a map you plan on, a close view you play in |
| **Stardew Valley** | A tilemap scrolling freely under a follow-camera. 2D worlds are not fixed-camera worlds |
| **Final Fantasy VII, Resident Evil** | Pre-rendered backgrounds *require* fixed cameras. This is why the painted plate cannot survive a moving camera |
| **Duolingo** | The progressively revealed path, already cited in the world map doc |

Non-game: **Byzantine and Orthodox iconography** for the nimbus — a flat disc rather
than a ring, which is both the older image and the one that survives foreshortening.

### Rejected, with reasons

- **Slay the Spire's node graph**, rejected in `design/world/README.md` — "a diagram
  cannot be a world." The parchment map is a chart the player consults, not the world
  reduced to a chart.
- **OSRS halos as loot.** Wearable with zero prayer, which severs the link between the
  mark and the training that earned it.
- **Side-elevation cameras.** A cross-section wants width; the phone is portrait.
- **Runtime 3D on the map's base layer.** At map distance almost none of the extra
  fidelity is visible, and it puts a continuous renderer under an app people leave open.

### Technique research

Pixel-art animation practice — idle cycles layered at different periods, uneven frame
timing, fidget intervals, the prohibition on rotating pixel art — is catalogued with
sources in `docs/superpowers/specs/2026-09-03-avatar-asset-pipeline-design.md`, which
remains the reference for how motion reads even though its production design is
superseded.

For the 3D authoring this design requires, the surveyed options were **fal.ai** for
image-to-3D (Hunyuan3D, Trellis, Rodin, Tripo), **Tripo's own API** for auto-rigging and
animation retargeting (`/animations/rig`, `/animations/retarget`, with idle and walk
presets), **Ludo.ai** for spritesheets and rigged models with an MCP server, and
**Gemini** for character-consistent reference art. None is adopted here; they are
recorded as the landscape.

On Apple's platform: **SceneKit was soft-deprecated at WWDC25** and RealityKit is its
replacement, non-AR capable on iOS and USD-based. Any real-time 3D goes to RealityKit.

## Conformance with the binding spec

Audited against `ironroad-app-spec.md` end to end, and against the world map document's
twenty-one product invariants, on 2026-09-03. Recorded here so it is not rediscovered.

### Deliberate amendments

**Boss weaknesses, reinstated.** The audit correctly caught that an earlier draft
reproduced a design the world map doc had rejected by name. That finding was then
overruled as a product decision: bosses that differ only in artwork are reskins, and a
bestiary needs something to read. See Combat above for the two layers and the four
constraints. Invariant 6 and the rejection paragraph both carry notes pointing here.

### This document stands on unapproved ground

It extends `docs/product/2026-09-02-world-map-and-journey-progression.md`, which the
spec's own precedence table marks **"Proposed, not binding."** The chain is two
proposals deep: the spec makes the skill grid the main screen, the world map doc
proposes the map as base layer, and this document proposes the journey view as home.
Neither hop is approved.

It is now registered in the spec's precedence table, so it has standing to supersede —
but standing is not approval. Nothing here should be built before the world map document
is settled, because this document rests on it.

### Changes to the binding spec this implies

- **Pets, partially.** An earlier version of this audit claimed a pet in the world was a
  change to the spec. That was wrong: the world map doc already says *"an obtained pet
  trails one step behind."* Only the behaviour proposed here — breathing, lying down,
  settling into camp, rising first on the return — is new. The spec's own line that pets
  *"have no mechanical effect at all"* still holds, since none of this is mechanical.
- **The paper doll gets deeper.** The world map doc constrains it deliberately: *"head,
  body, back, weapon... fifteen fiddly slots that all read identically from above would
  defeat the purpose,"* at a 48-pixel avatar. That reasoning is sound *at bird's-eye
  distance*. A close journey camera is the thing that relaxes it, and this document
  should be read as arguing that the camera change is what earns the deeper wardrobe —
  not as ignoring the constraint.
- **The cosmetic economy is redirected.** Drops currently pay out cosmetics that are
  *interface* objects — *"tile frames, alternative skill icons, grid colour palettes."*
  Fashionscape aims that economy at a character instead, which is a substantial shift in
  what a drop is for, and the existing fragments do not obviously survive it.
- **Energy is unaddressed.** Energy is binding and implemented. This document does not
  say whether the journey view surfaces it, or deliberately does not.

### Requires a decision

**The proportion axis against "no imbalance tint."** The spec's skill grid refuses to
colour-code weak skills — *"OSRS doesn't colour-code your weak skills and neither does
this"* — while permitting a decay marker *"since that's state rather than judgement."*
A visibly top-heavy character makes an imbalance legible on the body. The case that this
is state rather than judgement is strong, and the spec is already non-neutral about
imbalance via the **neglect bonus**, which pays lagging groups at the average's `P`. But
it sits close enough to a rejected idea to be decided deliberately rather than assumed.

**The camp against the pause toggle.** The pause toggle suspends decay for injury,
illness or a planned deload. The camp escalation ignores it. A user who has told the app
they are injured, then watches their character give up hope and make camp, is being
answered oddly — and the spec warns that recovery is the one subject this product should
never remark on. A wordless posture is not a surface with copy, but the camp should be
designed against the pause state rather than blind to it.

### Accessibility, unaddressed

Invariants 19 and 20 bind: state is never communicated by colour alone, and overlays stay
legible under Reduce Transparency. `WorldMapView` already honours Reduce Motion. This
document specifies none of that for a growing body, an aura, a camp or a walk cycle, and
must before implementation.

### Alignments found

- The camp's seven-day beat coincides with the spec's **comeback bonus** — *"first
  session back after 7+ days of no training: 2× XP"* — so the pack-up lands on a session
  that already pays double. Unplanned, and worth keeping.
- **Muscle memory already exists** at 2× toward previously held levels; this design only
  gives it something visible to do.
- Movement, legs, the spend log, the ledger-projection rule and the Watch exclusion are
  untouched by anything proposed here.

## Still binding from the previous design

Move Points and their derivation. Legs and their cost. The append-only spend log. The
requirement to reveal at least three legs and every branch inside them, now carried by
the route map. The rule that the map is a projection over the ledger and never a source
of truth. Apple Watch never renders the map.

## Fight presentation — settled by the current visual standard

Boss fights follow `design/style/fight.png` and `docs/art/visual-standard.md`: a
separate orthographic battle treatment, traveller bottom-left and enemy further
away towards the upper-right. The earlier frontal encounter camera question is
retired. Combat information follows `docs/product/2026-09-08-intent-only-combat.md`.

## Open questions

- Where pets sit between the fifteen-pet collection the spec defines and the single
  companion walking beside the character.
- Whether regions persist and reopen, or archive and regenerate — reopened here because
  a generated world changes the answer.
- How the two deformation models are authored and marked up — which pieces stretch with
  the body and which scale as rigid shells, and whether that is a per-piece flag, a
  per-material rule, or per-region within a single garment (a leather brigandine is soft
  at the shoulder and rigid at the plate).
- Whether the journey view scrolls continuously or moves through composed vistas. The
  composer above makes continuous scrolling viable, but it is not yet proven.
- How the muscle memory bonus is shaped — a flat multiplier below peak, or one that
  scales with the size of the gap — and where in the scoring pass it applies so that
  `baseSessionXP` and therefore Move Points are left undisturbed.
- Whether a skillcape, once earned, is also *lost* below some threshold. The position
  above is that it never is, on the pets precedent, but a cape worn by a character who
  has decayed to level 40 is a claim worth examining rather than assuming.
- How much of the physique the heaviest armour should still transmit. Plate concealing
  more than cloth is correct and is the basis of the show-off choice, but full plate that
  transmits *nothing* would put the growth arc out of sight for the most progressed
  players, which is the failure this section exists to avoid.
