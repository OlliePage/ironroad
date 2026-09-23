# Native Fitness / Wiki review — 13 September 2026

Open `index.html` for the screenshot gallery. Every image is an original
full-screen `XCUIApplication.screenshot()` attachment from the native iOS app.
The gallery scales the image for display; the linked PNG is unchanged.

## Scope and data

This review implements the selected A — Dark Panel guide, permanent ninth Wiki
navigation item, prominent Home Fitness and compact Skills Total level footer.
Equipment's native screen has no source changes. The shell only omits its
Fitness resource entry, as requested. Quests and the four bottom tabs retain
their order. Watch destinations are unchanged; the new Wiki is phone-only.

The tour runs the real app hierarchy in the iOS 26.5 Simulator, using the
existing isolated UI-test configuration. It has sample skills (Fitness 49,
Total 785), an equipped sample barbell, balance 8 and a single currency slot. The six temporary coin
artwork samples from the earlier review have been removed for the approved release. It has no live workout or
notification history; unavailable/empty states are shown as rendered.
Home's loading card and Settings' disconnected setup are test-profile states.
These screenshots do not show Ollie's live progress and do not prove an
installation, server delivery or physical finger interaction.

## Screens covered

The tour visits the closed gate, Home with inline Fitness routes, Skills overview,
Skills Fitness guide, Wiki Fitness article and routes, Wiki index and Kinetics,
Quests, Inventory, Equipment and bonuses, Adventure Log, the empty notification
tray, Settings and each of its detail pages, and Chest detail. Navigation checks
verify the tab order, all fifteen skills and Total level remain reachable,
Skills resets on tab re-entry, and Equipment has no Fitness control.

The compact-phone tour captures Skills, the guide, Wiki, Equipment, Home,
Settings and Body weight, checks the guide stays within the screen, and verifies
Home's advice sits to the right of Fitness with its Wiki link reachable.

## Review refinements — Home, Settings and Fitness routes

Runtime source: **`12e4af4`**. Home shows next-level suggestions to the right of
its Fitness number. The Skills panel labels its three options as suggestions,
and both link to all routes in the Wiki. The formula is unchanged. In the sample,
Chest 62 → 69 or Prayer 45 → 48 each reaches Fitness 50; Chest 99 would give 50,
and Prayer 99 would give 52 with all other skills unchanged. Skills already at
99 contribute fully, but are excluded from further-gain advice.

Settings now groups Body weight, Sleep recovery and Notifications above
Connection and Workout diagnostics. Each control opens a focused detail page.
Body weight has the same compact in-content Back treatment and inset material
as the other Settings details. The cog has no connection-status dot. Connection
saving, setup-code validation, world switching, keyboard entry and returning
from Body weight were exercised through native UI tests.

| Follow-up run | Result |
| --- | --- |
| `swift test --jobs 4 --filter FitnessLevelGuideTests` | 4 passed; every skill contributes and capped skills are handled |
| `refinements.xcresult` | 7 UI passed, 2 failed during implementation |
| `refinements-final.xcresult` | All 6 selected UI tests passed, including full app tour and all connection tests |
| `refinements-compact.xcresult` | Smaller-phone tour passed, 7 screenshots |

All **10 unique affected UI scenarios pass across these runs**. The initial
failures exposed Home's Wiki link inheriting its parent's accessibility identifier
and Body weight's safe-area header overlapping the Form and losing its Back
identifier. Explicit accessibility containers and a normal vertical header layout
fixed both; the final screenshots and navigation checks cover those fixes.

The current gallery contains **28 original screenshots**, all from these final
refinement runs: 21 large-phone captures and 7 compact-phone captures. Each PNG
was copied byte-for-byte from an XCTest attachment and checked against its SHA-256
and native dimensions. Home, Settings and Body weight were visually checked on
both sizes, along with the expanded Wiki routes and large-phone Connection page.
The obsolete Home popover capture has been removed. These tests use the same
runtime source committed as `12e4af4`; the large-phone build was made immediately
before that commit, so its embedded build label can show the preceding revision.

Equipment remains unchanged. The actual catalogue and API currently support only
the barbell/weapon slot; the other ten visible sockets are placeholders. A full
loadout cannot truthfully be demonstrated by seeding production data yet. A future
proposal is to retain the sockets and aggregate boost summary and open one selected
item card at a time, rather than repeat eleven large item cards. That proposal is
not implemented and does not choose a new stacking formula.

## Earlier full qualification

**All available scenarios pass across the qualification and focused reruns.**
The original failing runs are retained, not replaced with a claim that one
uninterrupted full run was green. `qualification.json` records the latest
result for every UI scenario and the original bundle summaries.

| Gate | Result |
| --- | --- |
| Portable Swift | 2,102 tests / 242 suites passed |
| Native iOS unit and presentation | 373 passed (75 XCTest + 298 Swift Testing) |
| Native UI scenarios | All 30 available scenarios passed across runs |
| Local QA / notification acceptance | 5 skipped; required isolated QA/APNs setup was not configured |
| iPhone 17e layout tour | 1 passed, 4 original screenshots |
| Xcode project generation | 5 script tests passed; committed project is current |

The initial native run found stale OCR expectations for `Total level: N` and a
350 ms screenshot delay during the existing 450 ms panel reveal. The updated
assertions retain the exact numeric check and wait for that animation to finish.
The full iOS run then found three UI scenarios needing attention: the forge
asserted its next label immediately after tapping, Settings did not reveal its
validation row, and Body weight expected the removed navigation-bar Back
button. Tests now wait for each forge stage after a single tap, reveal the
validation message, and use the existing in-panel Back button. A broader scroll
helper adjustment made during diagnosis overshot non-interactive labels; it
was reverted and all affected Settings cases passed on the final run.

| Result bundle | Evidence |
| --- | --- |
| `full.xcresult` | 373 native unit/presentation passed; 27 UI passed, 3 UI failed, 5 skipped |
| `ui-followup.xcresult` | Forge and all four workout-loop cases passed; interim scroll-helper issue left 3 Settings failures |
| `final.xcresult` | All 4 selected tests passed: final full-app tour and all 3 affected Settings cases |
| `compact.xcresult` | Smaller-phone tour passed |

Logs and bundles are under `/tmp/ironroad-fitness-wiki-native/`. Runtime source
for the final large-phone tour is `2b1dac4`; the compact run used `7c96a17`,
before a wording-only correction for Fitness advice requiring several skills.
Its photographed states are unchanged by that correction. Both configurations
build the embedded Watch companion successfully; no Watch unit or physical
connectivity test is claimed here.

The earlier gallery contained **22 original PNGs**: 18 from its large-phone
tour and 4 from its compact run. The current 28 captures supersede them. Large captures are 1206 × 2622; compact
captures are 1170 × 2532. `screenshots.json` records original attachment names,
result-bundle paths, devices, timestamps and SHA-256 hashes. Copies were checked
against those hashes and dimensions. The key final Skills, guide and Equipment
captures were visually checked after export, alongside the complete earlier
tour and all four compact captures.

Equipment's source blob remains `edc6e634df3bf39371493db544dcae90e98dd95f`,
identical to the base branch. No equipment behaviour was changed to make a test
pass. The five skipped cases cover isolated fight acceptance (2), workout
outcome/swipe-delete acceptance (2) and native notification delivery (1).
No production backend or personal progress was used to satisfy them.

## Reproduce

From this checkout, run the portable suite with `./scripts/test.sh --jobs 4`.
The native review uses the normal `Ironroad` Xcode scheme and `IronroadUITests`:

```sh
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
  -configuration Debug -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -parallel-testing-enabled NO \
  -resultBundlePath /tmp/ironroad-native-review.xcresult test
xcrun xcresulttool export attachments \
  --path /tmp/ironroad-native-review.xcresult \
  --output-path /tmp/ironroad-native-review-attachments
```

Select an available Simulator by name or ID. The actual large-phone run used
`F5EC0DFF-571C-491D-BF6F-2BF2EE033666` (Ironroad Phone Feedback / iPhone 17 Pro).
The compact run uses `061487DD-5B51-4669-87D9-E06C62A0605C` (iPhone 17e).
Use `-only-testing:IronroadUITests/IronroadNativeReviewTests` to repeat only the
screenshot tour. No physical device is selected by these commands.

## Approved release qualification

Ollie approved merge and device release with the temporary coin samples removed.
The sample projection code is deleted, not merely hidden in Release builds.
The updated Inventory screenshot shows one real currency slot, preserving its
saved position. Other screenshots remain from the approved review renders.

After integrating master, 2,103 portable tests pass in 242 suites. The native
release run (`release.xcresult`) passes **378 tests: 372 unit/presentation and
6 UI tests**. It checks currency persistence across relaunch and stage changes,
swapping with an owned barbell, cancellation outside the grid, no fake slots at
zero balance, equipped-item exclusion and the complete native screen tour.
The removed unit test covered only the deleted temporary sample projection.
The project-generation check and its five script tests pass.

See [the release record](../../../docs/operations/2026-09-13-fitness-wiki-release.md)
for final platform builds, merge, exact source and physical-device verification.

## Release boundary

PR #88 is merged. Both physical devices are installed and verified on
0.1.0 (1382), source `d7c41eb664a74`. Device deployment is tracked separately
in the release record. Roadmap state is published through
the repository's supported page mirror; a separate Claude Artifact publisher
is not available in this session.
