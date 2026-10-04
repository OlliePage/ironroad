# Blender traveller authoring

This adds a complete standing Blender study beside the existing pixel proof. It reuses the MakeHuman body and independent muscle contracts from `../pixel/` while preserving the earlier body and growth behaviour.

To reproduce all seven builds, the saved model, reopen checks and gallery on this Mac, run this single command:

```text
python3 /Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/ch-traveller-model-polish/tools/character/studio/rebuild.py
```

The script checks the mounted SSD UUID and writability before creating output. Results go to `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/ch-traveller-model-polish/rebuilt/`. It uses the existing `/Applications/Blender.app` (verified with 5.2.0 LTS), its existing isolated external profile, and a process-specific external temporary directory. It installs nothing. Host Python needs the already-installed NumPy and Pillow; the render itself uses Blender's bundled Python and NumPy. The existing MakeHuman export is checked in, so rebuilding does not import or regenerate a new person through MPFB.

`run.py` accepts a subset of the named cases or views for internal iteration. Saving always includes every driven key and requires `account-study` among the selected cases. The supported kit pose is standing. Blender Python errors propagate as a failed process.

| File | Responsibility |
|---|---|
| `geometry.py` | Identity/frame corrections and independent twenty-stage muscle deltas. |
| `build.py` | Body, shape drivers, authoring skeleton, eyes, studio and cameras. |
| `face.py`, `materials.py`, `kit.py` | Fitted hair, surface materials and posed standing equipment. |
| `material_ids.py`, `review.py` | Material-aware palette conversion and labelled comparisons. |
| `verify.py` | Fresh-process saved-source verification of all control stages. |
| `tests/test_controls.py` | Independence, progression and mixed-body invariants. |

The saved sliders keep the account pose and kit fixed. They are body-authoring controls, not a runtime character configurator. Each rebuilt case recalculates body, growth-aware pose and fitted kit. The 163-bone authoring rig, procedural shaders and static garment require further production work described in the [review](../../../design/reviews/2026-10-04-traveller-studio/README.md).

## Reference modelling checkpoint

`reference_rebuild.py` rebuilds the newer static level-one model, fixed-UV reference colours, all body and face cameras, neutral clay views and the same-model pixel variants. Its saved source is separate from the older growth proof above. See the [reference study source](../../../design/authoring/2026-10-04-traveller-reference-study/README.md) for the design contract, durable Blender location and qualification. Both rebuild entry points use the verified SSD; neither installs dependencies.
