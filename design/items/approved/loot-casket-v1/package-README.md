# Canonical loot casket v1

Owner-approved art for Ironroad's loot presentation. Open README and prompt-back.md when handing this package to an implementation agent.

- `masters/`: the two 1254 x 1254 RGBA originals, copied without alteration.
- `exports/<pixels>/`: 64, 96, 128, 192, 256, 384, 512, 768 and 1024 px square PNG pairs.
- `comparison.png`: the approved pair on a dark background.
- `size-review.png`: native-pixel review of the 64, 96, 128, 192, 256 and 384 px pairs.
- `manifest.json`: approval status, checksums, dimensions, alpha checks and shared-body verification.
- `provenance/`: generation prompts, exact-body mask, compositing recipe and verification evidence.
- `prompt-back.md`: implementation handoff.

Keep the entire square canvas, including transparent margins. Both states use the same canvas registration. The hanging brass buckle, grain and ironwork are canonical. The earlier base with a central round rivet is superseded.

The 1254 px masters are the source of truth. Exports use Lanczos resampling of premultiplied RGBA directly from the masters, which preserves soft transparency without dark edge fringes. Never upscale a smaller export or generate a fresh body for another size. At reduced sizes, filtering blends pixels near the lid/glow boundary; the safely interior shared body is verified identical in every pair.

Possible uses: 64-128 px for compact thumbnails; 192-384 px for reward cards; 512-768 px for larger panels; 1024-1254 px for full-screen art and future derivatives. These are options, not device-qualified prescriptions. Choose the raster size from actual displayed points times display scale. No iOS @2x/@3x assignment is implied.

Only open and lidless lit states are included. A matching closed state and separate animated lid remain future work. Runtime names are retained for the brief's resolver compatibility, even though this is now the general loot-casket art authority.

Read APPROVAL.md for owner provenance. No app assets were changed in the art chat. The repository art validator passed against the existing checkout; that check does not establish runtime acceptance of this external package. Preserve this canonical package and the parent archive's generation history.
