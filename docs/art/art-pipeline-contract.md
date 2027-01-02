# Ironroad art pipeline contract

> **Current visual authority (2026-09-08):** `docs/art/visual-standard.md`
> and `design/style/approved-visuals.json` record the approved character/fight
> look and Closer map framing. `docs/product/2026-09-08-intent-only-combat.md`
> makes intent-only binding. These supersede conflicting presentation guidance
> below, not mesh/generator schemas or combat balance. Read them before visual
> work; run `python3 tools/art/validate_art.py` before handing it off.

**Version 1.3.0, amended 2027-01-02 (AD-086); amended 2026-09-23 (AD-029); amended 2026-09-08; ratified 2026-09-05.** This document fixes how every piece of
art in Ironroad is made: characters, garments, props, world plates, icons. It
sits beside the character contract (`docs/character/character-contract.md`)
and the world contract (`docs/world/world-contract.md`), which fix *what* is
made; this one fixes *how*, and *who decides*. It was written from the
research in `docs/research/2026-09-05-ai-art-workflows.md` and ratified by
Ollie in the same session (decision AD-008).

The rule underneath every clause: **a person chooses the look, code makes the
geometry, the game's own camera is the judge, and every choice is written
down with its author.** The mannequin of 2026-09-04 happened because the
machine was built before the look was chosen; this contract exists so that
does not happen again.

---

## 0. How to use this document

| You are | Read |
|---|---|
| Starting any art task | §1, §2, §6 |
| Generating concept images | §2.1, §3.1, §4 |
| Writing or changing a Blender script | §2.2, §3.2, §4 |
| Integrating an asset into the build or the app | §2.3, §2.4 |
| Reviewing or scoring art | §2.4, §2.5, `docs/art/critique-rubric.md` |
| Recording a decision | §2.6, `docs/art/decision-log.md` |
| Changing this contract | §7 |

`tools/art/validate_art.py` checks the parts of this contract a script can
check (§8). It runs in the module test suite; a red row is a contract breach,
not a warning.

---

## 1. Roles

**1.1 The art director is a person.** Ollie chooses looks, accepts or rejects
candidates, and decides what ships. No AI session may take a look decision;
it may only propose one, and a proposal is marked `proposed` in the decision
log until the art director accepts it.

**1.2 AI sessions are the artists and engineers.** They generate candidates,
write geometry scripts, integrate, render, and critique. A session may do any
of these, but not two of them on the same asset in the same session where
§2.3 or §2.5 says otherwise.

**1.3 The critic is a stranger.** A critique (§2.5) is done by a session that
did not make the thing, is given the rubric and the images only, and is not
told which image is newer.

**1.4 Nothing is approved by the session that made it.** A session that
reports "done" on an asset is reporting that the gates in §2 passed, never
that the art is good. Whether it is good is the art director's call, made on
the §2.4 evidence.

---

## 2. The six stages

Every asset goes through all six, in order. A stage's **output** is a file at
the §5 location; its **gate** is what must be true before the next stage
starts. A stage with no file output has not happened.

### 2.1 Concept: the look

**Input.** The subject (a character, garment, prop, plate or icon), the
existing style anchors (§4), and the camera the asset will be seen from.

**Work.** Generate candidate images with the image skill (§3.1). For a new
subject, at least three candidates that differ in a way the art director can
choose between (silhouette, palette, era, detail level), not three near
duplicates. Every candidate is made with the relevant style anchor passed as
the first reference image, and the prompt names the camera (§4.3) and the
palette (§4.2).

**Output.** `design/concepts/<subject>/<date>-<slug>.png` and, beside each
image, `<same name>.prompt.txt` holding the exact prompt and the reference
images used, so the candidate can be regenerated or varied. A contact sheet
of the candidates for the art director is optional; the sidecars are not.

**Gate.** The art director names one candidate (or none, with what to
change). The choice is a decision-log row with origin `USER`, and the chosen
image is copied to `design/style/<subject>.png` as that subject's anchor
(§4.1). Geometry work on a subject with no anchor is a breach.

### 2.2 Geometry: the script is the source

**Input.** The subject's anchor, and the contract that governs the subject:
the character contract for bodies, garments, props and clips; the world
contract for plates, props and vistas.

**Work.** Model in Blender by writing a Python script that builds the asset
from nothing: armature at the registry's rest positions, mesh, vertex groups,
shape keys, materials, UVs, textures painted or projected from the anchor,
and the export call. Blender MCP (§3.2) is the way a session iterates: it
runs the script, looks, and changes the script. Anything found interactively
is written back into the script before the session ends; a `.blend` file is
scratch, never a source, and is never committed.

**Output.** The script at `tools/<domain>/blender/<subject>.py`, and the
exported asset it produces at the location the governing contract names
(for a character body, the §11.3 source `.glb`; for a garment, its source
`.glb` and spec).

**Gate.** The script runs headless (`Blender -b --python <script> -- --out
<path>`) with no user interface and no network, and produces an asset that
passes the governing contract's validation (`ironroad_character validate`,
the conformance suite, or the world validators). The script is deterministic:
fixed seeds, no dependence on the scene that happened to be open, no reads
outside the repository. Two runs give an asset the validator cannot tell
apart.

### 2.3 Integration: a different session

**Input.** The stage 2 asset and its script, unchanged.

**Work.** A session other than the one that wrote the script runs the asset
through the existing builds (`build_all.py`, the bake, the app's bundle) and
wires anything the app needs. It does not edit the geometry; if the geometry
is wrong it reports back, with the §2.4 evidence, and the geometry session
changes the script.

**Output.** The built assets, the bake, and the app change, on a branch.

**Gate.** The build and the app compile and their test suites pass. Nothing
about the art has been judged yet.

### 2.4 Referee: the game's own camera

**Input.** The integrated build.

**Work.** Render the asset from the real app's live map, fight and equipment
cameras at phone size, following `docs/art/visual-standard.md`. Include short
motion captures for animated work and physical-device performance evidence.
The 64/160 px-per-metre bake profiles remain the referee for stills consumers,
not a replacement for live-camera evidence. Neither a Blender viewport nor
an AI concept proves integration or motion. Editor screenshots are debugging
evidence only.

**Output.** `design/reviews/<date>-<subject>/` holding the in-game renders,
named by view (`journey-l4.png`, `equipment.png`, `camp-fire.png`), and,
when there is a previous version, that version's renders as `A-*.png` and the
new ones as `B-*.png` with the mapping recorded only in a file the critic is
not shown (`key.txt`).

**Gate.** The renders exist for every view the asset appears in. A view that
cannot be rendered is a stage 3 defect, not a reason to skip it.

### 2.5 Critique: scored, blind, rubric first

**Input.** The §2.4 renders and `docs/art/critique-rubric.md`.

**Work.** The rubric for the asset's class is fixed before the change is
made; a change may not add or drop attributes after it is seen. A stranger
session (§1.3) scores every attribute from 0 to 10, with one sentence of
evidence per score naming what in the image earned it. For an A/B, the critic
scores both and says which it prefers per attribute without being told which
is newer.

**Output.** `design/reviews/<date>-<subject>/critique.md` in the rubric's
score-sheet format.

**Gate.** Ship at a mean of 8.0 or higher with no attribute below 6. Below
that, the asset goes back to the stage the critique implicates, with the
critique's sentences as the brief. "I changed a lot" is not evidence; a
higher score is.

### 2.6 Decision log: every choice has an author

**Input.** Any decision that changes what the player will see or how art is
made.

**Work.** Add a row to `docs/art/decision-log.md` at the moment the decision
is taken, not at the end of the session. The row's `origin` is `USER` when
Ollie decided it and `AI` when a session proposed it. An `AI` row is
`proposed` until Ollie accepts it, and no later session may treat a
`proposed` row as a requirement. A row's `status` is kept current: `in
build`, `proposed`, `rejected`, `superseded by AD-nnn`. A `USER` decision is
reopened only by another `USER` row.

**Gate.** `validate_art.py` checks the table's shape (§8). Whether the row
tells the truth is the author's responsibility, and the research is clear
about why: the fishing game's submarine got built because nobody had written
down that nobody had asked for it.

---

## 3. Tools

### 3.1 Concept images

The `codex-imagegen` skill (`~/.claude/skills/codex-imagegen`, from
`yazelin/codex-imagegen-skill`) drives the Codex CLI's `$imagegen` tool,
which draws on the ChatGPT subscription, not an API key. It is for
development-time art only; the app never calls it. Invocation:

```
bash ~/.claude/skills/codex-imagegen/codex-imagegen.sh "<prompt>" <out.png> [<ref1.png> ...]
```

Reference images are named `image 1`, `image 2` in the prompt by their
position. The first reference is always the subject's style anchor when one
exists (§2.1). A generation takes minutes; run it in the background and keep
the prompt in the `.prompt.txt` sidecar.
Codex runs with a workspace-write sandbox rooted in the worktree and has been
seen copying its output into `design/` on its own; after a run, delete any
file it left that is not the candidate at its declared path (they show as
untracked).

### 3.2 Geometry

Blender 5.2 LTS (`/Applications/Blender.app`) with the `blender-mcp` addon
(`ahujasid/blender-mcp`, module `blender_mcp_addon`, server on
`localhost:9876`) and the MCP server registered for Claude Code as `blender`
(`claude mcp add --scope user blender -- uvx blender-mcp`). The addon's
generated-mesh integrations (Hyper3D Rodin, Hunyuan 3D, Sketchfab downloads)
stay off: the research found generated meshes cost more to clean than to
write, and none of them puts joints at the registry's positions. Poly Haven
textures may be used for world materials when the licence is recorded in the
decision log.

Headless runs use the same binary:
`/Applications/Blender.app/Contents/MacOS/Blender -b --python <script> -- <args>`.
`tools/art/blender_rpc.py` is a small client for the addon's socket protocol
so a script or a test can drive a running Blender without the MCP layer.

### 3.3 Referee renders

The live RealityKit map/fight/equipment views are the character's referee;
the live journey composer is the world's. Until those exist, report their
evidence as missing, not as passed by a concept. `ironroad_bake` (§11.4) and
`IRONROAD_BAKED_AVATAR=1` remain valid for the legacy/stills path only.

### 3.4 Generated and third-party meshes

A generated or third-party mesh is an **input**, never an output. It is
committed under a `raw/` directory beside the asset it feeds, with a
`<filename>.provenance.txt` sidecar:

```
tool: Meshy 5, image-to-3D
source: design/concepts/warden/2026-09-07-warden-front.png
licence: Meshy Pro plan, commercial use
date: 2026-09-07
```

A committed script names it in an `# in:` header and does every downstream
step deterministically — decimate to the governing contract's triangle budget,
anchor at the origin, orient +Y up and front toward +Z, scale to metres,
assign materials, export. What the manifest hashes and the build consumes is
the script's output; the raw input never reaches the build on its own. The
licence is recorded in the decision log, as §3.2 already requires for Poly
Haven.

This is what makes the route safe: the input is committed, the script is
committed, and two runs still give an asset the validator cannot tell apart.
A mesh no script declares is a breach (§8, T-ART-08).

Where a generated mesh earns its place is a judgement per asset, and the
principle is that it rises with complexity and falls away when a family or a
fixed viewing angle is wanted: heroes and one-offs (ruins, bosses, creature
blockouts) yes; things needed as families with variation (trees, rocks) or at
200 to 300 triangles (a trail stone, a fire, a bedroll) no, because a script
is quicker than the cleanup; anything seen from one fixed angle at map scale
is drawn, not modelled. `docs/superpowers/specs/2026-09-07-generated-mesh-inputs.md`
sorts the current asset list and argues each row.

**A hired artist's model (AD-086).** A 3D character artist hired by Ollie may
make the traveller's body and clothes. That model is committed as the source
`.glb` that the character contract reads (§4.2 and §11.3 there). It does not
need a Blender script that builds it from nothing (§2.2). Record where it came
from beside it, and its rights in the decision log. The scripted build, the
contract's checks, the game's own camera (§2.4) and the critique (§2.5) all
still apply.

---

## 4. Style anchors

**4.1 One anchor per subject.** `design/style/<subject>.png` is the image
every later generation of that subject is measured against and passed as
`image 1`. Anchors are chosen by the art director (§2.1) and replaced only
by a `USER` decision-log row. The world's anchors on ratification day are the
plates in `design/world/`. The current character and fight anchors, and the
framing-only map reference, are pinned in `design/style/approved-visuals.json`
under USER decisions AD-025/018/019. Their roles and supersession scope are in
`docs/art/visual-standard.md`; old plates do not override the live camera.

**4.2 Palette.** A subject's palette is read from its anchor and named in
every prompt. The chosen anchor supersedes the proposed D4 demo palette
(AD-005); maintain separate world/fight material treatments on one body.

**4.3 Camera.** Every character concept names the camera it will be seen
from: the Closer map follow view, orthographic fight view or equipment view
defined by `docs/art/visual-standard.md`. The 64/160 px/m profiles are stills
profiles, not the new live-camera framing. A
concept that looks right from a camera the game does not have proves
nothing, which is the "flat sandy pancakes" lesson.

---

## 5. Locations

| What | Where |
|---|---|
| Concept candidates and prompt sidecars | `design/concepts/<subject>/` |
| Chosen anchors | `design/style/<subject>.png` |
| Blender scripts (the sources) | `tools/character/blender/`, `tools/world/blender/` |
| Generated and third-party mesh inputs | `<asset directory>/raw/` with a `.provenance.txt` each |
| Exported sources | as the governing contract names them (`design/assets/character/...`) |
| In-game renders and critiques | `design/reviews/<date>-<subject>/` |
| Decision log | `docs/art/decision-log.md` |
| Rubric | `docs/art/critique-rubric.md` |
| Validator | `tools/art/validate_art.py` |

Generated PNGs are committed only as candidates the art director has seen,
anchors, and review evidence; a generation run that produced nothing worth
choosing between is deleted, not committed.

---

## 6. What is not done

Each of these was found the hard way by someone in the research.

- **No whole sprite sheets from an image model, and no per-frame
  regeneration.** Animation comes from the rig and live renderer, with the bake for stills (character
  contract §8), which keep the character the same character in every frame.
- **No generated meshes as sources — but they may be inputs.** A mesh from
  Rodin, Meshy, Hunyuan, an image-to-3D service or a CC0 kit may never be an
  exported source. It may be a **committed input to a script or to a drawing**
  under §3.4. For the character body and its garments not even that: they need
  the registry's joint positions, the region values, the shape keys and the
  growth bands, and the body's whole purpose is that it changes with
  proportion. They come from a script, or from a hired artist's model made to
  the character contract (§3.4, AD-086).
- **No judging from the editor.** A Blender viewport, a preview script or a
  contact sheet is not evidence of how the asset looks in the game.
- **No self-approval.** The session that made a thing does not score it and
  does not decide it ships.
- **No unlogged looks.** A palette, a silhouette, a proportion or a style
  that reached the build without a decision-log row is a breach, whoever
  chose it.
- **No `.blend` sources.** If it cannot be regenerated from a script in the
  repository, it is not a source. A hired artist's `.glb` is the one exception
  (§3.4, AD-086). Their `.blend` files are still not committed.

---

## 7. Versioning

This contract is versioned like the others: the version at the top changes
when a clause changes, and the change is a decision-log row that names the
clause. A session that finds the contract wrong reports it; it does not work
around it.

---

## 8. Conformance

`tools/art/validate_art.py` (run by `tools/art/tests`) checks:

| Id | Rule |
|---|---|
| T-ART-01 | Every `.png` under `design/concepts/` has a `.prompt.txt` sidecar naming a prompt and, if any, its reference images, and every named reference exists. |
| T-ART-02 | Every script under `tools/*/blender/` declares its output path in a `# out:` header, and every asset named that way exists in the tree. |
| T-ART-03 | Every row of the decision log has an id `AD-nnn` in sequence, a date, an origin of `USER` or `AI`, and a status from the §2.6 list; a `superseded by` status names an existing id. |
| T-ART-04 | Every `design/reviews/<date>-<subject>/` directory with a `critique.md` has at least one in-game render beside it, and the critique's score sheet parses to the rubric's attributes with scores in 0–10. |
| T-ART-05 | No `.blend` file is tracked anywhere in the repository. |
| T-ART-06 | The approved-visual manifest pins all three scoped anchors, source-image hashes, exact prompts and current USER decisions; references cannot escape the repository. |
| T-ART-07 | Required handovers, mesh/world contracts, art brief and app spec point to the current visual and intent-only standards. |
| T-ART-08 | Every file under a `raw/` directory in `design/assets/` or `design/` has a `.provenance.txt` sidecar naming a `tool`, a `licence` and a `date`, and is declared by the `# in:` header of a script under `tools/*/blender/`; every `# in:` names a file that exists. |
| T-ART-09 | The [field guide](field-guide.md) is required. The phone and Watch marks match the approved icon export. Every catalogue item except retired coins has artwork for both apps. Run the [inventory audit](inventory-review.md#repeat-the-audit) to check renditions, original cells and review pages. |

What the validator cannot check is written in §1 and §6 so that a reader can.

### Imported references and UI-shell reviews (2026-09-15 reconciliation)

Concept sidecars distinguish `origin: generated`, `origin: user-provided` and
`origin: capture`. Generated artwork still requires the original `prompt:`; a
source receipt or an unavailable-prompt statement does not satisfy that gate.
A user-supplied reference or browser/native capture has no generation prompt:
its sidecar instead names an existing repository evidence file with `source:`
and explains the capture/reference context. Existing untyped sidecars retain
the generated-art requirement. Do not relabel generated artwork as a capture.

A frame/background review uses `Class: ui-shell` and all seven UI-shell
attributes in the critique rubric. This does not claim world, character or
icon acceptance. The class preserves the actual scope of the native gate
review; its original scores and acceptance limits remain unchanged.

### Approved historical prompt exception — 15 September 2026

Ollie explicitly approved a historical exception for exactly the eight images
in `design/style/historical-prompt-exceptions.json`. Original prompt text is
unavailable; this decision does not recover it or assert generation proof.
Each entry pins the exact repository path, SHA-256 of the image and immutable
source commit. The validator fixes the eight path/hash/source-commit tuples in code as well,
so editing an image and its manifest cannot silently replace approved content. It rejects
path escape and verifies approval metadata and all image hashes. A changed image,
a new image or an expanded/malformed manifest cannot use this exception.
Existing sidecars retain the missing-provenance statements and original content.
All other generated artwork continues to require its original prompt.
