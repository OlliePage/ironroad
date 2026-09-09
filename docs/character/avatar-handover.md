# Avatar handover

> **AD-027: rounded muscle sculpt accepted by Ollie (2026-09-09).** The
> [v4 source gallery](../../design/authoring/2026-09-09-rounded-muscles-v4/index.html)
> replaces the pointed glute shelf with rounded full geometry and softens
> thigh attachments, preserving independent strong growth. Source `8b7c7c08…`
> is now the accepted lower-muscle sculpt baseline; [the approval record](../../design/authoring/2026-09-09-rounded-muscles-v4/approval.md)
> pins the reviewed version. Its local XYZ base correction, scoped checks and
> minor creases remain documented. This is not a full body freeze: production
> channels, mixed growth/poses, garments, materials and live-camera approval
> remain open. No production asset, appearance identity or phone build changes.

> **Independent leg growth is now required (AD-023):** read
> `docs/character/2026-09-08-independent-muscle-growth.md` before more growth
> authoring. Calves, quads, hamstrings and glutes must develop independently;
> the old lower mean loses that information. `ch-muscle-growth` now gates
> body completion. Do not freeze the aggregate-growth study or fit production
> clothing to it as though this migration were finished.
> The first control gallery was rejected as too similar (AD-024).
> The [distinct v2 gallery](../../design/authoring/2026-09-08-lower-muscles-v2/index.html)
> adds actual anterior/posterior anatomy and matched side views; its scoped
> 33-check geometry suite passes, but the glute lower edge is too shelf-like.
> AD-025 asks for roughly 1.5–2× added quad/hamstring/glute growth to read with
> clothing and at map scale. The [v3 comparison](../../design/authoring/2026-09-09-lower-muscles-v3/index.html)
> now shows both stronger targets plus a 100 pt size proxy, with calves unchanged.
> Its 37 scoped geometry checks pass. The glute lower taper improves, but
> its upper ridge remains angular; clothing/live-camera readability is unproven.
> Production appearance keys, garments, full mixed-pose validation and live
> weights do not yet consume these artist fields.

> **Anatomical source study (2026-09-08):**
> `docs/character/2026-09-08-hero-motion.md` and
> `tools/character/tests_source` track `ch-body-script` on
> `codex/avatar-body-source`. It is stage-two authoring only: the face,
> final materials and posed-motion gates remain open. No production body
> freeze, fitted garments or phone replacement has occurred.
> The current source has revised shoulders/face and four authored idle/walk
> clips. The default fixed-pelvis walk still slides; camp endpoints and full
> posed acceptance remain open. Pelvis motion and seam-preserving topology
> are documented proposals, not ratified contract amendments.
> See `2026-09-08-uv-seam-proof.md` before attempting a seamed atlas;
> the export helper and raw-index topology check are not yet aligned.
> The [motion-study workflow](../../design/authoring/2026-09-08-hero-motion/README.md)
> preserves the dated v6 breathing/walk/growth reel; current source is v8.
> Check its dated `demo.json` receipt for completion; an MP4 appearing during
> rendering is not evidence of a finished reel or of game integration.

> **Live technical proof (2026-09-08):**
> [signed iPhone evidence](2026-09-08-runtime-proof.md) and
> [USDZ/runtime instructions](../../tools/character/runtime/README.md) cover
> `ch-runtime-proof`: simultaneous skinning, growth and kit in a DEBUG RealityKit
> lab. The production body, natural motion and full map/fight integration remain
> separate work; this does not approve the technical mannequin as final art.

> **Current visual authority (2026-09-08):** `docs/art/visual-standard.md`
> and `design/style/approved-visuals.json` record the approved character/fight
> look and Closer map framing. `docs/product/2026-09-08-intent-only-combat.md`
> makes intent-only binding. These supersede conflicting presentation guidance
> below, not mesh/generator schemas or combat balance. Read them before visual
> work; run `python3 tools/art/validate_art.py` before handing it off.

**Superseded on 2026-09-05 by `docs/art/handover.md`.** The art pipeline
contract (`docs/art/art-pipeline-contract.md`) now governs how the body and
garments are made; this file remains the record of the demo path (bake,
Swift integration, bundled bakes) that the art feeds into.

Paste this, or point Claude at it: *"Read docs/character/avatar-handover.md and
docs/superpowers/plans/2026-09-04-production-avatar-punch-card.md, then pick the
next unticked item."*

You are continuing the **Ironroad avatar**: the character that grows with the
player's training, wears equipment, sits at camp on rest days, and walks the
world map. On 2026-09-04 the decide-once contracts, the reference pipeline and
the world tools were finished, verified and pushed on branch
`worktree-character-contract`; P1 (texture coordinates) and the proof
renderer's shading followed the same night. What exists proves the contract;
it does not look like the game, and Ollie has said so twice now: the dressed
sheet is a mannequin with tube limbs and no face, and only the art track
changes that. The punch card is the list of work that closes that gap. Your
job is to work down it.

## Read first, in this order

1. `docs/superpowers/plans/2026-09-04-production-avatar-punch-card.md` — the
   plan. Every item names the file it lands in and the test that proves it.
2. `docs/character/character-contract.md` — binding for every body, garment,
   prop and clip. §13 lists the decisions and why; §13.20 is the latest batch.
   Do not reopen a §13 decision without writing a new §13 entry.
3. `docs/character/garment-authoring-guide.md` — what an artist is told.
4. `tools/character/README.md` — commands, layout, tests.
5. `design/character/turnaround-reference.png` — the look we are aiming at.
6. `docs/world/world-contract.md` only if you touch the world side; the seam
   between the two is that the campfire node's fire sits at the character's
   `socket_fire`.

## Where things are

| Thing | Path |
|---|---|
| Contract, guide, plans | `docs/character/`, `docs/superpowers/plans/` |
| Pipeline package | `tools/character/ironroad_character/` |
| Tests (module tests + `test_conformance.py`, one test per §12 row) | `tools/character/tests/` |
| Build-everything and dressed-preview scripts | `tools/character/scripts/` |
| Built assets, specs, manifests, previews | `assets/character/` |
| Bake package, its tests, profiles, demo appearances | `tools/character/ironroad_bake/`, `tools/character/tests_bake/`, `assets/character/profiles/`, `assets/character/appearances/` |
| Demo-path design and plans | `docs/superpowers/specs/2026-09-04-avatar-demo-path-design.md`, plans `2026-09-04-bake-and-renderer-plan.md`, `2026-09-04-app-avatar-plan.md`, `2026-09-04-sculpted-body-loader-plan.md` |
| Swift determinism port, golden vectors | `Sources/IronroadCore/Avatar/`, `Tests/Fixtures/avatar/golden-vectors.json` (from `tools/character/scripts/export_golden_vectors.py`) |
| Atlas loader, views, bundled bakes | `Apps/Shared/Avatar/`, `Apps/iOS/Resources/Bakes/` |
| World tools, tests, golden regions | `tools/world/`, `assets/world/` |
| Pages | atlas `https://claude.ai/code/artifact/ee9703a1-8a58-48cf-8255-3c91eeb7564c`, punch card `https://claude.ai/code/artifact/35bbb7f6-2de1-4c05-9436-c3b3e7fbfb59` |
| Memory notes (auto-loaded) | `character-and-world-contracts`, `production-avatar-punch-card`, `model-assignment-by-role` |

## Verify you are where this document says you are

`scripts/test-python.sh` (`./scripts/test.sh --python` runs it after the
Swift suite) now wraps the character, bake, world and art pytest lines
below into one gate (`qa-python-toolchain`), creating `.venv` and installing
`tools/character/requirements.txt` / `tools/world/requirements.txt` if
needed. The manual invocations still work for running one suite on its own:

```
git log --oneline -3                      # c51cf44 manifests after P2, 1ded436 demo set re-baked, 50522aa plan B merged
cd tools/character && ../../.venv/bin/python -m pytest tests -q --ignore=tests/test_conformance.py --ignore=tests/test_validate_smoke.py
                                          # 544 passed, 4 failed, 13 skipped, ~4-6 min --
                                          # the 4 failures are the already-filed ch-body-resculpt-wip
                                          # (open), not a fresh regression; see HANDOVER.md Running it
../../.venv/bin/python -m pytest tests_bake -q                     # 153 passed, ~30 s
cd ../world && ../../.venv/bin/python -m pytest tests -q          # 273 passed
PYTHONPATH=tools/character .venv/bin/python -m ironroad_character verify   # 10 manifests, 40 PASS rows, no FAIL
swift test --filter IronroadCoreTests                              # 219 passed (12 avatar golden-vector tests among them)
xcodebuild ... test -only-testing:IronroadTests                    # 78 passed in 14 suites (see the app plan for the command)
```

To see the demo: build the app for the iPhone 17 Pro simulator (the command
is in `docs/superpowers/plans/2026-09-04-app-avatar-plan.md`), install it,
then `SIMCTL_CHILD_IRONROAD_BAKED_AVATAR=1 SIMCTL_CHILD_IRONROAD_DEMO_LEG=4
SIMCTL_CHILD_IRONROAD_DEMO_IDLE_DAYS=21 xcrun simctl launch booted
uk.co.ollie.ironroad`: the baked character plays the camp chain at the cart
node. `--ironroad-demo-skills` shows the equipment-profile stage.

The full conformance suite (`tests/test_conformance.py`) takes about 30
minutes because it re-runs the garment T-ANM-07 matrix, and
`tests/test_validate_smoke.py` re-runs it again; both together took 55
minutes on 2026-09-04 (70 passed, 1 skipped). `IRONROAD_FAST=1` skips the
matrix and takes about five. Run the full one before a commit that touches
assets. A single tool call cannot outlive ten minutes: run a build chain or
the suite detached (`nohup ... &` to a log) and watch the log.

## How to work here

- Work in your own git worktree on a branch off `worktree-character-contract`
  (or off master once it is merged). Never `git stash`; commit WIP instead.
- The fleet convention: Fable writes specs and plans, Sonnet 5 implements,
  Opus 5 QAs against the plan. Pass the model explicitly. Do not launch
  multi-agent workflows unless Ollie asks; he turned that off after a long day.
- Implementers **report** contract or spec problems; they never edit the
  contract or a spec to make their output pass. Diff `docs/` and
  `assets/character/specs/` after every agent run. Two agents did exactly this
  (a world rule, and a 36-pair intersection whitelist aliased onto every clip)
  and both had to be undone.
- Say what a deliverable will *look like* before building it. The reason this
  handover exists is that nobody said the reference body would look like a
  placeholder until the end.

## Here be dragons

**Manifests hash every module.** `manifest._module_files()` hashes every `.py`
in the package. Any code edit stales all 40 manifests, and `verify` and
T-MAN-01 fail until you rebuild. Finish every module edit, then run
`tools/character/scripts/build_all.py` once. Do not rebuild after each edit.

**Garment builds are slow by contract.** Each garment validation runs the
corner × clip × sampled-frame matrix: about 12 minutes per garment, the three
in parallel. Earlier, with the body's own creases counted per garment, it was
2.3 hours and failed. If a garment build takes over 20 minutes something has
regressed in `validate._anm07_env02_matrix`, not in the garment. Kill leftover
`ironroad_character build` processes before restarting a chain; a killed chain
leaves them running.

**Do not put the clamp or the despike back.** The 5 mm corrective gate
(§3.4.6) bounds what a *sculpted* corner leaves outside the corrective's
support. Two earlier attempts read it as a bound on the corrective's own size
and shrank a 68 mm armpit correction to nothing, which creased the
mass-and-lean corner and folded the thigh in the sit. A derived corner reports
its reach outside support (about 9 mm upper, 13 mm lower) and fails only past
the 30 mm feather.

**Rule 5 creases are reported, not hidden.** In the seated clips the
linear-blend skin folds the thigh at the knee, the belly at the hips, the
chest at the shoulders, by thousands of pairs per clip. §8.9 rule 5 counts
them. Do not widen rule 1's radii, cap the counts with an arbitrary number, or
declare same-region pairs to make them vanish. If they matter at the
equipment-screen scale, the answer is pose-space correctives as a contract
amendment (punch card N2).

**Garment triangles are the skin they bind to.** Rules 1, 2 and 5 apply to a
garment triangle by its bound region, with *posed* joint positions. The body's
own pairs are the body's row (`test_camp_reach_poses_do_not_self_intersect`),
not re-tested per garment. An earlier validator used rest joint positions and
re-counted the body per garment; both were wrong.

**Sitting lowers `hips`, never `root`.** `root` is the ground reference and
parents the fire, bedroll and pack sockets. The hips drop is a translation
channel on the hips node (`AnimationClip.hips_translation`,
`forward_kinematics(joint_offsets=...)`). `animation.compose_pose` ignores it
on purpose (intersections are invariant to a whole-body shift); anything that
checks a *ground-relative* quantity in a pose must apply it, as
`animation._positions_at_frame` does.

**Measurement loops move with the skin.** `geometry.plane_section_samples` cuts
the plane at channel zero and re-evaluates the same skin points on the morphed
mesh. A plane fixed in space read the pelvis dropping as shrinkage. Do not
revert to `plane_section_extent` for growth measurements.

**Rigid torso plates.** Hang them from `spine_02` and end the front plate below
the collarbone; a plate from `spine_03` swung 2 cm into the belly at slumped
bearing. A rigid plate on a bare torso will intersect the skin at full mass
because a per-axis affine fit cannot follow local bulge; that is why the demo
cuirass wears a gambeson, and why a real cuirass should too.

**The clips spec declares contact pairs honestly.** `assets/character/specs/
clips/clips.spec.json` is generated from `animation._DEFAULT_CLIP_CONTACT_PAIRS`
(itself from `contract.DEFAULT_CONTACT_PAIRS`, 21 pairs). Regenerate it after
changing either; never hand-add pairs to make a clip pass.

**The demo garments are not art.** `demo_garments.py` makes the three sources
and five props as offsets of the body mesh; `demo_garments.write_all(body_doc,
'assets/character')` regenerates them. They exist to exercise the three
deformation modes. The tunic source doubles as the T-CMP-01 fixture under
`tests/fixtures/compat_1_0_0/`; that copy is frozen and must not track changes.

**Texture coordinates are carried, never authored (P1, 2026-09-04).**
`gltf.Primitive.texcoords` is `TEXCOORD_0`, float, glTF orientation, carried
verbatim through the codec, `garment._build_piece` and `build_prop` (§1.5,
§13.21). T-GAR-14 fails a textured material used by a piece without UVs and
reports the UV range without gating it (§3.1 fixes [0, 1] for the body
alone). Within one node, glTF primitives that disagree on carrying
`TEXCOORD_0` lose it after the §4.3 merge, as normals do. The demo sources
carry a planar projection and the tunic a 64 × 64 weave PNG so the committed
assets exercise the path; that is plumbing, not art. The procedural body has
no UVs; a sculpted body's arrive with P2.

**The proof renderer shades but samples no texture.** `preview` and every
build's contact sheet Lambert-shade from normals `cli._render_contact_sheet`
derives from the concatenated mesh (built garments carry none), under a
camera-relative key light, at 3× supersampling, composited over the sheet's
grey. The light and shading constants are pinned by a test in
`test_render.py`; change them deliberately and say so here. The tunic's
weave is invisible until P4. Previews remain unhashed and uncompared (§9.4).

**No sculpted-body path yet.** `body.build_body` ignores `generator` and
`source`. §11.3 describes the source file (keys `ir_mass_upper/lower/lean`,
corners `src_corner_upper_lean/lower_lean`, weights and regions from the
artist's skin weights). That is punch card P2.

**Two `tests` packages.** `tools/character/tests` and `tools/world/tests` are
both packages named `tests`; one pytest invocation over both raises
`ImportPathMismatchError`. Run them separately, from inside each `tools/<x>`.

**The shell guards.** A pre-tool hook blocks heredocs, `git stash`, force
pushes and compound commands whose executable is computed. Use the Write/Edit
tools for files, single plain commands with absolute paths, and note that a
`cd` in one command changes the working directory for the next.

**Sessions die.** This build lost three sessions to limits, a 502 and a
reboot. Scratch directories are wiped; anything you would need again goes in
`tools/character/scripts/` or the repo. Workflow runs can be resumed with
`resumeFromRunId`; cached agent results are under the session's subagents dir.

**The bake lives in its own package.** `tools/character/ironroad_bake/` (tests
in `tools/character/tests_bake/`) consumes built assets and is not hashed by
any manifest, so renderer and bake edits never stale the assets; editing
anything in `ironroad_character/` still does. `python -m ironroad_bake bake
<appearance.json> <profile.json> [--jobs N]` writes
`assets/character/bakes/<bake_id>/{atlas.json, sheet.png}` (gitignored). The
demo set is `tools/character/scripts/bake_demo_set.py` (about two hours with
`--jobs`); three of its ten bakes are committed under
`Apps/iOS/Resources/Bakes/` with the index, the rest are ignored by
`.gitignore` and regenerated. A journey key costs about 4.6 minutes
uncontended against Gate 1's 60 s. Sheets are paged (`sheets[]` and a
per-rect `page`, at most 2048 × 8192 each) because a journey atlas ran to
56 000 px tall; the Swift loader decodes pages lazily. A rebuild of the
assets changes every manifest fingerprint and therefore every bake id, so
re-run `bake_demo_set.py` after any rebuild and update the three whitelisted
bake directories in `.gitignore`.

**Agents stop themselves to wait.** A subagent that arms a monitor or a
background job and ends its turn is not woken by it; it looks finished with a
one-line "waiting" result. Resume it by message and tell it to poll with short
commands inside one turn. An isolated worktree given to an agent is branched
from `master`, not from this branch; both plan B and plan C agents had to
`git checkout -b <branch> avatar-p1-texcoords` themselves. The scratchpad
directory is shared between concurrent sessions, so a log named the same by
two agents interleaves. An API authentication lapse killed three agents at
once on 2026-09-05; their work was intact and each resumed by message.

**The numbers on the atlas were measured, not chosen.** Bideltoid 0.52 m,
shoulders band 8–30 %, monotone tolerance 1 mm, pool 0.48 × 0.36 m with a
60 % seated allowance, marker distances 0.45/0.45/0.55 m: each replaced a
first-draft number that the frozen skeleton or the real seated pose made
impossible. If a row fails on a number, measure before you move the number,
and write the §13 entry when you do.

## High-value items, in order

P1 (texture coordinates) and the proof renderer's normals and supersampling
shipped on 2026-09-04; the plan that did it is
`docs/superpowers/plans/2026-09-04-p1-texcoords-and-proof-renderer.md` and is
the template for the next item (Fable plan, Sonnet implementer, Opus QA, one
rebuild at the end).

On 2026-09-05 the demo path shipped: P2, P3, P4's Python renderer, P5, P6,
S1, S3 and S4 (`docs/superpowers/specs/2026-09-04-avatar-demo-path-design.md`
and its three plans). The app shows the baked character on the map and the
skills stage behind `--ironroad-baked-avatar`; three bakes are bundled.

1. **D3, the art source, is the only thing that changes the look.** Every
   piece built is body-agnostic; a sculpted body goes through P2's loader and
   drops into the bake and the app without a line of app code. Until then
   Ollie sees a mannequin, and has said so twice.
2. **Gate 1 speed.** After the covered-pixels compositing fix a journey key
   is about 4.6 minutes uncontended (29 ms per sprite, 9408 sprites) and an
   equipment key about 3 minutes, against 60 s. The rasteriser is 47 ms per
   body; what remains is the fragment bucketing inside it, the sprite count
   (8 yaws × stride 2 is the profile's own choice), the 3× supersample, or
   leaving Python. `--jobs` only pays off with many (clip, yaw) units.
3. **Sheet paging in the app** (schema 1 with `sheets` and per-rect `page`)
   so a journey atlas never needs a 56 000 px texture; and the map should
   draw the atlas's `props` layer once real props exist (A4).
4. **Small product tweaks** the renders exposed: `socket_halo` sits at
   1.70 m, below the crown at 1.80 m, so the nimbus reads as a collar; a
   registry change (§2.6). The map strip under a sheet crops the taller
   sprite's head.
5. **S2 for real**: the server is a Swift binary; a server bake means Python
   in the image or a different host. The loader is behind `BakeStore`.
6. **Then the artist** (A1–A4) with a spec sheet from the registries, N1 with
   an animator, N2 after Gate 2.

## What not to spend time on

- Improving the procedural body's looks. It is a placeholder; art replaces it.
- Tuning contract numbers to make the demo assets look better.
- Re-running the full conformance suite on every edit. Use `IRONROAD_FAST=1`
  while iterating; run the full suite once before committing assets.
- Writing safety comments that describe a mechanism that is not there. The
  review fleet's dominant finding on this build was prose asserting absent
  mechanisms; if a comment claims something, there is a test for it or the
  comment goes.
