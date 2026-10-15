# Traveller historical input integrity preflight — 15 October 2026

The [standalone checker](../../tools/character/traveller_source_preflight.py)
verifies the complete pinned static input closure of the historical PR #303
checkpoint, plus its recorded reference lineage and retained v5 model. It
reads existing files in place. It never imports the historical code, launches
Blender, creates outputs, copies media, installs dependencies or changes a
profile. There is no rebuild mode.

This is an input-integrity tool. A pass establishes the declared bytes and
roles, not visual acceptance, a self-contained model, a reproducible Blender
environment, successful reconstruction or runtime readiness. The original
branch/model remain separate. Current main visual authority and AD numbering
are unchanged; historical palette comments are not current approval.

## Inputs and immutable pins

The [manifest](../../tools/character/traveller-source-inputs-ffad7a3.json)
is pinned by SHA-256
`d9177394479da70d82ed897b7c469380994d41416c13a2bf18756833dc7d7c0d`
inside the checker. It contains exactly **69 inputs / 66,672,011 bytes**.
Changing any expected hash, path, role or record requires a reviewed source
change, including the manifest checksum. The tool never regenerates expected
pins from caller files and offers no manifest override flag.

All Git pins come from immutable commit
`ffad7a3739e00bc26df1da646849833d5be79f6c`. Each of the 53 Git input entries
records its original path, Git blob identity, size and SHA-256. Ten code pins
also appear in the original `build-source-hashes.json`; the other 26 code
pins complete the static import closure from exact Git blobs. They are not
presented as hashes recorded by the original Blender run.

| Role | Count | Meaning |
|---|---:|---|
| Legacy code | 36 | 28 studio and eight pixel Python sources, hashed as text |
| Rebuild data | 7 | Source body, base, sculpt, diffuse, conditional fit, palette and comparison image |
| Provenance record | 10 | Exact historical contracts, source locations, receipts and licence records |
| Projection reference | 4 | R01–R04 consumed by the historical default rebuild/review |
| Retained reference | 5 | Other recorded reference lineage, not default rebuild inputs |
| Rejected reference | 6 | Rejected lineage, preservation only |
| Retained checkpoint | 1 | Durable v5 `.blend`, integrity only |

The 43 code/data inputs total 10,166,999 bytes; the ten records total
20,646 bytes. All 15 external reference entries total 27,806,245 bytes.
The retained v5 is 28,678,121 bytes, SHA-256
`c2de3739b6924a07c1dcbc1068ac094a2fa309df6ddb0f095c9d761ca34e5589`.
External pins come from the exact historical `design-contract.json` and
`source-location.json`, independently checked against those Git records.

Two otherwise easy omissions are the palette
`design/concepts/character/2026-10-04-pixel-traveller/51-ladder-v3.png` and
the review comparison
`design/reviews/2026-10-04-traveller-studio/renders/level-01-standing-front.png`.
The conditionally loaded `tools/character/pixel/fit99.json` is required
present: its absence would silently change historical behaviour.

R06/R09 remain recorded design references, and rejected iterations retain
their rejected role. R10–R12 images were absent and are not invented. The
retained v5 file is **not read by the historical rebuild**: that code creates
a new blend from the NPZ base. Older v1–v4 model links remain historical
lineage outside this specifically v5 scope.

## Interface and failure behaviour

Use Python 3.9 or newer with the script above. The default mode and explicit
`--check-inputs` are identical. All three paths must be supplied explicitly;
the manifest's historical locations are provenance, never implicit defaults.

| Argument | Required value |
|---|---|
| `--source-root` | Absolute existing root with the exact historical relative layout |
| `--references` | Absolute existing directory containing all 15 recorded references |
| `--blend` | Absolute existing retained v5 file |

Inputs may be a verified historical worktree or an equivalent exported tree.
The checker uses content pins rather than trusting a branch name or Git
status, and does not require Git or invoke subprocesses. Paths containing
spaces are supported. Missing files, byte/hash drift, invalid roles, duplicate
identities, unsafe relative paths and symlinks escaping a declared root fail
nonzero. Each file is read in bounded chunks, checked against both size and
SHA-256, and checked for identity/metadata changes during its read.

Success prints role counts and the remaining qualification limits to stdout.
Failure prints the affected declared role/path and returns 1; invalid CLI
arguments return 2. No report file, output directory or bytecode is created by
the checker. Rejected references and retained v5 are required for this
declared preservation scope even though they are not default rebuild inputs.

These are per-file integrity checks, not an atomic snapshot of a concurrently
edited tree. Freeze inputs with their owner when interpreting the result.
Unlisted files, ignored `__pycache__`, import shadowing, installed libraries,
Blender, fonts and profile/add-on/configuration bytes are unqualified. A pass
cannot authorize later execution. Any future guarded launch needs its own
reviewed environment, cache/import isolation, source freeze/recheck, safe SSD
output/profile/temp/capacity checks and retained `--disable-autoexec` policy.
The direct legacy launcher remains historical and is not made safe by this
new check-only entry point.

## Source verification receipt

Owner: Codex child `ch-traveller-source-preflight`, on
`codex/traveller-source-preflight-20261015`, claimed from main-based
`f4ed47a78eb62f580898d40320bc470f63959b0c`. Purpose: inspect input integrity
without importing the old studio stack. No model/art approval is recorded.

Focused [stdlib tests](../../tools/character/tests/test_traveller_source_preflight.py):
17 passed on Python 3.14.5, following a failing feature test run and failing
path-boundary regressions before implementation/fix. They cover valid paths
with spaces, byte/size drift, missing conditional/rejected/retained inputs,
directory substitution, symlink escape, traversal/NUL paths, role/root errors,
rejected relabelling, duplicate identities, corrupt pins, immutable manifest
replacement, default/explicit modes, nonzero failure and refusal of a rebuild
flag. Valid-file checks also assert no new filesystem entries or mkdir calls;
the source fixture would throw if imported.

For this run, fixtures used the explicitly configured external directory
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/ch-traveller-source-preflight`
via `IRONROAD_PREFLIGHT_TEST_SCRATCH`. Peak fixture payload stayed below
32 KiB; only tiny synthetic files were created. TemporaryDirectory removed
each owned fixture; the directory was verified empty afterward. No real
source/model/reference diagnostic copy or environment was created.

Both default mode and explicit `--check-inputs` passed against the existing
historical source root, reference root and v5 path recorded in the manifest:
69/69 files, 66,672,011 bytes, with the role counts above. Independent checks
also matched all 53 Git blob IDs/sizes/hashes, all 16 external record pins and
the exact 36-module recursively parsed static import closure. A before/after
comparison of all 69 inputs' device/inode/size/mtime/ctime was unchanged.
The original worktree remained clean at the pinned commit.

Relevant source gates: art validator passed; brand checker passed; local
receipt links and raw staged `git diff --check` passed. No Swift/native/full
suite, renderer, device, runtime or deployment qualification was attempted.
Only four new text files are in this slice, below the 128 KiB budget; source,
model and media copy budget used: **0 bytes**. No release note is needed for
this tooling-only change.

Storage preflight: SSD UUID
`74D12A56-7E2E-3D69-8DC7-16D8FA0AA851` matched and was writable; free space
before writes was 933,163,094,016 bytes externally and 37,286,809,600 bytes
internally. No new internal environment, cache or build output was requested.
This committed receipt is the durable evidence; retain external small reports
for at least 90 days. Parent owns graph/publication, final review, push, PR
and merge. Branch integration remains distinct from all qualification holds.
