# Ironroad world map concepts

> **Current visual authority (2026-09-08):** `docs/art/visual-standard.md`
> and `design/style/approved-visuals.json` record the approved character/fight
> look and Closer map framing. `docs/product/2026-09-08-intent-only-combat.md`
> makes intent-only binding. These supersede conflicting presentation guidance
> below, not mesh/generator schemas or combat balance. Read them before visual
> work; run `python3 tools/art/validate_art.py` before handing it off.

Generated concept art for the map-based progression interface explored on
2026-09-02: a travelled world replacing the skill grid as the app's base
layer, with move points earned from workouts and spent on movement.

These are **reference sources, not production assets**. Nothing here has been
extracted, cropped or committed to `Apps/Shared/SkillAssets.xcassets`. Treat
them the way `design/SKILL LOGOS` sources are treated — the artwork is the
input to a deterministic extraction step, never edited in place.

No design document exists for this system yet. The mechanics below are
brainstorm output and are **not** binding; `ironroad-app-spec.md` and
`docs/product/2026-09-02-energy-and-sleep-recovery.md` remain the authorities.

## Files

| File | What it shows |
|---|---|
| `act-map-tall-source.png` | Primary map plate. Vertical act, camera-follow composition, landmarks on the trail, spent/unspent waypoints, locked shortcut. |
| `act-map-tall-alt-shopkeeper.png` | Same composition with a vendor NPC beside the merchant cart. Kept for the shop treatment. |
| `avatar-gear-tiers-source.png` | Primary avatar sheet. Four gear tiers back-facing at map angle, pet at tier 4. |
| `avatar-gear-tiers-alt-grim.png` | Darker, grittier variant of the same four tiers. |
| `boss-anvil-encounter-source.png` | Boss encounter framing — front-facing, full-bleed, health bar in a chamfered gold panel. |

The unselected matte pixel-art icon candidate from that session was retired
from the current tree on 13 September 2026 because it retained the old
monogram. Git history preserves the original. The approved rich Iron Road
icon replaced `../app-icon-source.png` on 8 September 2026; see
[the brand kit](../branding/index.html).

## What these plates establish

**The map is a place, not a diagram.** Tilted top-down three-quarter bird's eye
over continuous terrain, with the route drawn over the landscape. Slay the
Spire's abstract node graph was deliberately rejected — a diagram cannot be a
world.

**Two framings, hard contrast.** Travel is wide, calm and cartographic. An
encounter drops to ground level, front-facing and full-bleed. The map is
something you read; the boss is something looking back at you.

**Spent and unspent waypoints differ.** Gold and lit below the player, grey and
unlit above. The road behind you is the visible record of ground covered.

**Landmarks sit on the trail, never beside it.** They are nodes you land on, not
scenery you pass.

**The locked shortcut reads without explanation.** Padlock plus a faded chalk
path up the scarp. This is the visual for skill-gated traversal — a high enough
level opens a route that saves travel, and there is always a long way round.

**Gear is legible by silhouette.** The four avatar tiers differ by shoulder
width, cloak, helmet shape and weapon length rather than by detail, so the tier
survives being rendered small. That constraint is what makes a visible-gear
progression viable at map scale.

## Known problems with these plates

- This historical icon candidate's barbell head does not read as weight plates; it looks like a
  coil of rope. The plate is otherwise sound and the lettering is usable.
- Terrain detail is dense enough to fight overlaid UI text. A vignette or a
  lower-contrast middle band is likely needed before anything is drawn on top.
- The avatar sheets are rendered far larger than their target size. They are
  direction for an artist, not sprites to downscale.
- Navigation bars in the earlier map generations were hallucinated icons and
  were deliberately regenerated empty here. Bars are native SwiftUI; only the
  chamfered frame comes from artwork.

## Open questions

- Whether acts archive and regenerate, or the world persists and reopens.
- Reveal radius. Progressive Duolingo-style unfolding needs to show more nodes
  ahead than the largest single spend, or the choice is not a real one.
- Whether visible gear is purely cosmetic. Keeping it so is the only way it
  cannot perturb the append-only XP ledger.
