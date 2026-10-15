# Authoring request extraction qualification — 15 October 2026

Scope: `ch-pixel-authoring-request`, branch
`codex/pixel-authoring-request-20261015`, main-based start
`2cde190bf4ac8561f31ad27c804830f7e458a845`. Root owns roadmap publication,
integration, independent review and shipping. Original #288/#303 stay unchanged.
No player-visible change or release-note entry.

## Reproducible evidence

External run directory:
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/ch-pixel-authoring-request`.
Its stdlib `qualify.py` records every command, exit status and log path in
`qualification.json`; it sets the run's external TMPDIR, disables bytecode writes
and uses the existing external Python 3.13 / NumPy 2.3.4 directly. It never
launches Blender, installs an environment, copies the body or uses a device.

| Check | Evidence / acceptance |
|---|---|
| Extraction before edits | `extraction.json`: nine original Git blobs and SHA256s, exactly 104,187 bytes |
| TDD initial RED | `red.log`: 12 failures at absent request API, two explicit real-input skips |
| Boundary RED refinements | `red-unused-group.log`, `red-receipt.log`, `red-loaded-code.log`, `red-array-container.log`; retained failures distinguish fixture/schema assumptions from cache gaps |
| Final focused tests | `final-tests.log`: 32 passed, no skips; original 26 plus six NPY allocation-boundary regressions |
| Equivalent raw arrays | `tests/retained-baseline.json`: original all-1 standing, asymmetric standing/seated hashes and actual shapes; all three remain exact |
| Kit geometry | Real armed/unarmed scene comparison preserves the entire common vertex prefix; only appended existing barbell omitted; fixed linen retained |
| Resource/process invalidation | Same-path changed body/fit rejects old declarations, changes identity, and reconstructs body/anatomy/subdivision in independent contexts; stale imported code requires restart |
| Cache and receipts | Real miss/hit and damaged array/hash repair; false shape/dtype/nonobject receipt and NPZ disguised as NPY refused; code/environment/resource/request identities explicit |
| Numerical constants | `constant-parity.json`: all 86 inherited module-level assignments preserved, excluding removed machine/resource defaults; no geometry/pose/colour tuning |
| CLI | `cli-capabilities.log`, `cli-render.log`, `cli-cache-hit.log`, `cli-unsupported.log`; unsupported fire exits 2 without output directory |
| NPY preflight review fix | `red-npy-preflight.log`: four definitions/14 sentinel subcase failures before fix, no large allocation. `green-npy-preflight.log`: six pass including valid NPY 1.0/2.0 body/cache roundtrips. Header length, payload product/length, object dtype and cached shape/dtype rejected before patched `np.load` is called. |
| Repository gates | `final-art.log`, `final-brand.log`, `final-diff-check.log` |

The initial missing-resource test incorrectly hashed a deleted fixture before
calling the API; corrected to call the API with an explicit declaration. The
first real-resource run exposed an overstrict assumption that every mask must be
nonempty: the actual retained `genitals` mask has zero vertices. Schema now
requires nonempty body/eye/lip landmarks, keeps all ten typed masks, and tests the
retained empty mask explicitly. No model bytes or geometry changed to satisfy it.
The cache edge REDs found unsupported receipt/container types and stale-import
acceptance, subsequently covered by refusal/recompute tests. No numerical
baseline was regenerated after implementation.

Root's independent review identified that ZIP/file byte caps alone did not bound
NumPy allocation: a tiny NPY header could declare an enormous array before the
post-load schema check. The separate review-fix checkpoint preflights NPY 1.0/2.0
headers (4 KiB maximum), with length bounds before header-parser invocation,
non-object primitive dtype, positive 1D–3D shape, exact declared payload length
and 128 MiB NPZ expansion bounds. Cached arrays must match expected uint8 RGBA
shape before loading. The six safe fixtures use tiny synthetic data and patched
`np.load` sentinels; no real huge allocation was attempted. Existing original
26 tests and all three raw-array baselines remain in the full gate.

The input body is read in place and not distributed. Test fixtures are tiny,
synthetic and owned by temporary directories removed on exit. The source
provenance manifest retains the exact original bytes/hashes. Final scratch
measurement and the 512 MiB run limit are in `qualification.json`; use the
existing task receipt for cleanup review, not the age of another task's data.
No material internal output is required; macOS/Python execution itself may use
normal OS-managed temporary resources. Both disks were checked at start and end.

## Explicit limits

This utility's two supported source poses and raw-array tests do not establish
art approval, unchanged posed anatomy/identity, dynamic app muscles or six-pose
runtime support. Existing hand/foot scaling and arm-opening behaviour are kept,
not endorsed by tests. Face/likeness, linen, the exact level-99 endpoint and
future realistic rig/export/art adoption retain their owner verdicts. No
production/runtime source, artwork, concept manifest, licence decision, native
build, simulator, physical-device check or welcome artwork changed. Swift/native
suites are not applicable to this tools-only closure. Original character PRs and
full-build/runtime/device gates remain open.
