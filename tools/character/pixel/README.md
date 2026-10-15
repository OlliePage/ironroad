# Pixel character authoring utility

This is a bounded source extraction from original PR #288, not adoption of its
traveller artwork. It accepts a complete ten-skill account request, an explicitly
identified body archive and fit coefficients, and returns a NumPy RGBA array with
a content-keyed receipt. Nothing here is called by the phone, Watch, widgets,
server, runtime character generator or `AppearanceKey`.

## Source and input provenance

The nine-file starting closure was extracted byte-for-byte from
`8c8e0a85f0c68e5a6d4ed5d9882f159b68f2049a` (original #288,
`claude/ch-pixel-traveller-proof`), verified at **104,187 bytes**, then deliberately
changed as recorded in `provenance.json`. Original Git blobs and SHA256 values are
retained there. The original branches, artwork, prompts, reviews and outputs stay
in place. No old proof/concept stack was merged.

The body NPZ is **not included**. A known retained input is identified in
`provenance.json`, SHA256
`0edf6c046f559d73ab74539bd24771e1c1c7b292f896b6554cd0352b7b2df491`.
It is 1,398,239 bytes compressed, 47 arrays/26,067,100 bytes uncompressed. Read it
in place; do not duplicate it into this directory or a cache. Its identity also
matches the original #303 studio's `source_body.npz` at the recorded Git commit;
that is provenance, not approval of the later studio mesh. A different archive
requires its own declared hash and must pass schema v1.

The historic review claims CC0 for generated characters/bundled assets. This
extraction does not make a new licence determination. The installed MPFB addon
manifest separately declares GPL-3.0-or-later. No addon, exporter, model, reference
image or Blender installation is vendored. Retain the distinction when packaging
or distributing any future body/artifact.

Historical source comments use branch-local “AD-040” for the traveller. Current
main preserves that owner decision as **AD-042**; current AD-040 is reward fragment
art and AD-041 is potion art. Neither those comments nor this utility establish a
new character-art approval. The current `docs/art/visual-standard.md` and
`design/style/approved-visuals.json` remain authoritative.

## Request contract

Import `tools.character.pixel.render_request` from the repository root. The public
boundary is `RenderRequest`, `BodyResource`, `render` and `capabilities`.
`BodyResource(body_path, body_sha256, fit_path, fit_sha256)` requires both paths and
both lowercase SHA256 declarations. It never selects a body from an environment
variable, an old import or a default Scratch path. `fit99.json` is included;
missing, changed or malformed fit data fails before cache reuse or rendering.

A complete JSON request is, for example:

```json
{
  "levels": {
    "chest": 99, "back": 1, "shoulders": 65, "biceps": 20, "triceps": 83,
    "forearms": 41, "quads": 5, "hamstrings": 72, "glutes": 30, "calves": 55
  },
  "equipped_item_ids": ["ironbound_barbell"],
  "pose": "standing",
  "height_px": 64,
  "width_px": 48,
  "yaw_deg": 0,
  "finish": "pixel-v1"
}
```

All ten independent levels are required, integer 1–99, without coercion or
booleans. Unknown/missing skills fail. Canonical identity includes each named
level and its existing 20-stage weight mapping; swapping chest/back does not
collapse into an averaged appearance channel. Caller dictionaries are copied and
frozen. The inherited low-level `skill_weights` partial-fixture behaviour remains
an internal helper, not the account-request contract.

Fixed modesty linen always remains. Only `ironbound_barbell`, the actual
`EquipmentCatalog.ironboundBarbell.id.rawValue`, is supported. An empty equipped
list removes that existing barbell geometry; it does not redraw the body, linen
or pose. Owning an item is not equipping it. Unknown items, duplicate IDs or an
invented alternative finish cannot silently become a supported result.

| Capability | Result |
|---|---|
| Standing, seated | Existing actual matrices/geometry and NumPy pixel finish |
| Restless, unpacked, fire, camped | `UnsupportedCapability`; no standing substitution |
| Unknown pose | `InvalidInput` |
| Existing barbell equipped / absent | Conditional barbell / fixed linen only |
| PNG, Blender export, external light | Unavailable through this interface |

Dimensions are integer 1–1024; finite yaw is −360…360 degrees. **Height is the
inherited standing-scale input**, not output canvas height. Pose framing and
margins are unchanged: height 64, width 48 yields `(68,48,4)` standing and
`(47,48,4)` seated. Receipts record both requested dimensions and actual shape.
No framing, supersampling, geometry, colour or pose constants were retuned.

## Verification and cache behaviour

Schema v1 requires exactly the existing 47 named arrays, exact numeric dtypes,
consistent vertex/bone dimensions, finite values, required unique rig names,
bounded triangles, valid acyclic parents, positive skin-weight sums and affine
pose matrices. Required body/eye/lip landmarks are nonempty. The retained empty
`genitals` mask is allowed; masks are never silently invented. The body/fit are
hashed and validated on **every invocation, including cache hits**. Arrays are
loaded from those exact verified bytes with `allow_pickle=False`.

Before materialising an array, every NPZ member and cached NPY receives a header
preflight. Only **NPY 1.0 and 2.0** are supported, with a maximum 4 KiB header;
3.0 and other versions fail explicitly. The encoded header length is bounded
before even NumPy's header parser reads it. Plain non-object dtype, positive
one-to-three-dimensional shape and declared payload product must agree exactly
with actual bounded member bytes; truncated and trailing payloads fail. Total
NPZ expansion is limited to 128 MiB. Cached headers must additionally declare
the exact expected RGBA shape and uint8 dtype before `np.load` runs. Small files
with enormous declared shapes therefore fail without allocating those arrays.

Cache identity includes schema, all raw levels/stages, equipment/fixed linen,
pose, finish, camera yaw, requested dimensions, body hash, fit hash, every pipeline
source hash and Python/NumPy/platform identity. `render(..., cache_dir=...)` writes
only an RGBA `.npy` plus JSON receipt. A receipt records actual array hash, shape
and dtype. Missing, truncated, mismatched, false-metadata or wrong-container cache
entries are recomputed; object arrays are never loaded. Each file is atomically
replaced and inconsistent pairs fail verification. Use a dedicated cache
without symlinks; capacity is 128 MiB with explicit refusal, no automatic deletion
of another task's data. Passing no cache returns the array/receipt in memory.

Each miss constructs a fresh body and owns anatomy/subdivision maps in a
context-local cache. Exiting or failing releases it, including nested contexts;
there is no process-wide body/path/fit cache. Source changed since import, or an
older dependency imported before the interface, fails with a restart requirement
rather than using stale Python code under a new key. Restarting then selects a
new content key; it does not overwrite an old result as equivalent.

## Environment and qualification

The qualified existing interpreter is
`/Volumes/2TB_SSD_Storage/MacOffload/Libraries/Applications/Blender.app/Contents/Resources/5.2/python/bin/python3.13`,
Python 3.13 with NumPy 2.3.4 and stdlib `unittest`. Running that executable directly
does **not** launch Blender. No new environment, Pillow, pytest, addon or install
is needed for arrays. Other Python/NumPy versions have distinct cache identities;
they are not automatically the same numerical baseline.

The module CLI exposes `--capabilities`, or explicit `--request`, `--body`,
`--body-sha256`, `--fit`, `--fit-sha256` and `--cache` inputs. It reports a JSON
receipt and stores only NumPy/JSON data. Unsupported requests return status 2.
The Python API is useful for callers that already have explicit resource paths;
use the CLI help as the argument reference, not the removed old environment-based
render/gallery commands.

Stdlib unittest discovery at `tools/character/pixel/tests` runs portable synthetic
contract/level tests. For the two real-body test definitions, explicitly set
`PIXEL_TEST_BODY` and `PIXEL_TEST_BODY_SHA256` to the retained input and declaration;
without them those tests report skips. `tests/retained-baseline.json` contains only
three original same-interpreter array hashes/requests, captured after extraction
and before changes. `PIXEL_TEST_BASELINE` can override that small manifest for a
separately reviewed qualification, never silently rebaseline a numerical change.

The task receipt and commands are in `QA-NOTES.md`. Outputs for this task are
scoped externally to `Scratch/ironroad/ch-pixel-authoring-request`, capped at
512 MiB; tiny synthetic test resources are removed by their owning tests.

## Holds retained

- The level-99 endpoint, likeness/face/linen verdicts and adoption of arm opening
  remain owner art decisions. Approved concepts are not approval of this render.
- Existing hand/foot growth and arm clearance are preserved, including
  `HAND_GROWTH_99=0.35` and `FOOT_GROWTH_99=0.12`. Equal baseline arrays do not prove
  fixed posed identity or settle those art decisions.
- This is two implemented poses, not six. No redraw, rig/export adoption,
  realistic #303 endpoint adoption, new mesh licensing decision or gallery.
- Static proof arrays do not demonstrate dynamic muscles in the app. Runtime
  level/kit plumbing, production appearance identity, export/rig/animation,
  widget/phone/Watch integration, performance and device qualification remain
  separate work. Welcome artwork and physical-device checks remain deferred.
