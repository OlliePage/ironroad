# Equipment pilot: native integration evidence

Date: 24 September 2026. Roadmap: `it-equipment-pilot-assets`.
Decision: AD-033. Branch: `Codex/equipment-pilot-assets`.
Base: `affcab0f`. Captured app: `1f73d082`.
Status: five original items and the selected compact amulet pass native icon review.
The compact variant is selected under Ollie’s instruction to proceed without further approval pauses.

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
| Focused native XCTest execution | PASS: artwork resolver and conflicting-flags isolation, 2 tests / 0 failures |
| Native screenshots | PASS: 22 unmodified captures, including all six items and the compact amulet candidate |
| Independent smallest-size critique | Five originals pass; original amulet fails; compact candidate passes at 8.17 |
| iPhone largest accessibility text | Captured: wrapping and labels remain readable in the preview |
| Physical iPhone / Watch and accessibility acceptance | Not performed |

The independent reviewer inspected source preservation, all 18 PNG hashes,
dimensions, alpha ranges and transparent borders, native lookup and fallback,
DEBUG-only routing, Watch delegate guards, fixture reads, release references,
and the absence of ownership or reward changes. It found no actionable code
defects. This review is not the independent visual critique required by
art-pipeline-contract §2.5.

## Native qualification result

The supported external Simulator device set failed during device creation:
CoreSimulatorService could not copy its sample content into the SSD device
directory (NSCocoaErrorDomain 513; NSPOSIXErrorDomain 1, Operation not
permitted). Ollie subsequently approved the bounded 4 GiB internal Simulator
exception with “approved, proceed”. Both existing devices were used and then
shut down; the exact measurements are in the storage receipt.

The [capture manifest](native/capture-manifest.json) records all 22 PNGs with
dimensions and hashes. Captures use the real shared renderer on iPhone 17 Pro
(iOS 26.5, 1206 × 2622) and Watch Series 11 46 mm (watchOS 26.5, 416 × 496).
The small Watch views are full native screenshots after scrolling, not crops.
Two early screenshots captured launch screens; both were replaced and
independently reinspected before the final critique. No artwork pixels were
edited in these screenshots.

The [independent critique](native/critique.md) scores all six fixed icon
attributes for every item. The axe scores 8.00; hood, cuirass and boots 8.17;
shield 8.50. These five meet the mean ≥ 8 / lowest ≥ 6 artwork gate. The road
amulet scores 7.50 with detail floor 5: its large cord loop leaves too little
space for the pendant and winding-road mark at 25 and 31 pt. The refinement below uses a larger pendant, shorter cord and a broad, simple
road mark. The approved source is preserved; the failed compact presentation
is not marked qualified.

The [compact sibling](../../items/candidates/equipment-pilot-v2/road-amulet-compact/README.md)
was generated with the built-in ImageGen tool after Ollie approved up to
10 MB of temporary image output. Its 912,078-byte source was moved immediately
to the SSD, with the exact prompt and source/reference hashes preserved. It
uses the same deterministic padding and sRGB export recipe. A DEBUG-only appearance identifier was used for the native comparison.
Its captured app source is `c31815c7`. Following delegated selection,
the stable `road_amulet` identifier resolves to this artwork in both build
configurations; no second gameplay item is introduced.

A fresh reviewer, given only the candidate screenshots, five family reference
screenshots and the fixed rubric, scored it **8.17**, with no attribute below
**7**. The [standalone score sheet](native/compact-amulet-critique.md) finds the
pendant and winding symbol readable at 25 pt. Its cleaner finish is a minor
family-consistency limitation. Debug/test and Release builds pass again, and
both focused native tests execute successfully after the candidate addition.

The original remains approved and unchanged. AD-034 now records Codex’s
selection under Ollie’s explicit instruction to proceed without waiting for
approval through the complete equipment feature. This delegated choice closes
the appearance hold; it does not claim a separate visual endorsement.

Selection verification: the artwork resolver test now asserts that stable
`road_amulet` resolves to the compact rendition. Both focused native XCTest
tests executed again with zero failures after selection; the Debug test build
passed, as did the Release build for both apps. The previously reviewed
compact pixels are unchanged.

The preview launches with `--ironroad-equipment-art-proof` and optionally
`--ironroad-equipment-art-item <asset_id>`. Phone samples are 240/32/48/64 pt;
Watch samples are 76/25/31 pt. Largest iPhone accessibility text was captured
for boots, then the original text size restored. Watch text-size control is
unsupported by this simctl runtime. Smaller Watch hardware, physical-device
appearance and VoiceOver interaction remain outside the evidence.

The first attempt to select the Swift Testing isolation method executed no
such test; it is not counted as a pass. The equipment isolation assertion was
moved into the existing XCTest presentation suite, rebuilt, and then both
focused tests executed successfully. Logs and result bundles are retained
under external scratch (`native-final-tests.log` / `.xcresult`).

The [mobile review site](https://ironroad-equipment-concepts.olliepage.chatgpt.site/)
keeps approved concepts distinct from native Simulator evidence and the
proposed compact variant. The set is technically ready to use the compact
variant after the art director's appearance selection; that selection is not
inferred from authorizing generation or temporary storage.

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

No physical-device result, notification animation or drop-table behavior is
implied by these native stills and focused test results.
