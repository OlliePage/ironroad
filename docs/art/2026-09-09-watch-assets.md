# Watch production asset contract

**Date:** 2026-09-09. **Direction:** accepted by Ollie in this conversation.
**Revision:** 02 plus accepted density corrections. **Production status:** the
native exports and current presentation are accepted as AD-018 and preserved on
`master` through PR #62. Exact prompts and generation stages remain in the master
art folder; the [native asset manifest](../../design/reviews/2026-09-09-watch-native-master/asset-manifest.json)
pins actual exports, hashes and call sites. The [completion tracker](../product/2026-09-09-watch-native-implementation.md)
retains unfinished body variants and feature data requirements. Physical acceptance
is recorded separately from art approval.
**Related:** [screen contract](../product/2026-09-09-watch-visual-contract.md),
[originals](../../design/concepts/watch/2026-09-09-reference-contract/README.md),
[art pipeline](art-pipeline-contract.md), [rubric](critique-rubric.md).

## 1. What "reproduce" means

Reproduce the illustrated quality, bronze material, lighting, restrained palette,
depth and composition in running watchOS screens. Preserve the accepted reference
features, with the explicitly listed mechanic/layout adaptations. The screenshots
are flattened, small references, not layered production masters. Enlarging a crop
cannot manufacture the missing detail. New clean artwork may be required, guided
by the relevant originals; provenance must say whether an asset was reused,
generated, repainted or exported from the established character source.

All text, values, progress and hit targets remain native and data-driven. Never
ship a whole-screen bitmap with invisible buttons or painted-in XP/levels. Native
gradients, shapes and cap-inset textures may reproduce frame materials where
they give a faithful, scalable result. Decorative complexity is judged by the
native result, not the number of image files or effects used.

## 2. Asset register

Each row becomes a production manifest entry during its feature. "Audit/reuse"
requires native-scale comparison; being in the existing asset catalogue is not
automatic visual approval. Logical IDs below are permanent; physical filenames
and existing asset names are recorded in the manifest, not duplicated in views.

| Asset ID | Deliverable / source | Reference / native use | Delivery |
|---|---|---|---|
| WA-01 | Dark charcoal panel material, warm inset, bronze edge and restrained highlight; native scalable treatment with optional clean texture | R03/R05/R08; island and cards, empty/loading states included | W0, reused W1–W9 |
| WA-02 | Golden Energy boot; audit `Energy/RecoveryEnergyBoot.imageset`, replace only if it fails the reference comparison | R03; island at 16–24 pt, detail hero at 49–72 pt | W0 |
| WA-03 | Moon recovery illustration, text-free; accepted existing moon art | R01/R02; Recovery illustration at 40 pt after Ollie's density review | W0 |
| WA-04 | Distinct illustrated Move Point token; readable beside boot, no duplicate boot or misleading coin | R03 material family; compact island icon and 32 pt summary map after Ollie's density review | W1 |
| WA-05 | Fifteen skill illustrations, one per `Skill.allCases`; audit current `Skill*.imageset` family before commissioning replacements | R05/R06/R09; 24–42 pt tiles and 56–72 pt hero | W3; W0 audits sample Chest/Endurance/Prayer |
| WA-06 | Character portrait from approved current appearance and actual worn state, clean alpha and matching light | R11 / Review 03; Home at 48–80 pt, full-body W5 paper doll | W2/W5; existing character pipeline owns source |
| WA-07 | Gold radial rays / illumination on black behind a large skill icon, replacing parchment; native animation or clean alpha layer, no text | R06/R08; canonical level-up screen | W4 |
| WA-08 | Worn item illustrations covering the actual exposed catalogue; retain recognisable slots and material differences | R08; paper-doll slot rails, actual held weapon and item detail | W5 |
| WA-09 | Scroll/casket illustrations and real completion state; no invented reward object | R04/R08; active-scroll card | W6 |
| WA-10 | Empty / unavailable art treatment using the relevant truthful icon family; no fake filled slots or success check | R02/R04/R08; all applicable destinations | Each owning feature |
| WA-12 | Hit-points heart and combat sword; heart is a new proposed raster, sword reuses EquipmentWeapon | Review 06; slim four-stat island and character detail | W1 |
| WA-11 | History/chart/next-unlock icons only where existing artwork cannot pass | R07/R08/R10; row/chart/requirement detail | W8/W9 |

The three sampled skills do not license a three-skill production grid. W3 must
cover all fifteen: Chest, Back, Shoulders, Biceps, Triceps, Forearms, Quads,
Hamstrings, Glutes, Calves, Core, Endurance, Conditioning, Flexibility and Prayer.
Use `Skill.allCases` to validate the exact set once at the asset boundary.

### Revision 02 candidate register

- Paper doll: [dark equipment illustration](../../design/concepts/watch/art/2026-09-09-paper-doll-mace.png)
  and [exact edit prompt](../../design/concepts/watch/art/2026-09-09-paper-doll-mace.prompt.txt).
  The [first draft and prompt](../../design/concepts/watch/art/2026-09-09-paper-doll-draft.prompt.txt)
  preserve the generation lineage. Its baked checkerboard was rejected; the selected
  master candidate uses an opaque dark field. Both calls used built-in image_gen.
- HUD heart: [illustration](../../design/concepts/watch/art/2026-09-09-hit-points-heart.png)
  and [exact prompt](../../design/concepts/watch/art/2026-09-09-hit-points-heart.prompt.txt),
  generated with built-in image_gen against the user's selected HUD reference.
  The HTML frames its generous source padding and uses screen blending on dark.
- These began as proposed source assets. Their native exports are now part of
  AD-018's accepted presentation, with intentionally opaque dark character fields
  and the heart's blend treatment documented in the manifest. That concrete
  acceptance supersedes the earlier generic clean-alpha requirement for these
  exports. The same validated equipment state selects the held mace or unarmed
  image; training-driven body appearance remains a separate contract.
- The paper-doll look is specific to the user's Watch equipment review. It does
  not silently replace the established painterly source for the open-world game.

## 3. Files and provenance

The following are delivery paths, not files claimed to exist in this package:

| Kind | Path |
|---|---|
| Unmodified reference originals / hashes | `design/concepts/watch/2026-09-09-reference-contract/references/`, `references.json` (present now) |
| Generated candidates and exact prompts | `design/concepts/watch/<date>-<asset-id>-<variant>.png` plus `.prompt.txt` |
| Accepted subject anchors | `design/style/watch/<asset-id>.png`, with decision-log reference |
| Production source exports / manifest | `design/production/watch/<asset-id>/`, `design/production/watch/manifest.json` |
| Watch-only imported images | `app/sources/watchOS/WatchArt.xcassets/` |
| Shared existing skill/energy assets | `app/sources/Shared/SkillAssets.xcassets/` (preserve phone appearances unless separately approved) |
| Shared native frame/material implementation | Existing `WatchWorkoutStyle` when merged, or `app/sources/watchOS/WatchArtStyle.swift` for a bounded independent W0 implementation |
| Native evidence and decisions | `design/reviews/<date>-watch-<feature>/` |

The manifest schema is fixed before production: `schemaVersion`, `assets`.
Each asset has `id`, `referenceIds`, `kind` (`raster`, `native`, `characterStill`),
`status` (`candidate`, `accepted`, `integrated`), `sourcePaths`, `sourceSHA256`,
`promptPath` (null for nongenerated source), `authoringMethod`, `licenceOrOrigin`,
`approvalEvidence`, `nativePointSizes`, `exports` (path, pixel width/height,
scale, colour space, alpha, SHA-256), `productionCallSites`, `capturePaths`.
IDs are unique; reference IDs must resolve; every path and hash must validate.
Native materials name their source file and revision instead of a fictitious PNG.
Character stills additionally name appearance revision, source asset fingerprint
and baked frame/camera. Do not persist a new independent character appearance.

For generated imagery, save the exact prompt and reference list returned/used,
not a reconstructed prompt. User-supplied references have honest import sidecars:
original prompt unavailable, source was this conversation. Generated candidates
are never silently promoted to accepted. Original input images remain unchanged.

## 4. Export and rendering requirements

| Property/state | Required output | Evidence |
|---|---|---|
| Small reference lacks clean pixels | Recreate/retouch from reference; retain original for comparison | Source/candidate/approval lineage |
| Hero raster | Clean source master with adequate detail for largest use; at least 512 px source for newly authored standalone hero art | Source dimensions + native capture |
| Icon / cutout | Correct alpha; no white/black matte fringe, padding waste or clipped silhouette | Alpha-bound inspection on dark and light diagnostic backgrounds |
| Watch import | Export at the actual point size × device scale; include correct catalogue scale metadata; no full 1024 px plate for a 20 pt icon | Manifest/catalogue/dimension validation |
| Colour | Consistent sRGB output for authored rasters; native tokens recorded once | Export metadata and in-app comparison |
| Pixel-authored icon | Integer-consistent export and appropriate interpolation; no blurred edge from a rescale | 1:1 native crop |
| Painterly portrait / moon scene | Smooth detailed material and silhouette, no forced pixel filter | 1:1 native crop |
| Resizable panel | Rounded-corner and edge detail survives compact/wide/large-text sizes without stretching ornaments | Three native captures |
| Raster contents | No baked labels, progress, time, page dots, device bezel or values | Asset visual inspection |
| Missing asset | Test/review fails for required art; runtime remains usable with explicit unavailable state | Deliberate missing-asset proof |
| App footprint | Record added compressed bundle bytes and decode dimensions; investigate accidental full-canvas padding or duplicated exports | Before/after bundle inventory |

Use the existing game font for prominent headings/figures when legible, native
text styles for secondary explanations and accessibility. New primary labels
and resource values must not be shrunk below 12 pt to make a composition fit.
Use a 30 pt visible resource rail within a 44 pt-high interaction area. Four
44 pt-wide targets fit the 46 mm preview. On 40 mm, use one full-width target
opening the labelled four-stat detail; at larger text use a scrolling two-by-two
panel. Inventory reflows from four to three to two columns. Allow layout
growth instead of miniature type. The first native proof fixes exact geometry
from the 40 mm screen, then validates the 46 mm version and enlarged text.

## 5. Production and visual review workflow

1. Audit source assets at every intended native size; record pass/rework per ID.
2. Create missing artwork using the selected references. For a new subject such
   as Move Points, provide distinct candidates as required by the existing art
   pipeline; do not ask Ollie to reselect the already accepted general style.
3. Present clean candidate assets and their intended context together. Record
   Ollie's choice against the concrete files. Reuse existing accepted anchors.
4. Prepare exports and validate manifest, alpha, catalogue membership and sizes.
5. Integrate into the named real native screen and capture the exact app build.
   If geometry source changes, preserve the separate geometry/integration-session
   requirement of art pipeline §2.3; normal UI implementation creates no new body.
6. A separate critic uses the fixed existing icon/character rubric on the app
   captures. Record mean/lowest scores and specific defects. The maker does not
   self-approve the art. User acceptance is recorded against the native result.
7. Iterate until visual and functional gates pass; then release the feature's
   node with evidence. A rejected asset is unfinished work, not a new style.

Existing art-pipeline §2.1/§2.5 remains authoritative. The present acceptance of
references is the style-direction decision, not approval of future exports.
Candidate generation, integration, capture and correction should proceed without
permission questions until there is a concrete choice or finished screen to judge.

## 6. Native comparison contract

Each feature delivers unmodified screenshots from real Watch scenes on 40 mm and
46 mm simulators, at default and enlarged text, plus Reduce Motion. Include both
screenfuls if the reference becomes a scrolling layout. The comparison includes
reference ID, app commit, manifest revision, fixture/data revision, simulator OS,
point/pixel dimensions, date and captured state. Live credentials and personal
workout data must not be embedded in the public roadmap preview.

The comparison checklist is fixed now:

- [ ] Same intended focal element and hierarchy as the reference adaptation.
- [ ] Icons have comparable silhouette clarity, shading and material detail.
- [ ] Bronze edges and dark panels have depth without muddying the foreground.
- [ ] Character/recovery illustrations read at actual size, with no unrelated
  avatar substituted for the player's appearance.
- [ ] Gold emphasis is reserved for meaningful values, focus or celebration.
- [ ] Font family, size, contrast and spacing remain readable on 40 mm.
- [ ] Rounded edges, system time, native Back and island targets remain clear.
- [ ] No sampled reference number, invented resource, baked label or placeholder.
- [ ] Animation retains visual polish and obeys Reduce Motion; no continuous
  decorative work while the screen is inactive.

Pixel equality against a flattened concept is not the criterion: the approved
adaptations deliberately change labels, data and layout. A small snapshot diff
against an accepted native baseline can catch later regressions, but cannot by
itself certify equal artistic calibre. Retain side-by-side evidence and the art
director's concrete verdict as well as automated checks.
