# Canonical loot casket v1 (AD-037)

Ollie approved this pair on 28 September 2026 as the canonical way loot is
presented to the player ("That looks great." and "as it will be the canonical
way we get loot to the players"). The art chat's package on the SSD archive,
`/Volumes/2TB_SSD_Storage/MacOffload/Archives/ironroad/art/2026-09-28-lit-casket/canonical-loot-casket-v1`,
is the durable original; this folder is its repository record.

- `masters/` holds the two 1254 × 1254 RGBA originals, byte-identical to the
  package (hashes in `manifest.json` and `package-manifest.json`).
  `RoadwardenCasketOpenLit` is a lighting-only edit of the app's
  `RoadwardenCasketOpen`, so it keeps that plate's registration exactly.
  `RoadwardenCasketBaseLit` copies the open master's body pixels unchanged
  (`provenance/exact-pair-verification.json`, 845,864 shared pixels, none
  different) and replaces the lid with a soft halo.
- `provenance/` holds the exact prompts, the compositing and export scripts,
  the shared-body mask and the verification record, copied unaltered.
  `APPROVAL.md`, `prompt-back.md`, `package-README.md` and
  `package-manifest.json` are the package's own files.
- `manifest.json` is this repository's record: approval, master and provenance
  hashes, and which package exports the app ships in which image-set slot.

The app ships only the exports it displays: `RoadwardenCasketOpenLit` at
384/768/1024 px for the 300 pt reveal and `RoadwardenCasketBaseLit` at
64/128/192 px for the 54 pt opened drop casket, as the 1x/2x/3x slots, each
chosen so its pixels cover the displayed points times the display scale. A
larger future use needs new slots taken from the masters or their package
exports, never a resample of a smaller export. Rejected and superseded
candidates from the art chat are not copied here or into the app.

Not covered by this approval: a matching closed state, a separate animated
lid, and device acceptance. The closed and lid art still needed is described
in `docs/art/2026-09-28-loot-casket-closed-and-lid-brief.md`.
