# Iron Road — icon and identity exploration

8 September 2026 · Roadmap node `ch-brand-exploration` · Proposal for review.

**Latest: [revision 05 — straightening the accepted rich icon](revision-05/README.md).**
Ollie preferred revision 04's rich treatment but still saw a slight kink in the
barbell. Revision 05 adjusts the grip and far sleeve against the shaft's
extended centreline while preserving that composition and material treatment.

Ollie rejected the flat maul and sparse black backdrop of revision 03. His
requested direction is the original icon's rich, dimensional iron, blue steel,
brown leather, stone, metal frame and gold lettering, with straight maul
geometry and an interesting diagonal road filling the backdrop. The original
app icon is the style authority for further edits. The flat concepts below
are retained as rejected design history, not a direction to develop.

Open [the interactive review](index.html) to see the identity board, compare
both proposed icons against the shipped FS artwork, and switch between rounded
square, circle and square crops. The small previews render at 60, 40 and 32 CSS
pixels at 100% browser zoom.

## Initial recommendation (superseded in part by revision 03)

Make the **barbell maul** the identifying symbol of Iron Road. Use the painted
maul as the primary app-icon direction and develop the stamped maul into a
companion brand mark. Pair them with the sturdy, chisel serif **IRON ROAD**
wordmark explored in the board. The proposed line is **Strength, earned.**
Supporting description: **A world powered by your training.**

The maul is unusually specific to this product: recognisable gym plates become
the head of a fantasy weapon, with leather wrapping at the other end. It carries
the fitness and battle ideas together. The word “Road” can carry the long-journey
idea in naming, copy and composition; the small icon needs just the weapon.

This completes an exploration, not approval or installation of a new identity.
The original app artwork, source images, display names and Swift views are
unchanged by this study.

## What is there today

The audit inspected the shipped iPhone and Watch PNGs, the preserved icon and
item artwork, the design bundle, an existing phone demo capture, the shared
style definitions and the painterly character concept. The demo capture is
historical design evidence, not a fresh screenshot of today's installed app.

| Surface | Finding | Proposed improvement |
| --- | --- | --- |
| `AppIcon.appiconset/AppIcon.png` and `WatchAppIcon.appiconset/WatchAppIcon.png` | Both contain the same large gold FS letters, a long diagonal maul, a silver frame and cracked stone. | Let the maul occupy the icon; remove initials and the decorative frame. |
| `design/items/ironbound-barbell-source.png` | The original maul is already isolated as an equipment item. The plates, steel shaft, leather wrapping and loop define the object. | Preserve that construction, strengthen its silhouette and shorten the shaft/loop for a compact mark. |
| `Apps/Shared/IronroadStyle.swift` | Warm charcoal, stone, parchment, bronze and bright yellow already form the UI palette. | Use the quiet material colours for the brand and keep bright yellow meaningful for gameplay figures. |
| `project.yml` | Both app display names already read `Ironroad`. | If this direction is selected, use the user's two-word `Iron Road` on visible surfaces. Internal code and bundle identifiers need no branding rename. |
| `Apps/watchOS/WatchSkillGridScreen.swift` | The title reads `IRONROAD`. | Align visible word spacing with `IRON ROAD` when the identity is implemented. |
| `design/Ironroad Mockups.dc.html` and existing phone demo | Stone panels, gold highlights and bitmap game lettering establish the game's nostalgic interface. | Add the new brand at identity surfaces. Preserve the gameplay visual language during this icon change. |

The user described the RuneScape sword homage; the design preserves the
single-weapon idea and the user's maul construction. The new wordmark explores
its own broad wedge serifs and angled R legs.

## Concepts

| Asset | Role | Strength | Remaining refinement |
| --- | --- | --- | --- |
| [Painted relic](painted-maul-v2.png) | Recommended primary app-icon direction | Tactile iron and leather feel like a game item. Pale plate edges separate from the dark background. | Review the head-to-grip balance and simplify any detail that disappears on the actual device. |
| [Iron stamp](stamped-maul-v2.png) | Companion emblem, alternative app icon and possible Watch direction | Broad gold shapes and negative cuts remain clearer at small sizes. | Redraw as real vector paths, remove residual generated texture and unify the exact silhouette with the painted icon. |
| [Identity board](identity-board.png) | Wordmark, lockup, palette and voice exploration | Shows how the icon can belong to an identity beyond the home screen. | Redraw the chosen lettering and refine spacing. This is raster concept lettering, not a finished font or vector logo. |

The first rendering had an overlong shaft and wrist loop. A targeted second
pass shortened both and gave the silhouette more margin for circular crops.
Only the revised standalone icons are included in this review package.

The board's tiny icon mockups are illustrative: generated layouts can alter
geometry, texture and colour. Use the separate PNGs for the crop comparison.
The board also draws thin outline rings around those mockups; those are
presentation elements, not part of the proposed icon masters.

## Brand language

- **Name:** Iron Road in prose; IRON ROAD in the wordmark. Spell it out where a
  name is needed; let the maul provide the small symbol.
- **Lettering:** broad, sturdy wedge serifs with restrained forward movement in
  the R legs. Keep detail out of the letter counters and give the two words
  enough space. The board is a proposed custom drawing, not a named typeface.
- **Palette:** charcoal `#141109`, iron `#55524A`, parchment `#F2E6C9`, old gold
  `#B6924A`, leather `#8A5134`. The first three are existing style tokens. Gold
  and leather extend the current material treatment. Exact swatches are in the
  HTML; generated raster colours are approximate.
- **Material:** broad iron planes, warm leather and quiet backgrounds. Keep
  surface texture subordinate to the silhouette.
- **Voice:** calm, earned progress. “Strength, earned.” describes the fantasy
  without telling the user what exercise, load or schedule to perform.
- **Placement:** standalone maul on the app icon; mark plus wordmark for a
  welcome/about surface; compact mark for secondary brand identification.
  Gameplay navigation icons should keep their functional meanings.

The nostalgic game lettering and skill artwork can coexist with a distinct
brand wordmark. This proposal does not settle a wider UI redesign.

## Alternatives considered

- **Replace FS with IR:** continues the crowded letter-plus-object composition
  and makes the weapon compete with initials again.
- **Put the full name inside the app icon:** helps a large illustration but
  loses the name at the small sizes where an app icon must work.
- **Add a literal road:** initially omitted to give the weapon more room.
  Ollie explicitly requested it in the next revision, so revision 03 places a
  quieter road beneath the brighter maul. This is now part of the requested
  icon direction.
- **Add a crest, shield or crossed weapons:** adds more concepts while reducing
  space for the distinctive weight plates and grip.
- **Use the existing long maul unchanged:** retains identity, but its long
  shaft and loop spend too much of the square on thin shapes.
- **Use only the stamped treatment everywhere:** improves simplicity, but
  loses some of the material character that makes the app feel like a game.

## Production follow-through after a visual choice

1. Finalise a shared silhouette, with clear plate separation, substantial grip
   and sufficient circular-crop margins. Redraw the companion emblem and
   wordmark as vector assets.
2. Prepare the selected Apple icon delivery format and appearance variants.
   The current repository consumes opaque 1024 × 1024 catalogue PNGs. These
   generated concept sources are 1254 × 1254, so they are not drop-in prepared
   app-icon exports. No platform mask is baked into the standalone concepts.
3. Verify small-size recognition in the installed iPhone and Watch launchers,
   including platform appearances. Browser crops are a useful comparison, not
   proof of installed rendering.
4. Replace both catalogue masters and preserve new versioned source art;
   update `Apps/Shared/SkillAssets.md`. Align visible `Ironroad`/`IRONROAD`
   labels with `Iron Road`/`IRON ROAD`. Historical Fitscape research files can
   remain clearly marked as historical references.
5. Check the normal iPhone and Watch builds for the resulting asset and display
   name changes. There are no runtime changes in this exploration to compile.

Apple recommends a simple core idea expressed through a small number of shapes;
that supports giving the maul the whole icon. Current guidance also covers
platform-specific shape and appearance preparation:
[Apple's app icon guidelines](https://developer.apple.com/design/human-interface-guidelines/app-icons).

## Provenance and validation

All three new PNGs were made with the built-in `image_gen` tool. No API/CLI
fallback was used. The user's existing maul was the structural reference.
[prompts.json](prompts.json) records the complete initial prompts, targeted
refinement prompts, identity-board prompt and output mapping. Original generated
files remain in the generator's default directory; the selected deliverables
are copied into this repository worktree.

The icon sources are opaque 1254 × 1254 PNGs. The identity board is a 1536 ×
1024 PNG. Visual review checked the one-ended plate/shaft/grip construction,
absence of FS from the new work, the wordmark spelling, the shorter silhouette
and the square/circular presentations. Browser validation is recorded in
[validation.md](validation.md).
