# Ironroad asset inventory and production brief

23 September 2026 · Planning proposal · Roadmap `ch-asset-inventory-plan`

**Recommendation:** finish the art players already encounter in rewards and equipment, reuse the approved Armoury, then complete one Lowlands journey and encounter slice. Expand the world only after that slice works at phone scale. This is a production brief for review, not approval to generate the whole backlog or change gameplay.

## What was counted

The tracked baseline is master commit `b43ab578f834b75e69c03f1bdabaef19b256dd81`. Active art branches were inspected separately on the same day. A source reference or asset catalogue entry proves repository wiring, not an installed-device result. No new device qualification was performed for this inventory.

| Evidence | Count | Meaning |
|---|---:|---|
| Tracked media files | 714 / 485,983,567 bytes | Includes concepts, screenshots, studies, exports and videos; **not 714 finished game assets** |
| Distinct media hashes | 658 | Byte identity only; does not establish semantic uniqueness or approval |
| Native catalogue entries | 67 across 7 catalogue names | 63 distinct names; four entries are repeated complication resources |
| Registered items | 45 | 13 weapons, 9 armour, 3 food, 5 potions, 4 lamps, 3 fragments, 7 cosmetics, coins |
| Registered creature identities | 18 | Nine bosses and nine lesser enemies; none has a matching native species illustration |
| Approved Armoury artwork, separate PR | 48 | Approved pictures; zero IDs overlap the 45 baseline items; all have null game mappings |

The reproducible census files are [all tracked media](asset-files.csv), [native catalogues and source references](native-assets.csv), [registered items](registered-items.csv), [creatures](creatures.csv), [approved Armoury](approved-armoury.csv), [production batches](production-backlog.csv), and [count definitions](census.json). These are dated snapshots, not a new runtime database.

## Current coverage and expected coverage

| Area | What exists | Expected finished result / gap | Treatment |
|---|---|---|---|
| Navigation, skills and equipment slots | 15 skill logos plus HeadlineFitness; 8 navigation glyphs; 11 worn-slot glyphs; 2 recovery marks; brand/app icons and RuneScape-style font | Consistent, legible controls on supported devices | Reuse; check exports and target membership, do not redraw the UI family |
| Kinetics forge | 9 images: six balance stages plus forge, hammer and molten-stage sheet; code draws effects | Complete forge presentation at actual sizes | Reuse and qualify; keep sparks/lighting procedural |
| Ordinary Bag | Boots and four lamp IDs resolve to two pictures; other 40 IDs fall back to a crate | Each retained registered item has a recognisable identity | 39 IDs need dedicated art; Barbell needs existing-art mapping |
| Equipment / Armoury | Existing Ironbound Barbell picture in a separate equipment flow; approved pack of 48 pictures on PR #144 | Inventory pictures and visible worn equipment are separate deliverables | Export/adopt the pictures first; wardrobe follows body freeze |
| Player character | Procedural baseline, 3 demo garments, 5 demo props, 17 prototype clips; accepted authored sculpt and locomotion work on PR #52 | One approved growing human and kit across map, fight and equipment cameras | Continue authored work; no fresh body commission |
| Enemies and fights | 18 identities, common silhouette fallback, transformed poses, gradient arena | A distinct idle and windup drawing for each identity, grounded in its arena | First Moor Bandit and Anvil: 4 selected drawings, 2 blockouts, 2 arena treatments |
| World | 8 biome definitions, 102 scenery/marker IDs, 3 generated region JSON files, 6 vista JSON files, 9 diagnostic previews | Readable routes, biome landmarks and interaction states in the approved framing | Settle drawn-prop route; complete Lowlands before other biomes |
| Random events | 6 visitor identities; Roadwarden has 7 bundled images plus 5 review-only layers | Complete encounters, including rewards, layer registration and required motion | Finish Roadwarden qualification; other 5 visitors wait for encounter briefs |
| Skill pets | 15 skill identities, shared procedural pet glyph | Distinct collectible companions if pet presentation is retained | Design a small coherent family; 3 pilots, then remaining 12 |
| Clues | 4 templates with existing quest glyph/text | Clear clue/reward distinction | One common scroll/casket vocabulary may suffice; four seals are optional |
| Exercise pictures | 13 illustrated exercises on unmerged work, with a local resolver | Art for supported exercise IDs, sensible fallback for all others | Reuse 13; verify approval and actual log presentation before expanding |
| Diaries / milestone rewards | PR #125 specifies 7 additional cosmetic rewards but supplies no diary artwork | Named reward objects once that feature and rewards are accepted | Keep conditional; do not add these to the baseline item count |
| Effects and sound | Existing procedural animation/haptics; no tracked audio files in census | Readable feedback for implemented actions | Audit in context; new audio is optional and outside the first visual batches |

Sources: [shared assets guide](../../../app/sources/Shared/SkillAssets.md), [ItemCatalog](../../../game/sources/IronroadCore/ItemCatalog.swift), [Bag image resolution](../../../app/sources/iOS/PhoneBagItemDetail.swift), [SpeciesRegistry](../../../game/sources/IronroadCore/SpeciesRegistry.swift), [fight stage](../../../app/sources/iOS/Fight/FightStageView.swift), [world contract](../../world/world-contract.md), [world registry](../../../tools/world/ironroad_world/contract.py), [character handover](../../character/avatar-handover.md), and [Roadwarden export review](../../../design/reviews/2026-09-15-roadwarden/assets.md).

**Release visibility matters:** the normal Release root uses the closed-world screen. Map/fight access is gated by DEBUG preview state in [PhoneRootScreen](../../../app/sources/iOS/PhoneRootScreen.swift). Bundled development-preview art must not be reported as a released playable world. Likewise, no live-device claim follows from this inventory.

## Items: the immediate hole

Across Bag and the separate equipment flow, six logical IDs have some artwork, using just three distinct pictures: four lamps share RoadwardenLamp, boots use RoadwardenBoots, and Ironbound Barbell uses EquipmentIronboundBarbell. There are **no native `Item_<id>` image sets**. The Barbell still falls back in the ordinary Bag. This accounts for both the 39 missing identities and 40 crate fallbacks without treating them as contradictory counts.

| Batch | Missing baseline identities | Count |
|---|---|---:|
| Session rewards | Preservation Potion, Bonus XP Potion, Iron Frame Fragment, Ash Icon Fragment, Moor Palette Fragment | 5 |
| Food and fight potions | Bread, Stew, Pie, Strength Draught, Hawkeye Tonic, Stoneskin Draught | 6 |
| Currency | Coins; first confirm its distinction from Kinetics | 1 |
| Legacy equipment | 12 weapons plus leather/chain/plate head, body and legs | 21 |
| Cosmetics | Tattered Cape, Llama Wool Scarf, Stoker's Gauntlets, Quarryman's Ring, Ironbelly Sash, Willow Wreath | 6 |
| **Total** | Exact IDs and existing art are recorded in registered-items.csv | **39** |

The first five fill every currently artless session-drop reward type, with fragments also serving clues. Four differently coloured lamp variants are lower priority because lamps already have a usable shared picture. For the 21 equipment items, decide whether each coexists with the new Armoury or is deliberately replaced before commissioning art; visual resemblance alone is not an ID migration.

### First five briefs — proposals for art direction

All are single objects, matte, restrained and readable without a text label. Use the approved item-art anchors; retain worn iron, leather, bone, ash and dull cloth colours. Avoid neon glass, cartoon faces, rarity borders baked into art and tiny lettering.

| Item | Proposed silhouette | Proposed distinguishing detail |
|---|---|---|
| Preservation Potion | Low, broad stoppered bottle with a protective wire cradle | Cloudy moss-green liquid, worn bronze seal; stable/heavy outline |
| Bonus XP Potion | Narrow angular phial with a tied neck | Dull amber liquid and parchment tie; taller outline, not a recolour of Preservation |
| Iron Frame Fragment | Broken L-shaped iron corner | Two rivets and a clear snapped end; visibly part of a frame |
| Ash Icon Fragment | Chipped square tablet | One broad ash-grey incised mark; no miniature interface screenshot |
| Moor Palette Fragment | Broken pigment tile | Three broad earth/lichen/slate patches; shape differs from the other fragments |

These are briefs, not new names, effects or approved looks. The contract requires at least three meaningfully different candidates for each new subject. Thus five selected icons means **at least 15 initial candidates**, followed by selection and any necessary revisions. The first generation run should present the two potions' six candidates to settle the shared bottle vocabulary before finishing the fragments.

## Approved and in-flight work to preserve

| Source / revision inspected | Existing material | Status and next action |
|---|---|---|
| [PR #144](https://github.com/OlliePage/ironroad/pull/144), `5e25f7f6ec96876792bb27a6b99c850819936aca` | 48 approved image masters with prompt sidecars, asset manifest and asset-store preparation | Open. Artwork approval AD-032 is recorded. Game mappings are null and runtime_ready is false; names/statistics in balance-draft remain proposals. Prepare derivatives and integration proposal without silently accepting mechanics. |
| [PR #52](https://github.com/OlliePage/ironroad/pull/52), `ccfd98755eea4a211495464e15c1f857dc77f983` | Authored body, four source locomotion clips, historical muscle studies and an accepted rounded-muscle sculpt | Open draft, stacked on #50 and conflicting at inspection. Continue the accepted sculpt and finish its importer/renderer path; older studies are not alternative approvals. |
| [PR #50](https://github.com/OlliePage/ironroad/pull/50), `0f4ac9b2aad966c0631ccd44ad5854bdce4f7b26` | Three runtime-proof USDZ derivatives, manifest, five phone screenshots and measurement receipts | Open. Evidence uses the older technical mannequin, five legacy growth weights and two proof clips. Useful pipeline proof, not native qualification of the accepted newer sculpt. |
| [PR #122](https://github.com/OlliePage/ironroad/pull/122), head `0c0b2566` | 13 exercise masters, 13 clean 64px icons, one sheet and four mockups | Open draft; source described as awaiting review. Do not commission these same 13 again. |
| Local `claude/exercise-pictures`, `34e2cae1af6890371d6d93cf3adf2a45c8a4c116` | Same source art plus 13 Exercise image sets and an Adventure Log resolver | **Locally marked approved, integration unmerged.** No direct user-approval record found in inspected provenance; no PR found for this branch. Verify that decision and actual workout rendering before adoption. |
| [PR #125](https://github.com/OlliePage/ironroad/pull/125), head `810e37a5` | Diary specification and server receipts; seven proposed cosmetics | Open draft. No authored diary pictures; reward names/art explicitly provisional. |

The accepted muscle source is `design/authoring/2026-09-09-rounded-muscles-v4/muscles.source.glb` on PR #52, SHA-256 `8b7c7c081cb6b5da27d0b1b64c6f9f365fcfd02327ea06117a1df6bf8618808a`. Its adjacent approval record pins source, script and review images. It contains nine growth targets, including independent quads, hamstrings, glutes and calves. Preserve that choice. Its AD-027 label collides with master’s AD-027 visual-standard decision: reconcile the identifiers while preserving both decisions and hashes.

The approved Armoury contains six five-piece sets (two each for Strength, Prayer and Endurance), six weapons, three capes and nine other objects, including shakes, creatine, whey, chalk and lifting gloves. The requested expansion supplied five weapons; the earlier Blued-Steel Barbell is the sixth. Of the original 99 proposed new items, 31 appear in this pack and 68 remain SVG-only; the other 17 approved images are later concepts. The **68 are a design reserve, not a mandatory art order**. The old 141-row concept table groups fragments: its 42 existing rows represent 44 non-coin IDs, then coins brings the current catalogue to 45.

## Character, world and encounter dependencies

**Player:** baseline bakes contain three actual atlas directories and ten sheets; ten index entries are not ten delivered variants. Only the journey bake covers all 17 prototype clips; the two equipment bakes are idle-only, and the baked path is DEBUG opt-in. On the authored branch, finish muscle-channel propagation, import/conversion, UV seam validation, face/materials, mixed-growth pose conformance and locomotion foot-sliding before freezing the body. New wardrobe should fit that body. An inventory icon does not supply a garment mesh, texture or animation.

**World:** the 102 unique registry IDs comprise 24 markers, 24 ruins, 21 rocks, 15 trees, 12 structures and 6 lights. Six biomes have 12 IDs each; Still Grove and Forge Road have 15 each. No world GLB/GLTF/USDZ/OBJ/FBX meshes are present under design/assets/world. The existing region/vista JSON and diagnostic route previews prove generation, not a finished environment. `wd-props-2d` remains an open drawn-versus-mesh choice; select the route before producing the registry wholesale. Reusable families and variants should serve multiple IDs.

**Lowlands pilot:** the [authored region](../../../app/sources/Shared/Orchestration/WorldMapRegion.swift) names Moor Bandit and Anvil. Make those two enemy identities first, with idle/windup poses over two rough blockouts. Select two arena treatments tied to their locations. Cover the 12 moor marker/rock/ruin/tree IDs, plus only interaction states actually visible in that slice. Trail stone, fire, bedroll, anvil, stall/cart, chest open/closed, cairn/sign, gate open/locked, loot pile and orchard/spring cues are an interaction checklist, not automatically additional unique assets. Reuse the existing map parchment and closed gate.

**NPCs and visitors:** four world roles are pedlar, smith, pilgrim and sentry. The six random-event visitors are Floating Llama, Roadwarden, Stoker, Quarryman, Ironbelly and Willow. They are different registries, not ten completed portraits. Start world NPC art with the Lowlands pedlar; complete other encounters only when their authored flow calls for them.

**Roadwarden:** seven bundled assets are all consumed, but profile assignment, alpha edges, native composite and device review remain open. Five extra layers are review-only; the requested sky/ridge, road, ground and grass separation is incomplete. The lid/base hinge mismatch needs a matched inside-lid pose or mesh, and no farewell arm/staff-transfer rig exists. Finish those particular gaps instead of recreating the whole encounter.

## Brainstorm: three production routes

| Route | Benefit | Cost / weakness |
|---|---|---|
| Complete the entire catalogue first | Lots of new objects to browse | Commits to speculative 68-item reserve, unresolved body/world choices and unapproved mechanics |
| Finish the 3D world first | Resolves the most complex technical dependency early | Leaves routine rewards as crates while character/world qualification proceeds |
| **Reward loop, then one Lowlands slice** | Immediate visible improvement; proves item style, wearable fit, encounter art and world framing in bounded batches | Requires explicit reuse/integration work alongside image production |

Recommend the third route. Run a new-icon lane alongside an existing-art adoption lane. Finish the five reward icons and preview the approved Armoury exports first. Then fill six staples and retained current equipment, finish Roadwarden and continue the accepted body. Use the first fitted set, two enemies and one biome as the expansion gate. No full rebuild of the existing UI, no new body from scratch, no 18-enemy animation rigs, and no automatic commission for every old concept.

## Deliverable and approval boundary

The [production plan](../../superpowers/plans/2026-09-23-game-asset-production.md) defines batches, dependencies, outputs and acceptance. The order, first-five briefs and Lowlands slice are proposals for Ollie’s review. Existing artwork approvals remain in force; new visual choices still belong to Ollie. Approval of this plan would start candidate production, not approve every candidate, draft statistic or gameplay integration.

This pass generated no images and changed no game behaviour. Counts were checked against tracked files and native catalogues; all 48 approved pack hashes were verified in place. Source assets and active authoring branches were preserved without bulk copies.
