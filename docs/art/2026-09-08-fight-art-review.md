# Fight art: the same traveller, a different treatment

**Later decision, 2026-09-08:** Ollie approved this direction (AD-027) and
adopted intent-only (AD-028). The current references are `design/style/`,
governed by `docs/art/visual-standard.md` and
`docs/product/2026-09-08-intent-only-combat.md`. The proposal/review below is
preserved as history; its numeric telegraph is superseded. The comparison
viewer now shows the approved, intent-only reference.

Date: 2026-09-08. Roadmap: `fi-fight-art-direction`.
Status: concept-stage proposal for Ollie's review, not implemented gameplay or
an approved production art anchor. AD-025 records the user's map-framing
choice; AD-026 records the AI fight proposal separately.

## What to look at

[Open the comparison](../../design/concepts/fight/2026-09-08-fight-comparison.html)
for the preferred map framing, the historical fight reference and the new
phone proposal. The same-traveller treatment board sits below them.

- [Proposed fight screen, v3](../../design/concepts/fight/2026-09-08-closer-hero-fight-iphone17pro-v3.png)
- [World versus fight treatment study](../../design/concepts/fight/2026-09-08-world-fight-same-traveller.png)

The selected map is **Closer map**, not Avatar-first. Preserve its balance of
visible body/gear and navigable surroundings. Selection of that composition
does not silently replace AD-010's character anchor, approve the whole A
look, or specify a calibrated camera height. The fight is a follow-on concept
using that same traveller as the continuity reference, not a second avatar.

The user's V Rising comparison concerned dimensional, human-looking miniature
avatars. It did not request vampire/gothic scenery. A fight can retain strong
human anatomy while changing the material and lighting treatment.

## What the contracts actually require

The governing reading is the [fight product spec](../product/2026-09-03-fights-monsters-and-loot.md),
the [September 6 decisions](../product/2026-09-06-grill-session-decisions.md)
(especially 31, 36 and 37), the [current art brief](../../research/art/ironroad-art-brief.md),
and the [historical reference addendum](../../design/fight/fight-screen-reference-addendum.md).
The product spec's September 6 amendment directs current art/layout reading
to the research brief; the old illustration is not a mechanics specification.

| Contract | Consequence for the picture |
|---|---|
| Pokémon-style near/far staging; budgeted turn choices akin to Slay the Spire | Player near-left, creature far-right, readable stage above actions. No exploration camera in a fight. |
| Same character geometry, growth state and equipped gear; two treatments (decision 37) | Keep identity, physique, clothing and weapon. Change projection, light and materials, not the person. |
| Orthographic battle, flat light, strongly outlined painterly character | Thick warm ink edges, stepped values, restrained highlights, legible limbs and weapon. Not the photoreal map image pasted over a painting. |
| Creature has idle and wound-up drawings (decision 36) | Show a genuine wind-up silhouette. Runtime needs two registered frames, not a fully animated creature attack clip. |
| Telegraph includes pose, move-kind icon and damage (decision 36) | The Anvil raises its arm; a physical-hit icon and 28 remain visible. Unknown move knowledge must not hide damage. |
| Gear supplies a fixed hand | A maul grants its two attacks, followed by Block and Catch Breath; no draw pile, discard pile or collectible deck. |
| Stamina is a fight-long pool with recovery | Do not depict a fixed three-mana reset each turn. HP, Stamina and Chi belong here; workout Energy and Move Points do not. |
| Top navigation folds away; persistent app frame remains | Keep bronze/stone side frame and bottom navigation; remove the four exploration tiles from the top. |

The creature's attack animation contract is a short forward/back translation,
hit jolt and death fade around the two drawings. Reduced Motion uses pose
changes and restrained scale feedback. These PNGs cannot demonstrate timing,
body sway, deformation, cloth, animation quality or accessible interaction.

## What is currently implemented

This is a source inspection, not a claim that the old art reference is a
screenshot of the current build:

- [FightStageView](../../Apps/iOS/Fight/FightStageView.swift) draws a gradient
  backdrop and uses `Image("WorldMapAvatar")` for the player. It is not yet
  the same equipped/growing live character rendered through the battle material.
  The enemy attempts a species image and falls back to a generic silhouette.
  Pending intent scales the enemy to 1.06; it does not select a distinct
  wound-up illustration. The lower plates occupy the same stage as the bodies.
- [FightScreen](../../Apps/iOS/Fight/FightScreen.swift) stacks enemy plate,
  stage, tell line, hand, actions and loadout. This is a sensible structural
  skeleton; the weakest part is the visual content and overlap within it.
- [FightCardView](../../Apps/iOS/Fight/FightCardView.swift) fixes cards at
  88 × 146 points. [FightHandView](../../Apps/iOS/Fight/FightHandView.swift)
  adds 8-point gaps and horizontal padding. Four cards require at least
  384 points, exceeding the 348-point preview well; important core actions
  can require scrolling. Small one-line names shrink further to fit.
- [FightIntentPanel](../../Apps/iOS/Fight/FightIntentPanel.swift) models
  unknown/revealed text, but does not yet display the damage number required
  by decision 36.
- [FightLoadoutStrip](../../Apps/iOS/Fight/FightLoadoutStrip.swift) still
  presents prayer toggles. [FightHand](../../Sources/IronroadCore/FightHand.swift)
  builds the four core actions and consumables, not the newer prayer cards.
- [FightPreviewData](../../Apps/iOS/Fight/FightPreviewData.swift) uses an
  unarmed local preview. That explains Punch/Kick there; it is not a reason
  to show them for an equipped maul traveller.

## Proposed improvement

Give the encounter a quiet, midtone forge floor and a larger full-body human.
Keep calves, boots, torso shape and maul unobscured. Put the player resources
in a slim strip below the stage rather than a plate across the legs. The
combat avatar should be more inspectable than the approximately 96-point
map-camera target: the prompt requests roughly 155–175 points of body height,
as a composition target, not a runtime measurement.

The creature is a clearly wound-up iron construct, with the same projection,
outline weight and painted density as the human. A compact intention badge
belongs beside it, not in a huge panel covering the figures. Show no
`STAGGERED` badge in this state: a staggered enemy cannot simultaneously be
advertising the attack it will skip. Do not invent an active `WARDED` state.

Four complete core cards should fit at the default hand position. Let names
wrap rather than shrink them beyond readability. A partial gold card and a
chevron can reveal that prayers and bag actions continue horizontally; there
is no hidden random draw system. The lower three source groups summarize
equipment, bag and prayer loadout; they are not another set of active toggles.

Keep the genuine stone/bronze phone shell and its familiar navigation icon
craft. The forge is a working place, with stone, timber and restrained furnace
colour, not an excuse to introduce a gothic theme. Player and enemy carry the
contrast; scenery stays quieter.

### State and numbers used in the proposal

The picture is an illustrative state, not an engine replay, a player account,
or approved balancing data. HP 109/140, Stamina 5/8, Chi 14/19, enemy HP 98/120,
incoming 28, Block 13 and Flee 42% are example values. Engine-driven runtime
values must replace them. TURN 3 is a presentation example, not proof of a
saved combat event sequence.

The four core card costs are taken from code rather than the old prompt:

| Card | Stamina | Relevant source / meaning |
|---|---:|---|
| Heavy Blow | 1 | `ItemCatalog.firstMoveStaminaCost`; iron maul's first move, Crush power 16. Power is not promised final damage. |
| Stagger | 2 | `ItemCatalog.secondMoveStaminaCost`; iron maul's second move, Crush power 12 and 25% stagger chance. |
| Block | 2 | `CombatRules.blockStaminaCost`; illustrative 13 Block for this turn. |
| Catch Breath | 0 | `FightHand`; restore 3 from `CombatRules.catchBreathRestore`, only as first play, ends the turn. |

See [ItemCatalog](../../Sources/IronroadCore/ItemCatalog.swift),
[CombatRules](../../Sources/IronroadCore/CombatRules.swift),
[FightHand](../../Sources/IronroadCore/FightHand.swift) and
[SpeciesRegistry](../../Sources/IronroadCore/SpeciesRegistry.swift).
The actual Anvil registry uses a Crush weakness, not the FIRE weakness in
the older illustrative research prompt. No prayer cost has been invented;
the extra card is only a gold/Chi affordance in this first viewport.

### Contract seams to settle before implementation

1. **Prayer model.** The newer art brief puts prayers in the hand, with a
   prayer source group below. The older product/addendum and current code use
   side toggles. This proposal explores the newer card direction; it does
   not authorize changing prayer rules, costs, drain or timing. Reconcile the
   product and interface contracts before building that part.
2. **Bottom tab.** The research brief says MAP selected; the current fight
   implementation and the reference addendum say BAG. This proposal retains
   BAG and the real app's Home/Log/Settings visual language. MAP remains on
   the exploration image only. Treat the discrepancy as explicit, not as a
   silently settled design decision.
3. **Intent knowledge.** The old reference hides intent damage. Decision 36
   supersedes that: damage and move kind are always visible; learned move
   name/flavour remains a separate knowledge concern. The proposal uses a
   known Hammerfall so both can be shown without ambiguity.
4. **Character look.** The newer map proposal is a continuity reference,
   not a newly approved style anchor. The board tests the two-treatment
   requirement against this candidate; a human still chooses the final look.

## Render/material target for a later implementation

The intended pipeline is **one canonical rigged body and equipment state →
two render configurations**, not separate hand-authored player sprites.
Do not fork the growth or wardrobe system to make the fight figure.

- World: perspective follow-camera; physically based material response,
  dynamic environmental light and soft dimensional shading.
- Fight: orthographic camera; fixed key light; three or four controlled value
  bands; warm dark outline with heavier silhouette than internal detail;
  subdued specular response with a deliberate metal glint; restrained paper
  grain and hard contact shadow. Preserve silhouette through all growth bands.
- Creature: paint idle and wound-up images over a camera-matched rough
  blockout. Register them on one ground pivot and scale; match line weight and
  value grouping to the battle avatar before adding detailed texture.

The material technique still needs an in-engine feasibility and performance
spike. These renders do not establish that a specific RealityKit shader,
outline implementation, mesh or frame budget works on a phone.

## Evidence and hand-off boundaries

Generated with the **imagegen skill, built-in imagegen mode**. Exact submitted
prompts and ordered reference paths are stored beside both PNGs as
`.prompt.txt`; the `Prompt:` values are JSON strings so embedded newlines are
reproducible without confusing the sidecar reference parser.

This is a refinement of the existing fight direction and a same-character
treatment comparison, not three new near-identical art candidates. The
preferred map/character proposal is deliberately the first reference to
preserve the user's latest continuity request; the old fight image supplies
historical staging only. No file in `design/style/` is replaced.

The comparison fits portrait mockups into the exact 201:437 phone ratio at
up to 402 × 874 CSS pixels without stretching. The historical fight art has
no complete system-safe-area shell and is shown contained, not cropped into
a misleading device capture. All numerical composition targets are
approximate until measured in the actual renderer.

Generation review, dimensions and verification results are recorded below.
App, engine, assets catalog and server remain
unchanged by this concept task. A branch release means the review, mockups
and their evidence are available, not that the production fight renderer is
finished or that the art is approved.

The roadmap-only master publish uses the repository's publishing script.
No Claude Artifact publishing tool is available in this session, so its
separate artifact URL cannot be refreshed; the regular roadmap page mirror
is published by the script.

### Output inspection

The final phone proposal is **851 × 1847 PNG pixels**, within 0.172% of the
requested ratio, not a native 1206 × 2622 device capture. The viewer makes the
tiny edge crop required for exactly 201:437 without stretching. The treatment
board is **1536 × 1024**. Original generated files are retained in the image
tool's output directory; repository files are copies.

At a 402 × 874 display, the final fighter is approximately **200 points**
head-to-boot, visually estimated from y≈478–905 in the source image. This is
larger than the 155–175 point prompt target; it usefully exposes gear and
calves, but the chosen map camera must not be increased to match it. The
battle stage uses about 35% of the screen, and its player resources sit
entirely below the feet. All four core cards and their correct 1/2/2/0 costs
are visible, with the fifth gold/Chi card edge revealing continuation.

The original generation showed 4 lit pips out of 7 beside the 5/8 label.
The first correction strengthened the human's outline and stepped shading,
and produced 5 lit out of 7; the final targeted correction adds the eighth
unlit pip near the Chi divider. The final empty pip is quite subdued and
close to that divider: actual UI should provide more breathing room and
equal contrast for all empty pips. Earlier versions are retained as
iteration evidence, not additional style choices:

- [First pass](../../design/concepts/fight/2026-09-08-closer-hero-fight-iphone17pro.png)
  and [exact prompt](../../design/concepts/fight/2026-09-08-closer-hero-fight-iphone17pro.prompt.txt).
- [Material/pip correction](../../design/concepts/fight/2026-09-08-closer-hero-fight-iphone17pro-v2.png)
  and [exact prompt](../../design/concepts/fight/2026-09-08-closer-hero-fight-iphone17pro-v2.prompt.txt).
- [Final pip correction](../../design/concepts/fight/2026-09-08-closer-hero-fight-iphone17pro-v3.png)
  and [exact prompt](../../design/concepts/fight/2026-09-08-closer-hero-fight-iphone17pro-v3.prompt.txt).

Remaining visual caveats, rather than claims of perfect contract conformance:

- The small equipped-armour icon retains shoulder caps despite the request
  for the exact sleeveless cuirass. Runtime must render item thumbnails from
  the actual equipped asset; the generated icon is not a new item design.
- The full-screen creature retains more specular detail than the flat-paint
  brief intends. The right-hand figure in the treatment board is the clearer
  material target. Its fairly mottled shading should become deliberate
  anatomical light/shadow bands in the real shader, not a skin pattern.
- Generated lettering and navigation icons approximate the shell. Several
  labels are serif-like rather than the actual app bitmap font. Reuse real
  SwiftUI typography and icon assets during implementation. Card-detail text
  remains small at phone scale; long-press detail and Dynamic Type behaviour
  need a separate layout check, not a claim based on these pixels.
- Four cards plus a prayer edge fit visually, but their physical hit targets,
  horizontal scrolling and larger text sizes have not been exercised. The
  illustration is not an accessibility or interaction test.

### Verification

- Concept prompt/reference validation passes, including all intermediate
  PNGs and exact-prompt JSON sidecars. Local comparison/review links resolve.
- `git diff --check` passes; the roadmap builder's `--check` confirms both
  generated pages match the graph.
- The full art validator still reports the same three pre-existing T-ART-03
  failures: AD-010, AD-011 and AD-012 use `accepted`, which the validator's
  status list does not support. No new breaches are introduced. This task
  does not silently repair that unrelated contract/validator mismatch.
- The comparison was rendered and visually inspected in a desktop browser
  at 1320 pixels wide, with 402 × 874 portrait wells. Browser inspection
  screenshots are temporary QA files, not additional generated assets.
- No Swift/runtime tests are claimed: this branch change is docs, static
  concept images, their prompts, local HTML viewers and roadmap evidence.
