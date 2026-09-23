# Ironroad Game Asset Production Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to execute approved batches. Steps use checkbox syntax for tracking. This is an art-production programme with bounded integration handoffs, not permission to implement every subsystem at once.

**Goal:** replace missing art in the existing reward loop, reuse approved work, and prove one complete Lowlands visual slice before expanding the catalogue and world.

**Architecture:** preserve source masters, prompt/provenance records, derived native exports and gameplay records as separate layers. Produce small selected asset packs with explicit consumers, then qualify them in the actual app. Continue existing authored work before creating replacement art.

**Tech Stack:** imagegen for new raster candidates; existing deterministic Blender/character/world tooling for required geometry; existing native asset catalogues and SwiftUI/RealityKit consumers. The Armoury manifest/SQLite preparation remains a staging asset store; this plan introduces no runtime database architecture.

**Spec:** [asset inventory and production brief](../../art/2026-09-23-asset-inventory/README.md), [visual standard](../../art/visual-standard.md), [art contract](../../art/art-pipeline-contract.md), [critique rubric](../../art/critique-rubric.md).

**Status:** proposed for review. No batch below has been executed by this planning pass. Asset generation starts after plan review. Each integration subtask is a separate reviewable change; full gameplay adoption and balance approval are not implied by artwork approval.

## Global constraints

- The art director is Ollie. New looks require at least three materially different candidates per subject, exact prompt/reference sidecars and a recorded human selection. Reuse prior approvals; do not manufacture new ones.
- Keep approved character/fight/map presentation from `docs/art/visual-standard.md` and `design/style/approved-visuals.json`. Muted matte item icons and existing small UI glyphs have different jobs; do not repaint both into one generic style.
- Intent-only combat remains binding. New images do not change attacks, level requirements, rarity, XP, drop rates, mixing rules or status stacking.
- Ship at a mean of **8.0 or higher with no attribute below 6** under the existing class rubric, judged by an independent critic on the real consumer views.
- Geometry integration must be done by a different session from the geometry author. A still or an imagegen concept is not motion, native integration or physical-device proof.
- Keep the same body and kit across map/fight/equipment; growth changes width/depth, not height. Freeze the accepted authored body before production wardrobe fitting.
- Work in isolated external worktrees. Before each bulk operation verify `/Volumes/2TB SSD_Storage`, UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`, writability, capacity and actual output/cache locations. Scratch goes under `MacOffload/Development/Scratch/ironroad/<run>`; never silently fall back internally.
- Claim the matching roadmap node before a batch, retain evidence, release only at the proved stage, and submit a PR. A source-only asset pack must not be labelled live.
- Apply the game's existing player-copy/banned-word rules to new labels. Preserve approved IDs and distinguish design wording from player-facing copy.

## Review focus

1. Small Watch/notification sizes and dark/parchment backgrounds: items remain distinct and have no fringe or clipping (B1–B3 export/contact-sheet gate).
2. Unknown IDs, existing saves and partial target bundles: consumers retain a deliberate fallback and new assets do not rename saved items (B0/B2 adoption handoff).
3. Extreme and mixed body growth while moving: wardrobe stays attached, feet remain grounded, height stays fixed (B7/B9 live-camera gate).
4. Static/Reduce Motion and interrupted encounter states: cues remain readable and decorative motion never pays rewards twice (B6/B8 handoff).
5. Large sets and long sessions: texture/bundle/memory cost is measured on a physical device before expanding the pilot (B2/B7/B8/B10 gate).

These are acceptance conditions for future production, not claims that they were tested during this inventory.

## Files and handoff format

| Role | Location | Rule |
|---|---|---|
| Dated census / batch list | `docs/art/2026-09-23-asset-inventory/` | Preserve baseline revision and cross-branch status; refresh deltas before execution |
| New item candidates | `design/concepts/items/<date>-<batch>/` | Per candidate PNG + same-name `.prompt.txt`; keep all user-reviewed alternatives |
| Approved item pack | `design/items/approved/<pack-id>/` | Master images, original prompts and existing Armoury manifest conventions; approval records identify exact hashes |
| Creature concepts | `design/concepts/creatures/<date>-<species-id>/` | Pose-linked candidates and selected anchors; separate idle/windup files |
| World concepts | `design/concepts/world/<date>-<biome>/` | Layer/state sheet and grounded camera preview |
| Geometry source / build | Existing `tools/character/`, `tools/world/`, `assets/character/`, `assets/world/` contracts | No freehand untracked production geometry; scripts reproduce exports |
| Native derivatives | Appropriate existing `.xcassets` target or a shared item catalogue wired in `project.yml` | Bundle only needed sizes; stable names and explicit target membership |
| Review evidence | `design/reviews/<date>-<batch>/` | Contact sheets, actual consumer captures, critique, export receipt and decision references |
| Future item database | Existing Armoury staging store on PR #144 | Item identity/requirements/stats stay separate from image variant records; no app DB replacement in this plan |

Each handoff must name asset ID, variant ID, source path/hash, exact prompt and references, role, real dimensions, alpha behaviour, colour profile, padding/pivot/scale, approval status, intended consumers and measured bytes. For the approved Armoury, extend its existing schema with derived-variant metadata only when needed; do not create a competing manifest or overwrite master hashes. Preserve selected originals if an export changes pixel edges or adds a profile. A materially changed look needs its own selection.

## Batch sequence

The counts below mean **selected deliverables**, not generation calls. Candidate and revision work is additional. Stop at each named review gate; do not start the full catalogue because one pilot passed. New subjects require three candidates; previously approved subjects do not need three new looks merely to produce exports.

### B0 — reconcile and reuse before generation

**Inputs:** inventory CSVs, fresh master, PRs #144/#52/#50/#122/#125 and local exercise branch. **Output:** a current keep/reuse/create table and preserved approval provenance. No fresh artwork.

- [ ] Refresh branch/PR heads and item/media deltas; retain the snapshot's 45 items and 48 Armoury entries as the dated baseline, not permanent constants.
- [ ] Preserve Armoury AD-032 and accepted muscle-source hash. Reconcile PR #52's AD-027 collision with master without revoking either decision.
- [ ] Locate the exercise-picture human approval or bring the existing 13-image sheet for confirmation; retain the label “locally marked approved, integration unmerged” until resolved.
- [ ] Prepare a small Barbell resolver change using `EquipmentIronboundBarbell` in `Apps/iOS/PhoneBagItemDetail.swift`; verify it in the Bag and equipment flow, plus the unknown-ID fallback. Do not generate a second Barbell.
- [ ] Confirm resource membership from `project.yml` for iOS, Watch and notification consumers. If a shared item resolver/catalogue is introduced, give it a separate engineering task with a failing known-ID/unknown-ID/target-membership check before implementation.
- [ ] Commit the reconciliation and mapping change independently; capture the real Bag result before marking the resolver work complete.

### B1 — the five missing routine reward icons

**Subjects:** `preservation_potion`, `bonus_xp_potion`, `fragment_iron_frame`, `fragment_ash_icons`, `fragment_moor_palette`. **Output:** five selected masters and derived icon variants; minimum 15 initial candidates. **Depends:** plan review and B0 identity check.

- [ ] Read the five silhouette briefs in the inventory. Use existing approved item art as the first image reference and the actual Bag/reward camera scale in every prompt.
- [ ] Produce three distinct Preservation and three distinct Bonus XP candidates first. Save prompts and references beside each image. Present their six-candidate sheet for look selection; continue after selection.
- [ ] Produce three candidates for each fragment with clearly different frame/tablet/pigment silhouettes. Record selections and selected hashes in the decision log.
- [ ] Preserve full masters; prepare 48/96/144-pixel derivative trials plus any sizes measured from actual consumers. These three sizes are a starting export grid, not proof that every consumer uses them. Check genuine transparency, intended sRGB profile, optical scale and padding.
- [ ] Render the five together on charcoal/parchment at their smallest displayed sizes, including grayscale. Reject colour-only distinction and blurry pixel edges. Compare against the existing Barbell, boots and lamp.
- [ ] Hand off the exact `Item_<id>` mappings and target resources for integration. Capture Bag, drop reveal and applicable Watch/notification presentations; record any target that is not yet implemented rather than claiming it passed.
- [ ] Run the art validator and independent icon critique. Deliver one reviewable reward pack, preserving all five existing gameplay IDs and mechanics.

### B2 — make the approved 48-image Armoury usable

**Inputs:** `design/items/approved/armoury-v1/` from PR #144 at its refreshed approved revision. **Output:** native-size export pack, readable index and proposed mappings. **Depends:** B0; can run alongside B1. **New looks:** zero planned.

- [ ] Verify all 48 hashes against the source manifest. Preserve six sets × five slots, six weapons, three capes and nine other objects.
- [ ] Review real alpha edges, internal padding and pixel-grid consistency at consumer sizes; make derivatives, retaining unchanged masters and provenance. Use imagegen only for an explicitly needed visual correction, with before/after selection.
- [ ] Present six complete set rows, weapons/capes and consumables in the current inventory shell. Show names, proposed level requirements and boosts as draft design metadata; retain `runtime_ready=false` until the relevant integration actually passes.
- [ ] Produce a mapping proposal with every asset marked add-new, variant-of-existing or art-only. All 48 start without a game mapping; do not map them by similar names or silently replace saved catalogue IDs.
- [ ] Keep image-export approval, final item names, balance approval and gameplay feature work as distinct decisions. Mixing, chalk grip, added plates and prayer effects may need new code; they are not unlocked by a finished icon.
- [ ] Hand off approved mappings to a separate catalogue/database integration plan. It must cover stable IDs, unknown assets, versioned migrations, hash/file checks and rollback before replacing any runtime store. No SQLite runtime migration is part of this asset batch.
- [ ] Qualify selected exports in phone/Watch consumers and measure texture/bundle memory before bundling every full-size master. Commit the pack and review evidence independently.

### B3 — six staples, then coin identity

**Subjects:** `bread`, `stew`, `pie`, `strength_draught`, `hawkeye_tonic`, `stoneskin_draught`; `coins` only after its visual identity is settled. **Output:** six selected icons, plus one coin icon or an explicitly approved reuse mapping. **Depends:** B1 style selection.

- [ ] Brief food as crust/bowl/wedge silhouettes and fight potions as three distinguishable vessel shapes; avoid recolour-only bottles. Generate three candidates per new subject and record human selections.
- [ ] Decide whether coins can intentionally share a Kinetics image. Until approved, preserve the distinction and list coins as one unresolved art identity.
- [ ] Export and inspect with B1's actual-size, profile, alpha, grayscale and small-target checks. Keep healing/potion values unchanged.
- [ ] Capture existing Bag/fight-card/reward consumers, run the art validator and independent icon critique, then submit the completed batch.

### B4 — retained baseline equipment and cosmetics

**Inputs:** `registered-items.csv`, approved Armoury mapping proposal. **Maximum new identities:** 12 weapons, 9 armour and 6 cosmetics = 27. **Depends:** B2 coexist/replace decision; do not count 27 as committed generation work until that decision.

- [ ] Assign every one of those 27 IDs a retained/new-art, approved-reuse or explicit later-migration disposition. Existing saves keep working regardless of art choice.
- [ ] Prioritize tier-one weapons and leather armour before chain/plate and rare drops. Keep readable material progression rather than increasing brightness to show level.
- [ ] Produce retained icons in coherent family batches with the same candidate/selection/export/review gates as B1. A matching inventory picture does not certify a wearable mesh.
- [ ] Produce the six missing cosmetic identities only for retained rewards; preserve Roadwarden's existing boots and the shared lamp art. Four separate lamp-tier variants remain optional polish.

### B5 — companion, clue and exercise coverage

**Inputs:** 15 skill-pet identities, 4 clue templates, existing 13 exercise pictures. **Output:** staged proposals tied to real screens; no invented pet species are treated as existing content.

- [ ] Propose a 15-companion family mapped to chest, back, shoulders, biceps, triceps, forearms, quads, hamstrings, glutes, calves, core, endurance, conditioning, flexibility and prayer. Present three contrasting family directions before naming/commissioning all members.
- [ ] After selection, pilot three silhouettes for quads, endurance and prayer in proposed collection mockups (a collection UI requires a separate feature task); expand to the other 12 only if scale and identity read well. Reuse a shared animation vocabulary unless the consumer needs more.
- [ ] Assess one reusable clue scroll/casket treatment against all four templates within the existing shared Watch quest-card presentation. Produce four seals only if that presentation needs visual distinction; text plus the existing glyph may already be sufficient.
- [ ] Reuse the 13 exercise masters and resolver from `claude/exercise-pictures`; resolve approval provenance, then verify supported Hevy IDs and unknown-ID fallback using real populated log states. Create further exercise art only from a measured uncovered-ID list.
- [ ] Defer the seven diary cosmetics from PR #125 until feature/reward selection. They are additional proposed content, not part of the 39-item baseline deficit.

### B6 — complete the existing Roadwarden encounter

**Inputs:** seven bundled assets and the explicit gaps in `design/reviews/2026-09-15-roadwarden/assets.md`. **Output:** qualified existing encounter, with only missing layers/poses authored. **Roadmap:** `it-roadwarden-native-acceptance`.

- [ ] Inspect the existing native composite first; fix intended colour-profile assignment and alpha-edge defects using derivatives with preserved originals.
- [ ] Register body/cloak/arm and background/foreground candidates against their reference canvas. Generate only genuinely missing sky/ridge, road, ground or grass separation if the approved motion requires it.
- [ ] Replace provisional casket rotation with a matched inside-lid pose or reproducible mesh. Capture closed/contact/open states with a consistent base silhouette and hinge.
- [ ] Author farewell arm/staff-transfer motion only against the existing accepted intent and pose. Do not describe full-cutout drift as articulated staff planting.
- [ ] Capture the full native encounter, static/Reduce Motion and interrupt/resume paths; ensure art timing cannot alter reward acceptance or duplicate payment. Keep state/reward fixes in a bounded integration change if any fail.
- [ ] Run art validation, device/performance checks and independent critique. Preserve valid existing scenes instead of replacing the encounter wholesale.

### B7 — finish and freeze the accepted character

**Inputs:** PR #52 accepted rounded-muscles-v4 source and PR #50 runtime pipeline. **Output:** versioned production body/rig/material/clip contract and live-camera evidence. **Depends:** reconcile the stacked PRs and existing acceptance gates. **New body commission:** none.

- [ ] Continue independent muscle channels through appearance data, import/conversion, renderer and stills; preserve the nine-target accepted source and resolve UV seams versus raw-index manifold checks.
- [ ] Complete face/material review and fixed-pelvis/foot-sliding correction using the source locomotion clips. Capture minimum, maximum and mixed growth while idle/walking under the same camera and lighting.
- [ ] Re-run native qualification for the accepted body. Earlier mannequin screenshots do not pass this body. Verify map/fight/equipment consistency and no height growth.
- [ ] Prioritize Lowlands camp/interaction clips for provisional previews, then run the full registered clip and sampled growth-corner matrix required by `docs/character/character-contract.md` §8.4 (T-ANM-07) before production freeze. A subset result remains provisional and blocks B9 production fitting. Preserve shared animation timing for body and attached kit.
- [ ] Measure physical-device memory/frame behaviour and record the approved performance budget before increasing wardrobe complexity. Retain Release/DEBUG exposure rules until a separate release decision.
- [ ] Record the built base-body SHA and `BODY_SHA256` under the character contract; full bare-body conformance, independent character critique and human acceptance establish the frozen body version. Different-session integration retains the geometry contract. Subsequent body changes must run wardrobe conformance again.

### B8 — two complete Lowlands encounters

**Subjects:** Moor Bandit and The Anvil. **Output:** 2 rough blockouts, 4 selected drawings (idle/windup for each), 2 selected arena treatments and a native encounter review. **Depends:** approved framing; B7 before claiming the final player presentation. Enemy concept work can precede B7. **Roadmap:** scoped portion of `fi-creature-art`. Live acceptance also depends on separately delivered and natively qualified `fi-stage-motion` plus the relevant character runtime; PR #50’s isolated proof lab is not that consumer. Art-only work can proceed while those engineering tasks remain open.

- [ ] Use the actual `SpeciesRegistry` tells to brief crouched bandit windup and Anvil rear-up. Do not add mechanics or make ambiguous tells into decorative motion.
- [ ] Generate at least three coherent identity/pose-pair candidates per creature, with sidecars and camera reference. Select identities before final blockout and paired pose completion.
- [ ] Make two reproducible rough blockouts for grounding/scale. Produce four transparent pose images with matched pivots, scale and lighting; do not commission full skeletal rigs for these enemies.
- [ ] Generate/select a moor encounter arena and Anvil location treatment. Keep readable ground contact and interface space; reuse landscape materials/layers where appropriate.
- [ ] Give the integration session an explicit idle/windup asset mapping. The current FightStageView transforms one sprite; within a qualified fight renderer, a pose-state resolver is a separate code change, with checks for idle, tell, interruption and missing-pose fallback before implementation.
- [ ] Capture both encounters at actual phone scale, including static/Reduce Motion tells, readable damage feedback and interruption/resume. Complete independent art critique and physical-device texture/performance evidence before declaring the slice ready.

### B9 — one fitted equipment family

**Inputs:** frozen body from B7 and approved Armoury set pictures. **Proposed pilot:** five Ironbound pieces plus the already illustrated Barbell. **Output:** fitted wearables and weapon attachment demonstrated across all required views; confirm the pilot choice before modelling.

- [ ] Turn the selected five-piece set into front/back/side construction references only where modelling requires them. Retain its approved silhouette/materials; new unseen surfaces are proposals for selection.
- [ ] Write deterministic garment/prop source scripts and specs at the existing character-contract paths. Reuse compatible garment bases but do not assume every armour piece is a recolour.
- [ ] Check all pieces together and individually on minimum, maximum and mixed growth, including limbs crossing the body and required movement. Inspect hand grip, hems, boot contact and depth order. Each garment must pass the same full registered clip/corner matrix as the bare body, recording T-ANM-07 and body/clip input hashes in its manifest.
- [ ] A separate integration session captures map/fight/equipment and camp views. Run character conformance, independent critique and device checks before calling the pilot wearable.
- [ ] Expand to the other five sets, remaining weapons and three capes only after the pilot passes. Use a reusable cape base where shapes allow; inventory image counts are not mesh counts. Gloves and other handheld objects get geometry only when visibly equipped by a real consumer.

### B10 — one biome, then measured expansion

**Inputs:** Lowlands authored route, 12 moor registry IDs, approved world framing. **Output:** a complete reviewed Lowlands presentation before seven more biomes and sixteen more enemies. **Engineering prerequisites for live acceptance:** `wd-journey-view`, `wd-composer`, `wd-journey-phone`, `wd-scene-motion` and `fi-stage-motion`, qualified against their current roadmap acceptance. These renderer/composer deliveries are separate work, not implied by new art or PR #50. Until then, label outputs source/preview only.

- [ ] Resolve `wd-props-2d` with three visible style/camera candidates and one in-app prop pilot. Prefer the contract's drawn route for fixed-angle small objects; justify meshes by real camera/interaction needs.
- [ ] Cover `marker_moor_01..03`, `rock_moor_01..03`, `ruin_moor_01..03`, `tree_moor_01..03` using reusable families/variants. Verify occlusion, ground contact and repetition in the actual route.
- [ ] Reuse parchment and closed-gate art. Walk the Lowlands sequence and map hearth, pedlar, crossing/cache, cairn, scarp/shallows/causeway and boss arrival to required layers and states. Commission only uncovered visible roles; do not double-count a ruin that already supplies a cairn/landmark function.
- [ ] Create the pedlar pilot and needed interaction-state art; leave smith/pilgrim/sentry and the five remaining event visitors until their own authored flow is ready. Each event batch delivers a complete encounter, not just a portrait.
- [ ] Capture travel, stops and both B8 encounters at the approved close framing with the B9 kit. Validate layer bounds, readable route/landmarks, interruption states, memory and live motion.
- [ ] After acceptance, extend scenery families across Basalt Quarry, Pine Scarp, Flooded Causeway, Shingle Coast, Still Grove, Forge Road and High Fell. The 102 registry IDs are coverage targets, not 102 bespoke modelling jobs.
- [ ] Expand the other 16 registered creature identities with 32 selected idle/windup drawings and 16 blockouts in biome batches. Determine arena reuse per location; do not assume 18 entirely unrelated background paintings are necessary.

## Deferred scope and stopping rule

The 68 unused original item concepts, seven diary cosmetics, decorative audio, additional exercise pictures, four lamp-tier variants, broad prayer/spell effects and further world regions are conditional backlog. Commission them only when a retained consumer and design decision justify them. Existing stone/bronze UI surfaces, parchment, small glyphs and procedural effects stay code/native art unless an actual review identifies a defect.

**First execution package after review:** B0 reconciliation plus B1's two-potion candidate sheet; prepare B2's existing-art export review in parallel. That gives Ollie a concrete visual choice while preserving the 48 already approved images. Finish all five routine reward icons before enlarging that new-art batch. Later batches are ordered dependencies, not authorization to run the entire programme unattended.

## Acceptance and reporting for every batch

- [ ] Report selected identities, source/derivative counts and byte growth separately; save exact paths and provenance. No internal bulk storage or broad active-state copies.
- [ ] Validate manifests, IDs, file existence/hashes, actual dimensions, transparency/profile and target membership; run `python3 tools/art/validate_art.py` from the scoped worktree. Run only relevant integration checks when code changes; reserve full native suites for their appropriate gate.
- [ ] Attach the actual-size review sheet and, when integrated, native/device evidence plus independent rubric scores. Mark source-only, exported, integrated and device-qualified statuses separately.
- [ ] Record Ollie's decisions, unresolved defects and explicit next action; release the roadmap node only to the evidenced stage, open a PR and leave a reproducible handoff. Do not call an image selected by an AI an approved asset.

Plan verification for this commit is limited to inventory reconciliation, document/link checks, art-contract validation and independent factual review. It does not constitute execution or acceptance of any batch above.
