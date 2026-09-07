# Generated meshes as script inputs

**Status: proposed by a session on 2026-09-07, adopted by Ollie in the same
session.** Amends the art pipeline contract (`docs/art/art-pipeline-contract.md`)
§3, §5, §6 and §8. Decision-log row AD-013.

## Why this exists

Art contract §6 says, flatly:

> **No generated meshes as sources.** A mesh from Rodin, Meshy, Hunyuan or an
> image-to-3D service may be studied; it may not be a source. Its joints are
> wrong, its topology costs more to fix than a script costs to write, and it
> cannot be regenerated with a changed proportion.

Every clause of that reason is a fact about **the character**:

| The reason | Where it holds |
|---|---|
| "Its joints are wrong" | The body has a 26-joint armature at registry rest positions. A prop has no armature. |
| "cannot be regenerated with a changed proportion" | The body is a function of fifteen levels and eleven worn items across five continuous axes. A campfire is a campfire. |
| "topology costs more to fix than a script costs to write" | True at 200 triangles. Not true at 6 000. |

The world contract settles the second and third rows itself. §11.3: a prop is a
glTF, ground-anchored at the origin, +Y up, front toward +Z, in metres, with a
spec and a triangle budget by class — *"props bake like garments, per bake
profile, at the profile's yaws, once, **because they do not deform**."* No
armature, no `_IR_REGION` values, no shape keys, no growth bands, no
regeneration on a changed proportion. The character's objections do not
transfer, and the contract has been refusing a legitimate route on their
strength.

The research the contract was built from (`docs/research/2026-09-05-ai-art-workflows.md`)
already allows the neighbouring case — *"CC0 kits … are a legitimate starting
mesh if re-rigged to the registry skeleton in the same script"* — and §3.2
already allows Poly Haven textures *"when the licence is recorded in the
decision log."* A generated mesh is the same species of thing as both. What was
missing is the rule that makes it safe.

## The rule

> A third-party or generated mesh — Meshy, Rodin, Hunyuan, a CC0 kit, a Poly
> Haven asset — may be a **committed input to a script or to a drawing**, and
> never an exported source.

Concretely:

1. The mesh lands under a `raw/` directory beside the asset it feeds, with a
   `.provenance.txt` sidecar naming the tool, the source image or prompt, the
   licence and the date.
2. A committed script names it in an `# in:` header and does every downstream
   step deterministically: decimate to the class's §11.3 triangle budget,
   anchor at the origin, orient +Y up and +Z front, scale to metres, assign
   materials, export.
3. What the manifest hashes and what the build consumes is **the script's
   output**, never the raw input.
4. The licence goes in the decision log, exactly as §3.2 already requires for
   Poly Haven.

The property the contract actually cares about — *the build reproduces from
what is in the repository* — is preserved: the input is committed, the script
is committed, and two runs give an asset the validator cannot tell apart. What
changes is only that a step of the geometry may have been drawn by a machine
instead of typed, which is already true of every texture painted from a
concept image.

## What stays banned

Unchanged, and for the reasons §6 gives:

- **No generated mesh for the character body or its garments.** Registry joint
  positions, region values, shape keys and growth bands make the script the
  only way, and the body's whole purpose is that it changes with proportion.
- **No generated mesh as an exported source.** If it reaches the build without
  a script between it and the build, it is a breach.
- **No untracked input.** A mesh nobody can point at is not reproducible, and
  a provenance sidecar is how it becomes so.
- **No licence taken on trust.** Commercial terms vary by tool and plan tier;
  the row in the decision log is where that is settled once.

## Which assets take which route

The sorting principle: **a generated mesh earns its place as complexity rises
and loses it when you need a family or a fixed viewing angle.**

| Asset | Budget (world contract §11.3) | Route | Why |
|---|---|---|---|
| Character body, garments | — | **Script** | Rig, regions, keys, growth bands; regenerated per level. |
| Trail stone, fire, bedroll, marker, light | 200–300 tris | **Script** | At 200 triangles a script is faster to write than a decimation is to clean. |
| Tree, rock families | 800–1 500 tris, density tables per biome | **Script** | You need many with variation, not one hero. A generator has a knob; a mesh does not. |
| Anvil, chest, cairn, gate, stall, cart | 3 000 tris | **Either** | Judgement per asset; the route is recorded, not assumed. |
| Ruins | 4 000 tris | **Generated mesh** | One-off, irregular, no family. |
| The six boss assets | 6 000 tris | **Generated mesh** | Organic heroes. Nobody writes a Python script for The Pale Hart. |
| Creature blockouts (AD-012) | throwaway | **Generated mesh** | A perspective guide that gets drawn over and binned. Twenty-seven of them. |
| Map miniatures, node glyphs | 2D chart (§7) | **Drawn directly** | One fixed angle at map scale; image → 3D → render → sprite is a detour with style drift at every hop. |

## The open question this does not answer

`wd-props-2d` — whether world props are **drawn 2D over the 3D-authored
character or modelled** — is listed in `docs/roadmap/production-schematic.md`
among the few gaps with no design, and it "runs before any prop authoring."
That is a look decision, and art contract §1.1 reserves those for the art
director. This spec does not take it.

The rule above is deliberately written to survive either answer:

- **If props are modelled**, a generated mesh is the input to the export
  script for the heroes.
- **If props are drawn**, a generated mesh is the input to the *drawing* — the
  rough blockout that fixes perspective, proportion and line weight — which is
  exactly the pattern AD-012 already ratified for creatures.

Either way the mesh is an input, the committed artefact downstream is what
ships, and nothing about the rule changes. What the answer does change is the
shape of `wd-hero-meshes` and `wd-stage-props`, which is why both depend on
`wd-props-2d`.

## Cost, and the trial that decides it

Meshy is about $20 a month. The trial is `fi-blockout-trial`: **one creature,
end to end** — concept image, generated mesh, decimate, pose to the fight
camera, drawn over per AD-012 — scored blind against
`docs/art/critique-rubric.md` before twenty-seven blockouts are commissioned.
The creature blockout is chosen as the trial subject deliberately: decision 36
already settled that it is wanted, so the trial waits on no open design
question.

If it fails, the answer for everything smaller was already "script it", and
nothing is lost but a month. `assets/world/props/` and `assets/world/bosses/`
do not exist yet, so no committed work depends on the outcome.

Buying the subscription is Ollie's call and is not a blocker for this spec's
implementation: the contract amendment, the provenance format and the
validator row are worth having for the CC0 and Poly Haven cases regardless.

## A defect found while writing this

`python3 tools/art/validate_art.py` is **red on master**, three rows:

```
T-ART-03 AD-010: status 'accepted' is not in the §2.6 list
T-ART-03 AD-011: status 'accepted' is not in the §2.6 list
T-ART-03 AD-012: status 'accepted' is not in the §2.6 list
```

AD-010, AD-011 and AD-012 were written on 2026-09-06 with the status
`accepted`, which reads correctly but which §2.6 never defined. Contract §8 is
explicit that a red row is a breach, not a warning, so the art gate has been
failing since. `accepted` is the right word for a USER decision that is agreed
but not yet built — `in build` would be a lie about three rows that are not
built — so §2.6 gains it rather than the rows being rewritten. Fixed as task 1
of the plan, before anything is added on top.
