# Held lift source preservation — QA HOLD

Node `ch-held-lift-source-preservation`; branch
`codex/held-lift-sources-20261015`; owner: Codex source-preservation implementer.
Root owns final review, graph publication, PR and integration.

The [current QA HOLD gallery](../../design/concepts/records/exercises/held-candidates-2026-10-15/index.html)
preserves 24 original candidates plus one separate, unapproved Clean/Jerk
correction. It is source preservation, not a passing art review. AD-036 excludes
batches 26–28. Original PRs #218, #219 and #220 stay open for anatomy/grip/contact
review and owner acceptance; root may later record source adoption in their
bodies without marking the art complete.

## Exact source scope

| Lineage | Pinned head | Files | Bytes |
|---|---|---:|---:|
| #218 / batch 27 | `1b7aa86e1a93b8391fc9726b149decccdda59ee9` | 36 | 6,330,672 |
| #219 / batch 26 | `e0bf156de7ebec28e9f1cf59cbe18ce04bb013e3` | 35 | 6,460,123 |
| #220 / batch 28 | `082503816404f52b03f2b958680b4cbe0731da77` | 17 | 5,952,648 |
| Separate #218 correction | `9aecafda7b0afd1e9fcf471f140810fc918eceef` | 5 | 1,482,335 |
| Total unique source blobs | | 93 | 20,225,778 |

The [manifest](../../design/concepts/records/exercises/held-candidates-2026-10-15/preservation.json)
maps exact original paths to preserved paths, bytes, SHA-256 and Git blobs.
Image/prompt bytes and historical records are unchanged. Historical Markdown
and HTML is retained with `.historical.txt` suffixes: withdrawn optimistic
self-checks remain inactive archival text. The new current gallery and guide
display QA HOLD throughout. Old embedded links remain historical text rather
than current navigation or qualification.

The correction's parent is exactly published #218 head. Its original, icon,
prompt, review sheet and historical Markdown are separate from original
lineage. Its unchanged reduction/sheet prompt sidecars map to byte-identical
original archive files through two manifest-verified relative symlinks. These
provide adjacent names required by the art provenance gate without changing
prompt bytes or adding source copies. Removing lower-leg red does not approve grip/anatomy;
the correction has no owner selection and never overwrites the original.

## Remaining art review

- Batch 26: wrist curl/extension grip and support; calf extension/press/seated
  raise highlighting, heel clearance and machine contact; other three unqualified.
- Batch 27: Clean needs a supported-front-rack redraw; Clean/Jerk, Clean/Press,
  Clean Pull and Deadlift High Pull retain unresolved grip/wrist/phase holds.
  Hidden thumbs alone are not proven malformed grips. Burpee variants also
  await consolidated review and owner acceptance.
- Batch 28: Front Lever Hold arm origin/highlighting, Hang Clean front-rack
  support and Hang Snatch overhead lockout retain historical failures. Other
  five candidates remain unqualified.

These are historical findings carried forward, not new inspection verdicts.
No redraw, image generation, cleaning, runtime/catalogue/approved-manifest
adoption, native/device/full-suite work or release operation was performed.
No player-visible behaviour changes, so no release-note line is added.

The three named historical batch scratch paths remain absent. Raw generator,
rejected-attempt and source-removal receipts cannot be freshly verified there.
Batch 26's committed manifest carries selected historical receipt snapshots;
its `source_removed` flags do not become new verification. Batch 28 Hevy IDs
are unspecified where its preserved report supplies none. No new catalogue
mapping or generator receipt is inferred.

## Integrity checks

The package's stdlib-only `verify.py` checks all 93 preserved blobs/sizes/hashes,
all 16 batch-26 committed original/icon pins, exact separate correction lineage,
inherited sidecars, icon IHDR dimensions and current gallery status/links.
Its optional Git check compares exact source bytes/blob IDs and the correction
parent against available historical Git objects. It never executes generator
or cleaner code. Format/hash checks do not establish anatomy, fresh hard-alpha
decoding, owner acceptance or app behaviour.

Fresh verification results before the implementation checkpoint:

- 93/93 historical Git bytes/blob IDs match; all 93 payload hashes are unique.
- All 16 batch-26 original/icon pins, 17 existing 64px RGBA icon IHDRs, exact
  correction parent and both inherited sidecars match. Two archive-local
  symlinks resolve only to the preserved exact sidecars.
- All 25 current cards say QA HOLD; all 99 current local links resolve.
  New documents remain below the 256 KiB budget.
- Art validator passes; raw staged `git diff --check` passes. No historical
  whitespace exception or attribute change was needed. Changed paths are only
  this source package and receipt, with no graph/runtime/catalogue/approval edits.
- Full `scripts/check_brand.py` reports one existing baseline finding in
  `design/authoring/2026-09-09-rounded-muscles-v4/validation/legacy-body-gates.xml`,
  SHA-256 `68e39e75cce9cb416623b25731ecc03a9e284ebb23d8d1b2f732f076c3834de5`.
  The root session owns its separate exact-file hygiene fix. This slice changes
  neither that file nor brand policy. The current policy regex finds no retired
  brand in all 100 newly added package/receipt files and links. Full brand
  qualification remains due after root integrates the separate baseline fix.

## Storage receipt

The assigned external worktree is
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/ch-held-lift-source-preservation`.
Before writing, the mounted writable SSD UUID was
`74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`, with approximately 923 GiB external
and 31 GiB internal free. The exact named source-copy budget is 20,225,778 bytes,
below the authorised 32 MiB ceiling; new documents have a 256 KiB ceiling.
Source reads came only from the named Git objects. No media diagnostic copy,
render, environment, dependency cache or internal bulk data was created.
After copying, the package occupied about 20,096 KiB and the two disks retained
approximately 922 GiB external and 46 GiB internal free. Other sessions write
concurrently; volume-wide deltas are not attributed to this external-only copy.

The package and manifest are durable unique source/lineage material. Retain them
and this receipt; root owns eventual worktree teardown after integration under
the repository's normal protection checks. No generation receipt or rejected
attempts outside the named source set were copied.

## Integrated qualification

After merged PR #402 was normally integrated at `8d544bc9708d3a610f376871aac77d6ddf640cc5`, the full branding scanner and art validator passed. Root independently reran all 93 historical Git byte/blob comparisons, lineage and gallery checks, and the raw diff check. The original archive bytes and QA HOLD boundaries remain unchanged. Independent preservation review approved this scope; no visual approval or runtime adoption follows.
