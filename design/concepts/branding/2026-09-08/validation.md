# Brand exploration validation

8 September 2026 · `ch-brand-exploration`

## Automated checks

The local review was opened in headless Chromium through Playwright 1.61.1.

- All 13 image elements decoded: the identity board, three large icons and
  nine small-size previews. No JavaScript or failed-request errors occurred.
- No horizontal overflow at 1280-pixel desktop and 390-pixel mobile widths.
- Rounded-square, circular and square controls update every icon preview and
  their pressed states. Enter activates the focused circle button.
- The nine small images render at exactly 60, 40 and 32 CSS pixels for each
  of the three compared designs.
- Both standalone concept PNGs are 1254 × 1254, opaque. The identity board is
  1536 × 1024, opaque. Dimensions and alpha were inspected with `sips`.
- Local links and image references resolve within the review worktree.
- `python3 tools/roadmap/build_tech_tree.py --check` and `git diff --check` pass.

## Visual review

[Rounded-square comparison](review-rounded.png) and
[circular comparison](review-circle.png) are browser screenshots of the actual
standalone images, rather than a generated montage. A full mobile review
screenshot was also inspected locally.

Both revised mauls retain the plate head, straight shaft, wrapped grip and
wrist loop. The head and loop survive the circular crop. The stamped treatment
has stronger separation at 32 pixels; the painted treatment communicates iron
and leather more clearly at larger sizes. The current FS letters dominate its
comparison, and its decorative frame is cut by the circular mask.

The generated identity board spells Iron Road correctly and contains the
intended tagline and palette labels. Its icon mockups and outline rings are
illustrative; they are not production asset exports. The stamped raster still
has subtle tonal variation, so a future single-colour mark requires a vector
redraw rather than being described as an already finished two-ink logo.

## Boundary of this evidence

This proves that the design proposal and interactive comparison are reviewable
on the branch. It does not prove installed iPhone/Watch icon rendering or Apple
appearance variants. No app source, catalogue asset or display name changed;
Swift and Xcode builds were therefore not run for this concept-only change.

The roadmap release is `branch` for the completed exploration. User selection
and implementation of a production identity remain separate work.

The session has no Claude Artifact tool. The required roadmap commits were
published through the repository's master/Pages route; the Claude artifact
preview could not be refreshed from this session.
