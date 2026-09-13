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
Total 785), an equipped sample barbell, balance 8 and the six temporary coin
artwork samples requested in the previous review. It has no live workout or
notification history; unavailable/empty states are shown as rendered.
Home's loading card and Settings' disconnected setup are test-profile states.
These screenshots do not show Ollie's live progress and do not prove an
installation, server delivery or physical finger interaction.

## Screens covered

The tour visits the closed gate, Home, Home Fitness guide, Skills overview,
Skills Fitness guide, Wiki Fitness article and routes, Wiki index and Kinetics,
Quests, Inventory, Equipment and bonuses, Adventure Log, the empty notification
tray, Settings and its scrolled content, and Chest detail. Navigation checks
verify the tab order, all fifteen skills and Total level remain reachable,
Skills resets on tab re-entry, and Equipment has no Fitness control.

The compact-phone tour captures Skills, the guide, Wiki and Equipment and
checks that the guide remains within the screen.

## Qualification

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

The final gallery contains **22 original PNGs**: 18 from the final large-phone
tour and 4 from the compact run. Large captures are 1206 × 2622; compact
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

## Release boundary

Review branch: `codex/fitness-wiki-native`. Nothing in this review has been
merged or installed on a physical device. Roadmap state is published through
the repository's supported page mirror; a separate Claude Artifact publisher
is not available in this session.
