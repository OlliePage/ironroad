# Equipment pilot: native integration evidence

Date: 24 September 2026. Roadmap: `it-equipment-pilot-assets`.
Decision: AD-033. Branch: `Codex/equipment-pilot-assets`.
Base: `affcab0f`. Status: implementation built; native visual qualification pending.

## Delivered

The six simplified images approved by Ollie are preserved byte-for-byte in
[`equipment-pilot-v2`](../../items/approved/equipment-pilot-v2/README.md), with
their generation prompts, approval record and SHA-256 provenance. The axe,
hood, cuirass, boots, shield and amulet each have transparent sRGB native
renditions at 256, 512 and 768 pixels. Visible content uses a consistent 76%
of the limiting axis, leaving a 12% safe area. The source illustrations were
not redrawn or altered.

`ItemArtwork` provides one image resolver and renderer for the phone Bag and
the isolated DEBUG previews on both platforms. Existing Roadwarden boots,
lamps and Barbell aliases are retained; missing assets keep a visible fallback.
Bag quantities and ownership come from the existing stack. The proof route
does not create owned items, award loot or register for push notifications.

The axe, hood and cuirass already have ItemCatalog definitions. The other
three names are artwork identifiers only. This change does not add their
stats, loot eligibility or equipment slots. Watch's production equipment
model remains separate from this six-item art preview.

## Verification

| Check | Result |
|---|---|
| Approved source hashes and dimensions | PASS: six original 1254 × 1254 RGBA images |
| Deterministic export `--check` | PASS: all 18 files and generated receipts match |
| Export alpha, safe area and dimensions | PASS: transparent borders and recorded bounds independently decoded |
| `python3 tools/art/validate_art.py` | PASS: all rows |
| `tools/art/tests/test_validate_art.py` | PASS: 42 tests |
| XcodeGen project regeneration | PASS |
| iOS Simulator Debug build, including embedded Watch app | PASS |
| Native test targets: `build-for-testing` | PASS; this compiles tests, it does not execute them |
| Release build, including embedded Watch app | PASS |
| Compiled asset catalogs | PASS: all six names present in both apps' Assets.car |
| Independent code review | No actionable findings; see review scope below |
| Native tests, screenshots and smallest-size critique | PENDING: simulator storage authorization |
| Physical iPhone / Watch and accessibility acceptance | Not performed |

The independent reviewer inspected source preservation, all 18 PNG hashes,
dimensions, alpha ranges and transparent borders, native lookup and fallback,
DEBUG-only routing, Watch delegate guards, fixture reads, release references,
and the absence of ownership or reward changes. It found no actionable code
defects. This review is not the independent visual critique required by
art-pipeline-contract §2.5.

## Native qualification hold

The supported external Simulator device set failed during device creation:
CoreSimulatorService could not copy its sample content into the SSD device
directory (NSCocoaErrorDomain 513; NSPOSIXErrorDomain 1, Operation not
permitted). No internal Simulator fallback was used.

Ollie has been asked for a bounded exception allowing the existing internal
iPhone and Watch simulators to use up to 4 GB of temporary app data. Until
that choice arrives, native execution and visual qualification remain open.
The roadmap node stays active and this PR must not be treated as shippable
art or completed device acceptance.

The next authorized native check should launch the Debug build with
`--ironroad-equipment-art-proof`, optionally selecting each asset with
`--ironroad-equipment-art-item <asset_id>`. Capture all six on each platform
using the actual shared renderer: phone 240/32/48/64 pt, Watch 76/25/31 pt.
Check the smallest Watch display as well as the available larger one, plus
large text and accessibility. Give only the screenshots and the fixed icon
rubric to an independent critic. Record the mean and lowest score; the art
gate requires a mean of at least 8 and no attribute below 6.

Native proof screenshots must be captured before advancing to catalogue
stats and drops. The approved concept gallery remains available at
[the mobile review site](https://ironroad-equipment-concepts.olliepage.chatgpt.site/);
it is concept evidence, not native execution evidence.

## Storage and continuation

This Mac mini mounts the approved SSD at `/Volumes/2TB_SSD_Storage`, with UUID
`74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`. The old space-separated mount path is
absent. The worktree, source archive, builds, package downloads, Swift and
Clang caches, temporary files and test outputs all use this verified volume.

The run's detailed paths, measured sizes, retention and hold are in
[`storage-receipt.json`](storage-receipt.json). Rebuildable caches are excluded
from Time Machine; source files and unique work are not excluded. Native
build logs and the small Git hook repair receipt are retained in the run's
external scratch directory. The hook repair only corrected the renamed
volume component in an existing symlink, preserving its implementation.

The active claim was published to master in `c83bb68e`, and the roadmap
Pages mirror was verified by its publisher. The Claude Artifact tool was
unavailable, so that separate live artifact preview was not updated.

No runtime screenshot, physical-device result, notification animation or
drop-table behavior is implied by the build results above.
