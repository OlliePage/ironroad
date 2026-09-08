# Miniature 3D avatars: art review and visual proposals

Date: 2026-09-08. Roadmap: `ch-vrising-art-direction`.
Status: AI proposals for Ollie's review. No replacement style anchor, mesh,
animation, runtime change or contract amendment is approved by this document.

## The brief

Ollie's clarification is the controlling input: V Rising is a reference for
the human avatar's convincing 3D form and natural movement when it is small on
a zoomed-out map. It is not a request for a gothic theme. Preserve Ironroad's
traveller, training-driven body and natural world; make the figure feel like a
person standing and moving inside that world.

The three boards use the existing character and world anchors as generation
references. All are static AI-generated visual targets. They do not establish
mesh topology, rig quality, runtime fidelity, animation or performance. The
enlarged figures are inspection views; the small figure on the map is the
important part of each proposal.

## The candidates

| Candidate | What to compare | Image |
|---|---|---|
| A — Game realism | Human anatomy, clear material differences and readable volume at map distance. Recommended starting point. | [A](../../design/concepts/character/2026-09-08-v-rising-a-game-realism.png) |
| B — Naturalistic | Softer anatomical transitions and more surface detail. Judge whether that extra detail survives the small view. | [B](../../design/concepts/character/2026-09-08-v-rising-b-naturalistic.png) |
| C — Sculpted clarity | More explicit anatomical planes and slightly stronger shape separation at distance. | [C](../../design/concepts/character/2026-09-08-v-rising-c-sculpted-clarity.png) |

These are variations within one human 3D direction, not three different game
themes. The model kept their finishes quite close. Their layouts, proportions
and props are not a controlled comparison of one actual mesh: each is a
separate generation. An in-engine comparison must hold mesh, equipment,
lighting, camera and scene constant when testing material alternatives.

Each board includes front and rear character detail, a small avatar on an
elevated map, and matching maul, bedroll/satchel, chest and potion examples.
The intermediate equipment shown is a visibility study; it does not replace
the bare-chested, barefoot starter in the existing brief. The initial test
omits cape and helmet so the body can be assessed; later wardrobe checks must
include them. The map layouts are illustrative, not generated region data or
a proposal to change node behaviour.

Exact prompts and the two repository image references are recorded beside
each PNG as `.prompt.txt`. Generated using the built-in imagegen tool through
the imagegen skill. The selected candidate has not been copied into
`design/style/`.

## iPhone 17 Pro app-framed comparisons

Ollie's follow-up asks to see these same directions inside the rest of the
app, at the iPhone 17 Pro's screen ratio. The framing reference is the saved
[Ironroad phone screenshot](../../design/demos/energy-100-fresh-legs-phone.png),
not a new UI design. Its stone tiles, pixel navigation illustrations, bronze
side pillars and dark safe areas frame a full-height 3D map proposal.

| Candidate | Phone mockup |
|---|---|
| A — Game realism | [Open A](../../design/concepts/character/2026-09-08-v-rising-a-game-realism-iphone17pro.png) |
| B — Naturalistic | [Open B](../../design/concepts/character/2026-09-08-v-rising-b-naturalistic-iphone17pro.png) |
| C — Sculpted clarity | [Open C](../../design/concepts/character/2026-09-08-v-rising-c-sculpted-clarity-iphone17pro.png) |

The target canvas is **1206 × 2622 portrait pixels**, width:height **201:437**,
matching [Apple's iPhone 17 Pro display specification](https://www.apple.com/iphone-17-pro/specs/).
The generated PNGs are 851 × 1849 (A), 851 × 1848 (B), and 851 × 1848 (C),
within 0.12% of that ratio; they are not native-resolution device captures.
The [side-by-side preview](../../design/concepts/character/2026-09-08-iphone17pro-comparison.html)
fits each unmodified PNG to the exact **201:437** display ratio without
stretching, at up to 402 × 874 CSS pixels. The tiny edge crop is display-only;
original generated pixels remain in the linked files.
The prompt targets approximately 57 logical points of head-to-foot avatar
height, about 6.5% of the full screen. This is a requested composition, not
an exact measurement or runtime camera constant.

The saved shell reference predates the Map button. These proposals therefore
use the current navigation from
[PhoneRootScreen](../../Apps/iOS/PhoneRootScreen.swift) and
[ShellDestination](../../Apps/Shared/Orchestration/ShellDestination.swift):
Skills / Quests / Inventory / Equipment above, Map / Home / Log / Settings
below, with Map selected. No Home cards or invented gameplay HUD are included.
The reference's existing frame is the first image input; the respective A,
B or C board is the second input. This is a compositing/framing continuation,
not a new style-anchor selection.

These are static, AI-generated app mockups with generated approximations of
the shell, not pixel-exact UI captures or evidence that the live 3D renderer
or idle animation has been implemented. The three scenes remain independent
generations, not a controlled material-only comparison of identical geometry.
The original landscape inspection boards are retained unchanged.

## What the contracts and implementation actually say

| Area | Evidence | Implication |
|---|---|---|
| Live 3D is already decided | [Character contract §13.24](../character/character-contract.md), [AD-011](decision-log.md), grill decisions 13 and 37 | RealityKit is the intended phone renderer. This is an implementation gap, not a missing decision to adopt 3D. |
| The production body does not exist in this checkout | [Body spec](../../assets/character/specs/body/base_body.spec.json) has `generator: procedural` and `source: null`; `BODY_SHA256` is unset in `contract.py`; the committed demo contact sheet shows the mannequin | More detailed prompts or a shader cannot substitute for a sculpted and properly skinned body. |
| The app still draws images | [Map avatar](../../Apps/iOS/WorldMap/WorldMapAvatarMarker.swift) selects a baked sprite or image fallback; [AvatarSpriteView](../../Apps/Shared/Avatar/AvatarSpriteView.swift) crops the atlas; [WorldMapView](../../Apps/iOS/WorldMap/WorldMapView.swift) draws `WorldMapRegion01` as an image | The current app does not yet exercise a live mesh, continuously changing view or common character/terrain lighting. A good bake can look dimensional, but the implemented image path does not deliver the intended live rendering. |
| Camera direction conflicts with this brief | [Journey design](../product/2026-09-03-journey-view-and-living-world.md) explicitly favours a close character and separate parchment chart; [world contract §1.4](../world/world-contract.md) fixes a low camera at about 19.5° elevation | The clarified goal needs an elevated, zoomed-out gameplay camera with the avatar small enough to expose the map. The boards explore roughly 45° down; that value is a proposal, not an approved runtime constant. |
| Visual acceptance still assumes the old bake | [Art contract §§2.4 and 4](art-pipeline-contract.md) and [critique rubric](critique-rubric.md) use 64 px/m journey and 160 px/m equipment bakes and the painted world anchor | Runtime acceptance should judge the real mesh on the phone at gameplay size. The older pixels-per-metre values remain useful for still outputs, not as the definition of live 3D quality. |
| Animation checks mostly prove structural validity | Character contract §8 checks loop closure, poses, contacts and intersections; §8.2 even permits a hand within 0.45 m of a camp prop | Passing these checks does not prove convincing breathing, weight shifts, foot planting or object handling. Add motion evidence to the visual gate rather than treating a conforming clip as finished art. |
| Supporting assets have a separate unfinished choice | [Generated-mesh input amendment](../superpowers/specs/2026-09-07-generated-mesh-inputs.md), `wd-props-2d` | Generated inputs for appropriate world props have an adopted design, while the world presentation choice remains open. The amendment still excludes generated character bodies and garments. It is not permission to generate and ship an unrigged protagonist. |

The original character anchor is recorded as selected in AD-010, despite the
older art handover still saying it has not been chosen. The newer decision
wins. These candidates propose a refinement in response to the current brief;
they do not silently replace that decision.

## Proposed changes to the contracts

1. **Define the visual target concretely.** A realistically proportioned adult
   human, with sculpted anatomical transitions, credible hands/feet and
   distinct skin, cloth, leather and metal. Readable at map distance. Keep
   the deterministic growth channels, fixed height, equipment fitting and
   rig conventions. The existing 30,000-triangle body ceiling is not itself
   evidence of a quality problem; prove the sculpt and deformation before
   changing that budget or freezing the production body.
2. **Make the zoomed-out view a first-class acceptance view.** Record camera
   elevation, projection, zoom range and avatar height in screen points. Use
   48, 64 and 96 pt avatar heights as an initial proposed comparison matrix,
   under the actual phone UI. At 3× display scale these are 144, 192 and 288
   framebuffer pixels. These sizes are not measurements of the concept
   boards. Show a fork and its destinations while keeping head, shoulders,
   arms and legs readable. A close equipment view is additional evidence.
3. **Require common lighting and grounding.** Character and near terrain
   should share light direction and colour, believable material roughness,
   and contact/cast shadows. Propose 3D terrain and nearby trees, rocks,
   bridges, camp and merchant objects where their volume or occlusion
   matters; allow simpler distant dressing. This is a recommendation for
   `wd-props-2d`, not a decision that every asset must be a detailed mesh.
   Hand-drawn fight creatures remain their own previously decided treatment.
4. **Require motion to approve a living character.** A short continuous
   in-engine recording must show quiet breathing, a small asymmetric weight
   shift with grounded feet, a natural head/shoulder adjustment, and a
   walk-stop-idle transition without foot sliding. Movement is articulated
   through the rig; translating or rocking the whole figure is insufficient.
   Clothing follow-through is checked when that clothing is worn. Preserve
   Reduce Motion. Extra face/finger rigging is justified by what the target
   view can reveal, not added as a prerequisite for every small avatar.
5. **Use the actual runtime as referee.** Update art contract §2.4, §3.3,
   camera guidance and rubric together after the look is chosen. Compare
   actual in-app stills and clips at the same scale; check novice, trained,
   upper-heavy and lower-heavy bodies, bare/simple clothes and armour.
   Retain the independent critique and owner sign-off, and keep the bake
   gates for widgets, complications and other stills. Measure frame time and
   sustained performance on the target iPhone; a concept or Simulator image
   cannot prove either.

## The next useful render proof

After choosing the target, build one representative rigged human and a short
road segment with a tree, rock, camp and chest. Produce an 8–10 second idle
clip, a walk-stop-idle clip, and stills at the proposed screen sizes. Include
an untextured shaded view to expose anatomy and deformation, and a textured
view under the same light. Compare the phone output against the selected
board before producing the full wardrobe or all world assets.

The rig, growth and export path must be demonstrated on that same body.
The current script-only body rule is not proof that a convincing production
sculpt can be authored cheaply that way. If that proof fails, propose a
specific authoring amendment with reproducible inputs and preserved rig/growth
validation; do not lower the visual bar to fit the existing mannequin.

Stunlock's own description supports the distinction in Ollie's brief:
believability comes from character shapes, natural animation, materials and
lighting connected to the world. That is the useful reference here.
[V Rising art direction](https://blog.stunlock.com/v-rising-dev-update-3-art-mood/)
and [animation process](https://blog.stunlock.com/dev-blog-7-progress-report/).
Apple documents the material and animation building blocks in
[PhysicallyBasedMaterial](https://developer.apple.com/documentation/realitykit/physicallybasedmaterial)
and [blend shapes and skeletal poses](https://developer.apple.com/videos/play/wwdc2024/10102/).
Those capabilities do not prove Ironroad's glTF-to-runtime conversion or its
combined skinning/growth behaviour; the small production proof must do that.

## Verification and workflow record

- Only concepts, exact prompt sidecars, this review, a proposed decision-log
  row and the roadmap are changed. Runtime code and existing assets are not
  replaced; no art is marked approved.
- Before these additions, `python3 tools/art/validate_art.py` reported three
  existing T-ART-03 failures: AD-010, AD-011 and AD-012 use `accepted`, which
  the validator does not recognise. The generated-mesh-input plan already
  records and owns that fix. This review does not change those rows or the
  validator to conceal the failures.
- Candidate sidecars, reference existence, image dimensions, whitespace and
  built-roadmap freshness are checked for this deliverable. The full art
  validator is compared with its baseline; no new breach is acceptable.
- The phone follow-up also checks each saved sidecar against the exact tool
  prompt, PNG dimensions against a 0.12% ratio tolerance, and all local links
  in the comparison viewer. The viewer fixes the display ratio at 201:437;
  the three generated screens are visually inspected for framing and scale.
- The roadmap claim and release are published through the repository's
  roadmap-only master update and regular page mirror. The Claude Artifact
  tool is unavailable in this session, so the separate `meta.artifactUrl`
  preview cannot be republished here.
