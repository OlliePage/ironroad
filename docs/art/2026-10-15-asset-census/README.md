# Asset census — 15 October 2026

This is a source census and factual production-plan refresh, not an artwork
commission, app release or installed-device report. It supersedes the active
proposal in PR #152 while preserving its dated evidence unchanged.

The immutable source snapshot is
`2fbe8f64422e879305f386a1af7fb49f4554fc67`; the original baseline media snapshot
was `b43ab578f834b75e69c03f1bdabaef19b256dd81`, recorded by PR #152 head
`244250e0eb31e10862acdc63a2d83de0f6aec8d6`. Master advances independently.

| Measure | Original dated baseline | Current pinned source |
|---|---:|---:|
| Original seven-extension media scope: paths | 714 | 2,281 |
| Original scope: stored path bytes | 485,983,567 | 1,263,099,560 |
| Original scope: distinct media SHA-256 values | 658 | 1,894 |
| Expanded current media scope: paths / unique hashes | Not recounted | 2,430 / 2,043 |
| Expanded current scope: stored path bytes | Not recounted | 1,308,231,895 |
| Native catalogue entries / unique names | 67 / 63 | 392 / 382 |
| Registered items | 45 | 65 |
| Registered items resolving to native names | 6 | 27 |
| Items without a resolved native name | 39 | 38 |
| Exercise asset names | 13-picture proposal | 279 across 317 opaque IDs |
| Static species identities | 18 | 18 |

The 38 missing item-name resolutions are a finite source gap, not an order
for 38 new pictures. Current stable item IDs, consumer exposure, existing
approved reuse and separate gameplay decisions still govern any next work.
Fortified Whey/Creatine Shakes intentionally reuse their corresponding shake
images. Shared pictures are not counted as missing identities merely because
they are reused. Every current exercise mapping resolves to a native set;
317 is a mapping count, not an observed player exercise-library total.

Media totals include candidate images, screenshots, derivative scales, old
exports and preserved historical/rejected lineage. They are not counts of
finished game assets. Native presence and `app/project.yml` source declarations
do not establish compilation, current Release exposure or device appearance.
The original extension list omitted JPG, USDZ and PDF. The expanded current
scope adds 145 JPG captures, three USDZ files and one PDF (45,132,335 bytes).
`census.json` defines both scopes; the old baseline is not silently rewritten.

## Data and reproducibility

- [Count definitions and pinned source](census.json)
- [Tracked media, PNG IHDR dimensions and SHA-256](media.csv)
- [Native paths, filenames and declared target scopes](native.csv)
- [Actual bundled catalogue and image resolution](items.csv)
- [Opaque exercise-ID mapping](exercises.csv)
- [487 verified source/derivative/preservation hash rows](hash-evidence.csv)
- [Exact original baseline path/hash mapping](baseline-provenance.json)
- [Verification, storage and remaining holds](verification.md)
- [Current bounded production ordering](../../superpowers/plans/2026-10-15-game-asset-production-refresh.md)

The stdlib [query](../../../tools/art/asset_census.py) reads immutable Git blobs.
Its `--check` mode recomputes saved pinned outputs without writes; omitted
source/date arguments reuse the values saved in `census.json`. The date is
fixed input, not the wall clock. Existing manual documentation is outside the
generated-output set; extra or mismatched generated rows fail the check.

Root explicitly authorised only `game/content/ironroad-content.sqlite` at that
source commit as the catalogue database input. Its 1,081,344 bytes were
deserialised into an isolated in-memory connection, with `query_only=ON`,
`trusted_schema=OFF` and an authoriser restricting SELECT to the static item
table/schema. The blob SHA-256 is
`0b12deaf27749e11439f90c2f578412bbc8855fc1f05074c2b8a8651d453e443`.
No production/account database, credentials, API, migration or persistent
diagnostic database copy was used. The tracked input bytes remain unchanged.

## Settled selections and source holds

The five routine reward identities already have selected artwork: fragments
AD-040 and potions AD-041. Their five selected-candidate/master matches and
15 native derivative hashes match current source. PR #398 preserves candidate
lineage; it does not reopen selection. The original #153 is closed.

The query also verifies six equipment-pilot sources and the 48 selected
Armoury sources. Current native files match 18 equipment, 24 Armoury and
15 reward derivative pins. The Armoury exports and old null mapping fields
do not prove all 48 assets are registered or bundled. The actual catalogue
and current native lookup are recorded independently in `items.csv`.

AD-036's 198 reviewed lift exports all match their native hashes and current
resolver names. That is provisional appearance acceptance of known flaws,
not a retrospective anatomy pass. The other 81 mapped image names have
native presence, with approval not joined by that specific manifest; this
census does not reject or reapprove them.

PR #401's 57-file rounded-v4 source preservation remains source-shape evidence,
not a production body freeze. PR #403 preserves 93 source blobs with QA HOLD:
24 original lift candidates and a separate unapproved correction. Neither
preservation fills a runtime-art gap or relaxes the original review gates.
Their files are referenced and hashed, not copied into this census again.

## Retired baseline and protected dirty worktree

Ten exact original documents/data files, 220,934 bytes, are retained under
`baseline/`. The original overview and production proposal are inactive
`.historical.txt` records; withdrawn assumptions and old task lists are not
current instructions. Their embedded links remain historical text. The CSVs
and JSON retain their old date and exact bytes; use the current files above
for present source facts.

The historical `asset-inventory-plan` worktree remains dirty and protected:
staged document deletions, untracked replacements and staged/unstaged graph
changes belong to its existing owner. This refresh neither reads those dirty
contents nor resets, cleans, migrates or edits that worktree. Root owns its
later reconciliation and any eventual closure of obsolete PR #152.
