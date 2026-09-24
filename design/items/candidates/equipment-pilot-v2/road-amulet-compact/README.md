# Compact road amulet candidate

A sibling compact icon responding to the native 25/31-point critique. The approved road amulet remains unchanged. This candidate needs the art director's appearance choice before it replaces any runtime item artwork.

`images/` contains the exact built-in ImageGen output and prompt. `manifest.json` pins the image and reference hashes. `export.swift` is a one-candidate copy of the approved export recipe, preserving its 76% visible footprint and transparent sRGB 256/512/768-pixel renditions; `runtime-exports.json` pins those files. Run from the repository root with the same external Swift cache and TMPDIR as the approved exporter. `--check` compares exact outputs.

The DEBUG-only `road_amulet_compact` appearance identifier is available in the isolated native proof route. It is not a gameplay item and is absent from the Release appearance enum. Resource bytes may exist in the shared catalog while this PR remains a draft. AD-034 records its proposed status.
