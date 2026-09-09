# Art workstream handover

> **AD-027: rounded muscle sculpt accepted by Ollie (2026-09-09).** The
> [v4 comparison](../../design/authoring/2026-09-09-rounded-muscles-v4/index.html)
> uses fresh Blender geometry: full rounded glutes, softer thigh attachments
> and the stronger independent range. Preserve source `8b7c7c08…` as the
> accepted sculpt baseline; [the approval record](../../design/authoring/2026-09-09-rounded-muscles-v4/approval.md)
> pins the exact source, author and reviewed renders. Its declared local base
> correction and scoped checks remain recorded, including minor creases.
> Production migration, body freeze, materials, clothing, full motion and
> phone/live-camera acceptance remain open. Earlier captures stay historical.

> **AD-023: independent lower-muscle growth.**
> `docs/character/2026-09-08-independent-muscle-growth.md` records separate
> calves/quads/hamstrings/glutes as a production requirement. The current
> mean-lower-body source/runtime proof does not pass it. `ch-muscle-growth`
> gates body completion before production clothing is fitted.
> AD-024 rejected the first control gallery as too similar. The
> [distinct v2 gallery](../../design/authoring/2026-09-08-lower-muscles-v2/index.html)
> shows new anatomy and side-depth comparisons; its sampled geometry passes,
> but the glute's shelf-like lower edge remains a sculpt defect.
> AD-025 now asks for roughly 1.5–2× added quad/hamstring/glute growth and
> clothed/game-scale readability. The [v3 comparison](../../design/authoring/2026-09-09-lower-muscles-v3/index.html)
> shows both stronger targets and a 100 pt size proxy. Its scoped geometry
> passes, but the glute's angular upper ridge remains. There is no production
> clothing, actual live-camera capture, art approval or app acceptance.

> **Body authoring in progress (2026-09-08):**
> `docs/character/2026-09-08-hero-motion.md` records the revised anatomical study on
> `codex/avatar-body-source`, its isolated source checks and the remaining
> face/material/posed-motion gates. It is not an approved or frozen body and
> has not replaced the phone mannequin. Keep stage-two authorship separate
> from stage-three integration and blind art approval.
> The separate four-clip source adds breathing and relaxed arms, but the
> fixed-pelvis walk still slides and old camp endpoints need adaptation.
> `ch-body-uv-seams` now has a strict fixture proof; its contract/schema
> clarification and the bounded walking-pelvis proposal remain unratified.

> **Current visual authority (2026-09-08):** `docs/art/visual-standard.md`
> and `design/style/approved-visuals.json` record the approved character/fight
> look and Closer map framing. `docs/product/2026-09-08-intent-only-combat.md`
> makes intent-only binding. These supersede conflicting presentation guidance
> below, not mesh/generator schemas or combat balance. Read them before visual
> work; run `python3 tools/art/validate_art.py` before handing it off.

Paste this, or point Claude at it: *"Read docs/art/handover.md, then
docs/art/art-pipeline-contract.md and docs/art/decision-log.md, and do the
next step."*

You are continuing the **Ironroad art workstream**: making the character,
its garments and, later, the world's props look like the game instead of
like the machine that renders them. On 2026-09-05 Ollie rejected the
mannequin the avatar demo shipped with, had the research done on how people
are actually shipping AI-made game art, and ratified the result as a
contract. Everything below follows from that contract; read it before you
touch anything.

## Read first, in this order

1. `docs/art/art-pipeline-contract.md` — binding. Six stages, each with a
   file output and a gate; roles (Ollie chooses looks, sessions make things,
   a stranger session scores); what is never done. §0 says which sections
   you need for your task.
2. `docs/art/decision-log.md` — every look decision with its author. An
   `AI` row marked `proposed` is not a requirement. Add a row the moment
   you decide anything a player will see.
3. `docs/art/critique-rubric.md` — the score sheet. Read it before you
   change an asset, not after.
4. `docs/character/character-contract.md` — what a body, garment, prop or
   clip must be. §11.3 is the source format a Blender script exports; §12
   the tests; §13 the decisions not to reopen.
5. `docs/superpowers/plans/2026-09-04-production-avatar-punch-card.md` —
   the avatar roadmap. The 2026-09-05 note at the top says which of its
   items the pipeline absorbed.
6. `docs/research/2026-09-05-ai-art-workflows.md` — why the contract says
   what it says, with sources.
7. `docs/character/avatar-handover.md` — the previous handover: the demo
   path (bake package, Swift integration, bundled bakes) that this work
   feeds into.

## Current state (2026-09-08)

The anchor is **chosen** (AD-018), with intent-only adopted (AD-019).
`design/style/` now holds pinned character, fight and map-framing references.
The mesh schema is unchanged; the production body and live-motion renderer
are still work, not a result of approving a picture. Start with the visual
standard's acceptance table and the current tech tree, not another style vote.

Next: prove growth + skinning on device (`ch-runtime-proof`), author/freeze the
real body, then fit garments and registered clips. Integrate live world/fight
treatments, movement-spend cues and event-driven fights. Bake only for stills.
Capture real app images/video and run blind critique and device profiling.

## Historical snapshot (2026-09-05; not the current work queue)

| Stage | State |
|---|---|
| 1 Concept | Tooling works (`codex-imagegen` skill through the Codex CLI). Four images in `design/concepts/character/` with prompt sidecars: an orthographic front/side/back turnaround for modelling, and three style candidates A (painted pixel), B (realistic on the map), C (painterly). **Ollie has not yet chosen** (AD-010). No `design/style/character.png` exists, so by contract §2.1 no body geometry may start. |
| 2 Geometry | Blender 5.2 installed, `blender-mcp` addon enabled, MCP server registered for Claude Code. `tools/character/blender/_rig.py` builds the registry's 26-bone armature and exports §11.3 sources through the repository codec; its headless fixture passes `body._load_sculpted_source`. No body script yet. |
| 3 Integration | The demo path exists and works: `ironroad_character build` accepts a sculpted source (`generator: "sculpted"`, Appendix B), `ironroad_bake` renders atlases, the app shows them behind `IRONROAD_BAKED_AVATAR=1`. Nothing has been integrated from a Blender source yet. |
| 4 Referee | The bake and the simulator are the in-game camera. `design/reviews/` is empty. |
| 5 Critique | Rubric written. No critique yet. |
| 6 Log | Ten rows. |

`tools/art/validate_art.py` enforces the contract's five checkable rows and
runs in `tools/art/tests` (20 tests, about 3 s, one runs Blender headless).

## Historical work queue (superseded by the current state above)

1. **Get the anchor chosen.** Show Ollie the three candidates
   (`design/concepts/character/2026-09-05-style-*.png`; the sheet sent on
   2026-09-05 stacked them A, B, C). Fable's recommendation was A, with C's
   face detail as the equipment-view texture target. When Ollie picks:
   copy the image to `design/style/character.png`, add a `USER` row to the
   decision log naming it, and add a row replacing AD-005's palette with the
   anchor's. If Ollie asks for changes, generate again with the sidecar's
   prompt as the base and the anchor candidate as `image 1`; keep every
   candidate he saw, delete the ones he did not.
2. **The body script**, `tools/character/blender/body.py`, header
   `# out: assets/character/sources/base_body.source.glb`. It imports
   `_rig`, builds the armature, and builds the mesh from the orthographic
   turnaround (`design/concepts/character/2026-09-05-ortho-turnaround-realistic.png`
   for proportions, the anchor for look): lofted cross-sections per limb and
   torso segment, mirrored, subdivided to a few thousand triangles, one
   `_IR_REGION` value per vertex, weights from the bones and then cleaned
   (four influences, none on `root` or `cape_*`), the three keys and two
   corner shapes as shape keys that meet the §3.4.5 growth bands, UVs
   unwrapped with the seam down the back, and a base-colour texture painted
   in the anchor's palette (a face at 1.690 m, a shaved scalp). Iterate
   through Blender MCP or `tools/art/blender_rpc.py run`; the script is the
   source. Test with a headless run followed by
   `ironroad_character build assets/character/specs/body/base_body.spec.json`
   after switching the spec to `"generator": "sculpted", "source": "..."`.
   The conformance suite (`tools/character/tests/test_conformance.py`) is
   the acceptance test; T-KEY-06 and the growth-band rows are the ones the
   hand sculpt failed.
3. **Garments** the same way, one script each: `tunic_linen`,
   `trousers_linen`, `cuirass_iron` over the gambeson, `brigandine_leather`,
   replacing `demo_garments.py`'s offsets. Each exports the source and spec
   §4 and Appendix C name.
4. **Integration session** (a different session): `build_all.py`, bake the
   demo set, bundle, and screenshot the journey and equipment views into
   `design/reviews/<date>-character/`. Do not edit geometry there.
5. **Critique** by a stranger session with the rubric's prompt; ship at 8.
   Iterate steps 2 to 5 until it does.
6. **Then the punch card**: the animation, camp and app items that were
   waiting on a real body.

## Setup for a fresh session or machine

- Blender: `brew install --cask blender`; install the addon with
  `Blender -b --python-expr "import bpy; bpy.ops.preferences.addon_install(filepath='addon.py', overwrite=True); bpy.ops.preferences.addon_enable(module='blender_mcp_addon'); bpy.ops.wm.save_userpref()"`
  where `addon.py` is `ahujasid/blender-mcp`'s, renamed
  `blender_mcp_addon.py`; register the MCP server with
  `claude mcp add --scope user blender -- uvx blender-mcp`; launch with
  `open -na /Applications/Blender.app --args --python tools/art/blender_start.py`
  and check `python tools/art/blender_rpc.py ping`. Headless runs need no
  server: `Blender -b --python <script> -- <args>`.
- Images: `git clone https://github.com/yazelin/codex-imagegen-skill ~/.claude/skills/codex-imagegen`,
  `codex login`, then
  `bash ~/.claude/skills/codex-imagegen/codex-imagegen.sh "<prompt>" <out.png> [<refs>...]`.
  Minutes per image; run in the background; write the sidecar; delete the
  copy Codex leaves in the worktree.
- Python: the repository `.venv` (`uv venv && uv pip install -r tools/character/requirements.txt`).

## Conventions that bit us

- Work in your own worktree from `master`; never `git stash` (shared stack).
- No tool call over ten minutes; long jobs with `nohup` and a monitor.
- Subagents that end a turn to wait are not woken; poll inside one turn or
  resume them with a message.
- Merge documents by hand, never `--ours`/`--theirs`; regenerate
  `project.pbxproj` rather than merging it, then restore the Bakes resource
  copy the generator drops.
- Every generated PNG under `design/concepts/` needs its `.prompt.txt`;
  every Blender script its `# out:` header; the validator fails otherwise.

## Leftovers

In the `character-contract` worktree, uncommitted: the hand sculpt in
`tools/character/ironroad_character/body.py` (AD-007, superseded; its
growth-band derivation fails T-KEY-06's neighbours at chest 15.6 % and
shoulders 2.4 %) and two plans, `2026-09-05-skin-and-face-texture-plan.md`
and `2026-09-05-garment-materials-plan.md`, written for the procedural body
and superseded by steps 2 and 3. Ollie decides whether they are discarded.
