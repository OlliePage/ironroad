# Ironroad — fight screen brief

> **Current visual authority (2026-09-08):** `docs/art/visual-standard.md`
> and `design/style/approved-visuals.json` record the approved character/fight
> look and Closer map framing. `docs/product/2026-09-08-intent-only-combat.md`
> makes intent-only binding. These supersede conflicting presentation guidance
> below, not mesh/generator schemas or combat balance. Read them before visual
> work; run `python3 tools/art/validate_art.py` before handing it off.

*For a game art agent. Self-contained: everything needed is below. The interface language here is approved and should be followed closely. The mechanics have been revised since the earlier version of this brief; where the two differ, this document is current.*

---

## 1. What the character is, and why it matters to the art

Ironroad is an iPhone game whose only input is the training the player does in real life. Fifteen skills on a RuneScape-style level curve: eleven muscle groups, two cardio skills, flexibility, and prayer.

**The character's body is a pure function of those fifteen levels and the eleven items worn.** There is no stored appearance anywhere. Train the upper body and neglect the legs for eight months and the figure is visibly top-heavy. Stop training and it shrinks back. Five continuous axes drive it — mass, leanness, proportion, bearing, weathering — and **height never changes**: growth is width, depth and definition, never stature. Worn armour must transmit at least 0.35 of the growth beneath it, so plate conceals detail and transmits bulk. A character with enormous forearms still reads as having enormous forearms through gauntlets.

A brand-new player has no kit, which is why the starter figure is bare-chested and barefoot in plain shorts. That is the level-one state, not the house style. As gear is found, it appears on the body.

---

## 1a. The two treatments — the central request

**This brief exists to specify one thing: how the protagonist is rendered inside a fight versus outside it.** Everything else is the context needed to get that right.

It is the *same mesh*, the same shape keys, the same garment meshes, driven by the same fifteen levels. Only the camera, the light rig, the shader stack and the animation layer change. A player must never feel the fight is showing a different person — same proportions, same asymmetry, same kit, recognisably the same body under two lights.

| | **In the world** — a figure in a place | **In a fight** — an illustrated card |
|---|---|---|
| Camera | Perspective, ~40mm, follow-cam behind and slightly above, moving | Orthographic, fixed three-quarter-rear, no perspective distortion |
| Scale on screen | Varies with distance | Constant; the figure holds the same rectangle every turn |
| Key light | Full dynamic rig, sun colour and angle by hour of day | One flat frontal key, unchanging |
| Second light | Sky ambient plus bounce off terrain | A rim in the enemy's key colour — violet for the void, ember for the forge — which is the only thing tying the two figures into one scene |
| Shading | Continuous, physically based | Quantised to three or four bands, no gradients |
| Outline | None, or a faint depth edge | Heavy ink line, dark warm brown rather than black, weight varying where forms overlap so it reads as drawn rather than shader-generated |
| Specular | Full — wet stone, sweat, metal | Killed, except a single hard glint on metal |
| Surface | Material-driven only | A paper-grain overlay across the whole figure, matching the painted enemy |
| Shadow | Cast and soft contact shadows | One hard ground ellipse, nothing else |
| Occlusion | Screen-space | Baked into the shading bands |
| Depth of field | Yes, plus atmospheric haze | None |
| Motion | Walk cycle, cloth simulation on the cape, idle fidgets, head turning toward things | Shunt translation only, and a two-frame breathing bob |
| What carries the read | The figure inhabiting the environment | The silhouette, almost entirely |

The last row governs the pose. In the fight, because silhouette is doing all the work, the stance is chosen to keep the arms clear of the torso and the weapon held away from the body, so that shoulder width, forearm mass and leg thickness are all legible as outline. In the world the figure can be read against its surroundings, so the pose can be natural and closed.

**Why flattening helps rather than hurts.** The contract requires armour to transmit at least 0.35 of the growth beneath it. Under a flat orthographic camera with a heavy outline, silhouette carries nearly all the information — so the fight treatment is likely to make training *more* legible than the world's perspective camera and soft light, not less. That is the claim this render is meant to test.

Creatures are hand-drawn over rough 3D blockouts so perspective, proportion and line weight match the flat-rendered character exactly, and nothing in the fight scene looks pasted in from another game.

---

## 2. The frame and the stage

A phone in portrait. The app's shell stays around the fight: a warm near-black ground, a status bar at the top, and the bottom row of four bevelled stone tiles — **Bag, Home, Log, Settings** — with the Bag tile lit, as in the approved fight reference, and a small green connection dot on Settings. The top row of tiles — Skills, Quests, Inventory, Equipment — folds away for the duration of the fight, so the fight gets the full height between the status bar and the bottom row. Narrow stone pillars run down both edges.

Text throughout is the app's bitmap RuneScape-style face in cream, with gold for names and headings and a muted sand for small labels. *(Production note: this typeface is marked local-only and must be replaced before anything commercial. Use it for the render.)*

**The top band is the enemy plate,** left-aligned. The enemy's name in gold capitals — THE ANVIL — with TIER 1 beside it in small type. Under it a thin red health bar in a dark stone trough, the number right-aligned: 98 / 120. Under that a trait line in small capitals separated by dots: a lean word such as HITS HARD, then WEAK: FIRE and RESISTS: CRUSH, SLASH. On a first encounter with a species these read WEAK: ? and RESISTS: ?, because the compendium has not seen it yet. Centred above the plate, a small stone pip: TURN 4.

**Below the plate the stage fills a little under half the screen.** A painted backdrop — here the forge: soot-black stone, hanging chains, ember light from the floor. The enemy stands front-facing, centre-right, on a ground ellipse with a faint ember ring. The character stands from behind, bottom-left, larger because nearer, on a matching ellipse.

The backdrop is one asset redressed and recoloured per enemy family: ember orange for the forge, violet for the void, sick green for plague. The enemy is lit almost entirely by its own key colour.

**Motion is shunt-forward.** Creatures have no attack animations. They translate forward and back to strike, jolt backward when hit, and fade rather than playing a death animation. Each creature needs exactly two drawings: an idle pose and a wound-up pose. During a tell the enemy swaps to the wound-up drawing — the Anvil drawing back its arm — and holds it.

**Intent remains on the stage; player resources sit below it.**

Upper-right, the **intent panel** shows the attack-kind icon and a learned move name, when the compendium permits it. A short tell remains near the enemy. No predicted damage number/range or incoming-HP preview, including accessibility. The wind-up pose holds throughout the player's choice.

Intent kind is always legible; the name and gloss are earned. Actual damage/MISS/CRIT appears after resolution. The bestiary supplies a true labelled Max Hit ceiling, including crits before defence and Block; it never peeks at the pending roll. See the binding intent-only amendment.

**Below the stage, your resources** occupy one band: HP, Stamina pips and Chi. Do not cover the traveller's body, weapon or feet. Numbers and active conditions come from FightSession; the reference's 109 / 140, 5 / 8 and 14 / 19 are examples, not balance changes.

**Directly under the stage, the tell line:** a parchment strip, one sentence in italic serif, the most recent event. *"The Anvil draws back."* Then, when a hit lands: *"Heavy Blow hits you for 23."* or *"Blocked. The Anvil staggers."* What a prayer did to the enemy's move is said before the tell that follows it, because the intent panel shows that tell as well.

---

## 3. The hand and the turn

The hand shows the four core cards without clipping at the reference phone size. Additional cards are reachable horizontally; at larger accessibility sizes use a readable adaptive layout. Each card is a rounded stone-edged rectangle with a dark face. Top-left is the cost badge: one or two small blue Stamina pips, or a gold star with a number for a prayer. The upper half is an illustration on a coloured wash — a fist, a boot, a maul, a shield, a curl of breath, a halo, a bowl of stew, a bottle. Below it the card's name in the bitmap face, then a kind label in small capitals, colour-coded: **ATTACK** ember red, **GUARD** steel blue, **SKILL** teal, **CHI** gold for a prayer (on the fight screen only a lock label may say prayer), **FOOD** and **POTION** green. Attack cards carry a damage-type glyph beside the kind — a triangle for crush, an arrow for pierce, a diagonal stroke for slash, a flame for fire. The bottom of every card is one line of effect: *"Heavy damage. Stagger chance."* or *"Block 13 this turn."* or *"Restore 3 Stamina. Ends your turn."* or *"Heal 18."*

The cards read left to right in a fixed order. The two attacks first — Punch and Kick for a naked character, or the worn weapon's two, Heavy Blow and Stagger for the maul. Then Block. Then Catch Breath. Then one card per unlocked prayer, in unlock order:

- **Stone Skin** — negate the telegraphed heavy move this turn.
- **Iron Grip** — your next attack reads your highest lifting skill instead of the two the weapon names.
- **Second Wind** — spend Chi as hit points.
- **Quickening** — act before the enemy next turn.
- **Temper** — trade Stamina for Chi, or Chi for Stamina. *(Name is a placeholder; it is the two-way converter.)*

No prayer changes a number. They change what happens and when. A locked prayer shows greyed under a padlock with the level it wants — PRAYER 35. Then one card per food or potion stack in the bag, with a count badge in the corner — ×3 — and no card at all for a stack the bag does not hold. A card the player cannot afford this turn dims and its cost badge turns red.

Under the hand sits **END TURN**, a wide bevelled stone button with gold text, and to its right a narrower **FLEE** button showing the escape chance as a percentage. Fleeing is an endurance gamble measured against what you are running from, so the figure changes with the species. Below the unlock threshold, Flee shows a padlock and the endurance level it wants in place of the number. A failed flight gives the enemy a free uncontested turn and the fight continues.

Along the very bottom, above the tile row, the **loadout strip**: three small stone boxes. EQUIPPED shows the worn items as icons in a row. BAG shows food and potion stacks with counts. CHI shows the unlocked prayer glyphs with their Chi costs. This strip is where the hand comes from, and it is there so the player learns that.

**A turn goes like this.** The turn counter ticks, the Stamina pips refill by the regeneration, the enemy chooses its move, and its tell plays on the stage, in the tell line and in the intent panel. The player taps a card. It lifts, its cost drains from the pips, and the effect plays on the stage: the character swings and a hit splash appears on the enemy — a red splat with the number, a grey MISS, a gold CRIT, and a text label SUPER EFFECTIVE or NOT VERY EFFECTIVE when the type chart applies. Block shows a shield and BLOCK 13 over your plate. A prayer flashes the halo and adds a condition icon. Food shows a green heal number. Catch Breath drops the character's shoulders, refills pips, and ends the turn on its own, because it can only be the first play of a turn. A long press on any card opens its full text. The player keeps tapping while Stamina and Chi allow, then presses End Turn. The enemy acts once: its animation, then the hit splash on the character's side, showing the Block absorbed first and the remainder taken, or MISS, or the stagger. Conditions tick down, and the next turn begins.

**Reduce Motion** turns every shunt into a scale pulse and keeps the pose swap.

---

## 4. Before, and the three endings

Before the fight, the **encounter card**: the species card on the left, the character's own numbers on the right, the carried weapon's type against the species' weakness, Flee's lock state and chance, and a FIGHT button. That is the estimate; the fight is the roll.

**A win:** the enemy collapses on the stage and the Spoils overlay slides up — a banner, the rolled loot as rows, each taken with a tap and a Skip at the bottom. A boss's win opens the next region.

**A knock-out:** the stage darkens, YOU WERE KNOCKED OUT, a line saying which three items were kept — four with Protect Item — and the pile marked where you fell, then the map at the last campfire.

**A flight:** *"You get away,"* and the map at the node with the enemy back at full.

An encounter, once begun, stays open on the server until it ends in one of those three ways. Closing the app returns you to the same board.

**Nothing on any screen names a skill, a muscle, an exercise, a weight, a rep count or a session.** Never write Chest, Legs, Cardio, Set, Rep, Gym, Run or Workout anywhere. The bars are Hit points, Stamina and Chi. The cards are what the body, the gear, the bag and the prayers give. Enemy health and resolved-hit numbers remain; incoming damage is not predicted. A move name is earned through the compendium.

---

## 5. What to render — one character, two treatments

**Define the character once and do not vary it between renders.** A trained body several years in and deliberately **unbalanced**: heavy chest, back and shoulders, thick forearms, noticeably underdeveloped legs. The silhouette should make a viewer say *he skips legs* without a word of text — that asymmetry is the entire product in one figure. Partial kit: a worn iron cuirass, bracers, boots, head bare, carrying a maul, with the cuirass still reading the broad chest beneath it. A low tier of prayer light — a faint warm glow at the shoulders and hands, easy to miss. Same body, same kit, same light tier in both renders.

**Render A — the fight screen.** Full phone portrait with the whole interface, exactly as sections 2 to 4 describe. Turn 4 against THE ANVIL in the forge, mid-tell, the enemy in its wound-up pose with its arm drawn back, ember rim light spilling onto the character from the right.

**Render B — the open world.** The same character walking away from camera along a stone causeway across open moor. Close follow-camera behind and slightly above, late afternoon, low sun under cloud, wind from the left, a cairn ahead and a hearth's smoke in the middle distance. Full perspective, depth haze, cloth catching the wind.

**Render C — the comparison sheet.** The single most useful deliverable: the character alone, no interface, no background, at the same size, under both treatments side by side. This is what proves the two shader stacks describe the same body. If A and B look like two characters, the treatments are wrong and C is where that becomes obvious.

**Also deliver:** a short technical note on the two shader stacks — outline weight and variation, number of shading bands, specular handling, grain overlay — sufficient for a technical artist to reproduce the difference on one piece of geometry without guessing.

## Checklist before delivering

- Does the silhouette make the leg neglect obvious without text?
- Does the cuirass transmit the chest beneath it rather than flattening it?
- Is the character the same height in both scenes?
- Is the enemy in its wound-up pose with a readable attack-kind icon, a learned name only when allowed, and no predicted damage?
- Do the character and the enemy share a line weight and a perspective?
- Does the fight read flat and the world read deep?
- Is the Bag tile lit and the top tile row folded away?
- Is any banned word visible anywhere?
- Does the character look at camera in either scene? It must not.
