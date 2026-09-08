# Fight screen reference — addendum

> **Current visual authority (2026-09-08):** `docs/art/visual-standard.md`
> and `design/style/approved-visuals.json` record the approved character/fight
> look and Closer map framing. `docs/product/2026-09-08-intent-only-combat.md`
> makes intent-only binding. These supersede conflicting presentation guidance
> below, not mesh/generator schemas or combat balance. Read them before visual
> work; run `python3 tools/art/validate_art.py` before handing it off.

**Date:** 2026-09-04, evening.
**Companion to:** `fight-screen-reference.png` in this folder.
**Design authority:** `docs/product/2026-09-03-fights-monsters-and-loot.md`,
as revised on 2026-09-04. Where the picture and the document differ, the
document wins. This addendum exists so that an agent given the picture also
gets the corrections and the parts the picture cannot show.

## What the picture is

Ollie drew it on 2026-09-04 with an image model from a prose description of
the agreed design, in three iterations (an annotated card concept at 22:18, a
first full frame at 22:52, this frame at 23:01). It is the reference for the
fight screen's **layout, hierarchy and mood**: which bands exist, their order
top to bottom, their relative weight, the anatomy of a card, the loadout
strip, the bottom row. It is not the app's real chrome, its typeface is not
the app's bitmap face, and every number on it is illustrative. Build the
structure from it and the pixels from the app.

## The bands, and what each maps to

| Band | In the picture | Design section | Engine concept |
|---|---|---|---|
| Turn counter | `TURN 4` pip, top centre | The turn | The turn index in the fight state |
| Enemy plate | `THE ANVIL  TIER 1`, red bar `98 / 120`, trait line `HITS HARD • WEAK: ? • RESISTS: ?`, condition `STAGGERED 1` | The screen; The compendium | Species lean, weakness and resistances gated by reveal state; enemy conditions |
| Stage | Forge backdrop; enemy front-facing on an ember ring, centre-right; character from behind, bottom-left, on its own ring | The screen; the rendering amendment (2D monsters) | Species art id; the journey camera held |
| Intent panel | `INTENT`, the tell in italic, a large `?`, `Unknown` | The enemy's turn | The pending tell; the move's name and gloss appear only at killed-n-times |
| Your plate | `You`; heart and green bar `109 / 140`; blue pips `5 / 8` (Stamina); gold star `14 / 19` (Chi); condition `WARDED` | Three bars | Hit points, Stamina and Chi projected from levels; lit prayers as conditions |
| Tell line | Parchment strip, `The Anvil draws back.` | The enemy's turn | The most recent fight event rendered as copy |
| The hand | `PUNCH`, `KICK`, `BLOCK`, `CATCH BREATH`; each with a cost badge top-left, art, name, a colour-coded kind label with type glyph, one line of effect | The hand; Attacks; Block and Catch Breath | `hand(gear, bag)`, a pure function; no card table |
| End Turn and Run | Wide gold `END TURN`; narrow button with a padlock and `30` | The turn; Run | The End Turn play; the escape gate with its level |
| Loadout strip | `EQUIPPED` item icons; `PRAYERS` as round seals with a drain number under each; a sixth gold seal for Protect Item | The hand; Prayers | Worn slots; `prayers(prayer_level)`; toggles as plays; Protect Item as a level perk |
| Bottom row | `BAG`, `HOME`, `LOG`, `SETTINGS` with the connection dot | Interface | The shell's bottom row with Map replaced by Bag for the fight |

The top row of tiles (Skills, Quests, Inventory, Equipment) is folded away for
the fight and is correctly absent. The stone pillars are correctly present.

## What the picture gets wrong

These are image-model imperfections, not decisions. Build to the document.

1. **Equipped disagrees with the hand.** The strip shows a maul, helm, chest
   and amulet while the figure is bare and the hand is Punch and Kick. Gear is
   the deck: with a maul worn the hand shows the maul's two attacks and the
   figure carries it; naked means empty Equipped slots.
2. **Ward is lit on the plate but no seal is lit in the row.** A lit prayer
   seal has a halo; an unlit one is flat. The two states must be
   distinguishable at a glance, because the toggle is the whole prayer
   interaction.
3. **The Protect Item seal reads as a drain.** Its `30` sits where the other
   seals show their drain per turn. It is a level perk: below the threshold, a
   dim padlock with `30` beside it; at or above, lit with no number.
4. **A staggered enemy has no intent.** The plate says `STAGGERED 1` while the
   panel shows a tell. A stagger costs the enemy its next move: the panel reads
   Staggered, the stage shows it reeling, and there is no tell that turn.
5. **Punch and Kick both cost 2 and both read "Heavy damage".** Kick is the
   dearer card and carries the stagger chance; Punch is the cheap one.
6. **Drains are steep.** The seals sum to 13 Chi a turn against a pool of 19.
   Placeholder numbers; the pool is meant to keep two prayers lit for a
   handful of turns. Calibration, per the document's open list.
7. **The button reads FLEE, not Run.** *Run* is a banned display word; the
   mechanic is still called Run.

## What the picture does not show

Also part of the design; an implementer needs all of it.

- **The Bag tab open.** Tapping `BAG` opens the bag over the stage as it opens
  everywhere else; food and potion stacks show as cards with their counts;
  tapping one plays it and closes the bag. A stack the bag does not hold has
  no card.
- **A revealed intent panel.** Once the compendium has the move at
  killed-n-times, the `?` and `Unknown` give way to the move's name and one
  line of gloss, for example *Heavy Blow. Big damage, unless blocked.* The
  hit splash stays hidden until it lands even then.
- **A geared hand.** The weapon's two attacks in place of Punch and Kick, each
  with its damage-type glyph (triangle crush, arrow pierce, diagonal slash,
  flame fire) and its own Stamina cost.
- **A locked prayer** (padlock and the level it wants), **an unaffordable
  card** (dimmed, cost badge red), **a seal that cannot light** because Chi
  cannot cover its next drain (dimmed).
- **Hit splashes.** A red number on the target; `MISS`; gold `CRIT`; the
  labels `SUPER EFFECTIVE` and `NOT VERY EFFECTIVE`; on the character's side,
  the amount Block absorbed shown before the remainder taken.
- **Catch Breath ending the turn on its own**, since it can only be the first
  play of a turn.
- **The encounter card before Fight**, and the three endings: Spoils, the
  knock-out with the kept items named, and the flight.
- **The shell's status bar**, which the app draws above the fight.
- **Accessibility states.** Reduce Motion holds poses instead of animating;
  Reduce Transparency solidifies the plates and the panel; every state shown
  by colour is also shown as text.

## Constraints that bind any build from it

- Chrome and tokens come from the app, not the picture: `IronroadStyle`, the
  tiles, pillars and well in `PhoneRootScreen`, the bitmap face. The fight
  takes the well with the top row folded; the picture's proportions are a
  guide to that space, not a measurement of it.
- No skill name, muscle group, modality or session word appears anywhere on
  the screen. `FightCopyPolicy` scans every display string.
- The bars are Hit points, Stamina and Chi. The fight bar is not called
  Energy, because Energy is the app's sleep and recovery balance.
- Invariants 22 to 38 in the design document apply, in particular 34 (intent
  by behaviour only, no number on a tell, hit splash hidden until it
  resolves), 35 (a card is never an item) and 36 (Stamina and Chi from levels
  only, every bar full at the start).

## Provenance

The earlier Claude-drawn canvas mockups (artifact `da9a563a`) are superseded
by this frame for the fight screen. They remain useful for the map, the
spoils overlay, the death screen and the species card, none of which this
picture covers.
