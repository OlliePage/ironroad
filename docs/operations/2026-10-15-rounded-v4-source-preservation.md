# Rounded-v4 source preservation — 15 October 2026

Node `ch-rounded-v4-source-preservation`; branch
`codex/rounded-v4-preservation-20261015`; owner: Codex source-preservation
implementer, with the root session owning final review and integration.

PR #52's accepted lower-muscle source was missing from current master. This
change preserves its exact source and evidence rather than importing that
historical PR's body/runtime implementation. The source head is
`ccfd98755eea4a211495464e15c1f857dc77f983`; the accepted checkpoint recorded by
the original approval is `a213556c56c9b5fbb6239d387833d16cdef2e534`.

## Preserved material

- All 33 files in
  `design/authoring/2026-09-09-rounded-muscles-v4/`, unchanged: accepted source,
  reviewed comparisons, approval, geometry/test receipts and rejected-early
  lineage. The package totals 26,918,747 bytes.
- Twenty-four exact historical dependencies under
  `design/authoring/2026-09-09-rounded-muscles-v4-provenance/source-tree/`:
  author/renderer module closure, registry snapshot, predecessor v2/v3 GLBs
  and exact `study.json` input records (11,997 and 17,468 bytes),
  original character/map visual inputs and historical contract/visual records.
  These archival paths are not current tools, registries or visual authority.
- A visibly archival v3-gallery navigation notice resolves the unchanged
  package's historical link. It points to the pinned source commit's gallery;
  no v3 comparison images or new acceptance are implied.

The [manifest](../../design/authoring/2026-09-09-rounded-muscles-v4-provenance/preservation.json)
records every original/destination path, byte count, Git blob and SHA-256.
The [archive guide](../../design/authoring/2026-09-09-rounded-muscles-v4-provenance/README.md)
explains historical path assumptions and reproduction limits. These are
durable unique sources, not a temporary diagnostic copy.

## Acceptance boundary

The [original approval](../../design/authoring/2026-09-09-rounded-muscles-v4/approval.md)
accepts rounded lower-muscle source shape: prominent quad/hamstring/glute
growth, unchanged calves, fixed stature and skeleton. The GLB has 26 joints,
five legacy targets and four lower-muscle artist targets. Those source
controls are not versioned production channels. Historical capture-time
`art_approved: false` receipts and later scoped acceptance both remain intact.

Character contract §§13.25–13.28 now carry this limited requirement and
acceptance forward. Historical source-decision AD labels do not overwrite
the current art decision log's namespace. Current visual authority, runtime
registries/golden vectors, schemas, executable tools, application source code, built
assets and app references are unchanged. No legacy numerical gate is weakened.

Full production channel/identity migration, mixed growth/definition/poses,
garment fit, materials, motion, game-camera presentation and body freeze
remain open. No new artwork, render, geometry run, full application suite,
native build, simulator/device qualification, deployment or TestFlight
operation was performed. Original test counts remain historical scoped
evidence. This change does not complete the old runtime PR or production
`ch-muscle-growth`; root may close #52 only after verifying merged preservation.

## Verification

The stdlib-only `verify.py` beside the manifest checks all preserved sizes and
SHA-256 values, all 15 inherited v4 author inputs, the seven original approval
pins, exact 33-file package scope,
26-joint/nine-target source structure and local package/archive document links.
An independent Git comparison checks copied bytes against all 57 original
blobs at the source head. Art validation and diff hygiene are also required
before the implementation checkpoint. Fresh verification passed:

- All 57 copied files equal their exact historical Git blobs; 37,603,432 bytes.
- All seven original approval pins, the 26-joint/nine-target source structure,
  exact 33-file package scope and 31 package/archive local links match.
- `python3 tools/art/validate_art.py`: `art pipeline: all rows pass`.
- Changed-path scope contains only this preserved design material, contract,
  handovers and receipt; no current runtime/tool/asset/approval manifest changes.
- Raw staged `git diff --check` passes. Exactly two immutable historical logs,
  `rejected-early/qa/pytest.log` and `validation/geometry-pytest.log` inside the
  v4 package, have exact-path `binary` classification in `.gitattributes`.
  Their existing extra EOF blank lines are hash-pinned evidence, not newly
  edited source. The classification preserves original bytes, disables text
  conversion/diff for only those two artefacts, and leaves new docs/source
  under ordinary text/whitespace checks. No global check is changed.

These checks establish source integrity, not a visual or runtime pass. No
dependency environment or full application/native test suite was needed.

Independent review identified that both predecessor study records are actively
read by the inherited author `input_hashes`, not optional receipt metadata.
The narrow follow-up adds exactly those two historical blobs (29,465 bytes)
to the archive and path manifest, retaining the prior 55 copied files unchanged.
All 15 declared inherited author inputs are now preserved and hash-checked.
This closes source-input preservation; Blender/environment and runtime
reproduction remain unqualified.

## Storage and retention

The destination is the assigned external worktree
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/ch-rounded-v4-source-preservation`.
Before writes, the mounted writable SSD UUID was
`74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`, with approximately 862 GiB external
and 45 GiB internal free. The authorised source-copy budget was 40 MiB;
the 57 copied files measure 37,603,432 bytes. No environment, dependency cache,
render output, temporary source copy or internal bulk output was created.
After the follow-up, allocated package/archive directories measured 26,356 KiB and
10,524 KiB; both disks still had approximately 934 GiB external and 46 GiB
internal free. Other sessions changed disk usage concurrently; those volume
deltas are not attributed to this 36 MiB preservation.
The manifest records owner, creation time, purpose, acceptance and retention.
Retain these unique source files; root owns eventual worktree teardown after
integration, using the repository's normal resource protections.

## Final integration review

Fresh-context independent review approved `baaf2254`, independently checked all 57 original blobs and actual inherited 15 author inputs, and confirmed the verifier rejects a changed predecessor record. Root normally integrated main at `b085a5db`; preserved material, contract and handover bytes did not change. Source verification, art validation and raw branch diff checks passed again. This is source preservation only; environment, visuals and runtime remain unqualified.
