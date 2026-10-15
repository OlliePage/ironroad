# Accepted rounded muscle sculpt

**USER decision AD-027 · 2026-09-09 · Ollie.**

> looks much better, lets save that and update the tech tree

This accepts the rounded v4 lower-body sculpt shown in [the gallery](index.html)
as the source-shape baseline to carry forward: full rounded glutes, softer
quad/hamstring transitions and the larger independent growth range. Preserve
the unchanged independent calf shape, fixed stature and skeleton. Do not
return to the rejected angular v3 or smaller v2 shapes as the default.

## Exact version accepted

The source, author, renders and validation were saved in commit
`a213556c56c9b5fbb6239d387833d16cdef2e534` on `codex/avatar-body-source`,
carried by [draft PR #52](https://github.com/OlliePage/ironroad/pull/52).
Paths below are relative to this directory except for the author script.

| Artifact | SHA-256 |
|---|---|
| `muscles.source.glb` | `8b7c7c081cb6b5da27d0b1b64c6f9f365fcfd02327ea06117a1df6bf8618808a` |
| `tools/character/blender/lower_muscle_sculpt_v4.py` (repository-relative) | `3d8293e50495b97474de598c5f106f48e887658295655709ef0f4f4a89a485d4` |
| `views.json` | `a843cfbb200d9bcc2da09672de0bcd40ba5c453962cdca96461474cd5c170f8c` |
| `glutes.png` | `47c8c851c96bf86f84b0a30c6ce9e124a0926dfd242a2fb1eed5fd5d44b87657` |
| `quads.png` | `368d5ddd6fc8fe8da1f350aa690df044095fa6868f3d01c66336a819dc3045cb` |
| `hamstrings.png` | `70a281fa6716a88bc5d0c46e7910411bdce84037984fe9fb65acd23fe3d10383` |
| `map-scale.png` | `bb190d8e57ee774654bf42bb4e3731cb57065906d28e6b08d029a4e18c36b1e7` |

[Study provenance](study.json), [geometry checks](geometry-checks.json) and
[captured test records](validation/README.md) retain the evidence and its
limits: 493 fast checks, 90 scoped geometry tests including 55 clean complete-body
collision cases, and 56 original imported-body measurements passing. The
historical source/render receipts correctly say there was no art approval at
capture time; they are not rewritten after this later USER decision. This
record is the subsequent acceptance, not a new render or validation run.

## Scope and remaining work

This is **sculpt acceptance**, not a production body freeze or approval of
the finished character, materials, clothing, motion or actual game-camera
presentation. The reviewed images are neutral-clay source comparisons with
a 100 pt map-size proxy. Known minor attachment creases remain recorded;
acceptance does not erase the diagnostic observations or relax any gate.

The next work under `ch-muscle-growth` is versioned production channels and
appearance identity, preserving the accepted shapes through the importer,
runtime converter, live renderer and stills. Mixed growth/definition, all
required poses, fitted clothing and real map/fight captures still need their
own acceptance. Full body freeze also retains the face/material, UV and
motion gates already recorded in the avatar handover. No production asset,
schema, iPhone or Watch build changes as a result of saving this approval.

The overall `ch-muscle-growth` and `ch-body-script` nodes therefore remain
`active`; the accepted source is a completed checkpoint inside that work,
not a completed production feature. AD-018's overall character/fight look
and AD-016's Closer map framing remain the visual anchors.
