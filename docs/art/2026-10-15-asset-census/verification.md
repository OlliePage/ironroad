# Census verification and ownership receipt

Node `ch-asset-census-refresh`; branch `codex/asset-census-refresh-20261015`.
Owner: Codex census implementer; root owns final review, graph publication,
PR/integration and eventual reconciliation of the protected historical worktree.

## Exact sources and permission boundary

Current input commit: `2fbe8f64422e879305f386a1af7fb49f4554fc67`.
Historical PR #152 input commit: `244250e0eb31e10862acdc63a2d83de0f6aec8d6`.
The original census identifies its earlier media baseline as
`b43ab578f834b75e69c03f1bdabaef19b256dd81`; these are distinct roles.

Root explicitly authorised one read-only database input: the tracked bundled
`game/content/ironroad-content.sqlite` at the exact current input commit. Its blob
ID, 1,081,344-byte size and SHA-256 are recorded in `census.json`. The query
deserialises those bytes into `:memory:`, enables `query_only=ON` and disables
`trusted_schema`; its authoriser permits only SELECT/static item-schema reads.
No live/account database, API, credentials, network, migration, source-file
write or diagnostic database copy is involved. The input hash is unchanged.

All media hashes are streamed directly from immutable Git objects in at most
1 MiB chunks. Only hash/size/dimension metadata is cached in memory. No artwork
is copied into this census. Existing #398/#401/#403 files remain in their
owning source packages, referenced through exact hash evidence.

## Focused query evidence

- Initial RED: seven tests failed because the census query API did not exist.
  Initial GREEN: all seven focused stdlib tests passed.
- The additional current-media scope test then failed while the old format
  filter lacked classification for JPG/USDZ/PDF. After the explicit expansion,
  all eight tests passed. The original seven-extension comparison remains
  separately recorded; no historical count or source byte was rewritten.
- The tests exercise opaque UUID/alphanumeric exercise IDs and duplicate-key
  rejection; repeated catalogue names and missing-file rejection; real
  in-memory static SQLite reads with byte preservation; deliberate item-image
  reuse/overrides; hash mismatch rejection; held/native/selected distinctions;
  stable CSV order and changed-output detection.
- `asset_census.py --check` recomputes all 17 generated files from saved fixed
  source/date inputs. It detects missing, extra or changed generated output
  without writes. Manual current documentation is outside that generated set.

The actual pinned source query finds 65 items, 27 native-name resolutions and
38 missing resolutions, with fortified consumables reusing existing shake
art. All 392 native entries resolve their declared files and source target
scopes. All 317 opaque exercise IDs resolve to 279 native names.

487 exact hash-evidence rows cover 59 selected reward/equipment/Armoury source
pins; 57 native derivative pins; 198 provisionally accepted AD-036 lift icons;
five selected reward-candidate duplicates; 57 preserved character records;
93 QA HOLD source records; and 18 approved visual reference files.

These are mechanical/source checks. AD-036's known visual flaws, the held lift
review queue, source-shape versus production-body acceptance and native/device
qualification remain separate. Unjoined provenance is not an art commission.

## Historical preservation and current proposal

All ten original baseline files are preserved exactly (220,934 bytes), with
original path/Git blob/SHA-256 mapping in `baseline-provenance.json`. The old
overview and programme are `.historical.txt` evidence; their old links/tasks
are inactive. The current proposal supplies factual ordering only and adds
no new looks, content, balance choices or UI variants.

The historical external `asset-inventory-plan` worktree is held by its existing
owner. Status-only checks retain its staged document deletions, untracked
replacement documents and staged/unstaged graph changes. Dirty contents were
not opened or copied; no reset, cleanup, branch change or migration was run.

## Storage and verification boundary

Before writes the assigned worktree was clean on the expected branch with
active child claim. The mounted writable SSD UUID was
`74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`; approximately 916 GiB external and
44 GiB internal were free. The ten source-document copies are 220,934 bytes;
all new documents/query/tests/generated rows together remain below 2 MiB.
No new environment, package/compiler cache, media output, source-state backup
or internal bulk data was created. Retain unique census/baseline evidence;
root owns protected teardown after accepted integration.

Relevant gates are the focused stdlib tests, exact generated-output check,
baseline/link/budget/boundary checks, current art validator, brand check and
raw staged diff hygiene. Swift, native/device and full application suites are
outside this source/docs checkpoint. Physical devices remain deferred. Root
must independently review this exact branch before shipping it or closing #152.

Final fresh gate results:

- Eight focused tests pass. The exact generated check matches all 17 files /
  952,582 bytes; before/after hashes prove all 19 existing dataset/manual files
  were unchanged by `--check`.
- All ten baseline source pins match; all 11 current document links resolve.
  The active proposal contains no prohibited variant tasks. The original
  historical worktree retains its 15 status entries without content inspection.
- Art validation passes. Brand check passes for 6,551 maintained files using
  the existing policy; no new exemption or historical-byte rewrite was needed.
- Raw staged diff hygiene and the 22-path source/docs/test boundary pass.
  No graph, media, native/gameplay, bundled catalogue or approval file changes.
- Complete deliverable remains below 2 MiB, including the preserved 220,934
  baseline bytes. After generation the census directory occupied about 980 KiB;
  approximately 912 GiB external and 40 GiB internal remained free. Concurrent
  jobs account for other volume changes; this task created no internal bulk.
