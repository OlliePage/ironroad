# iPhone feedback verification — 13 September 2026

The [product amendment](../../../docs/product/2026-09-13-phone-feedback.md)
maps all fourteen feedback items to the implementation. Branch:
`codex/phone-feedback`. This is review evidence, not a production release.

## Behaviour checked

- The forge runs at half speed. Its workout tally, looping forge and collection
  phases each wait for a tap; elapsed time cannot dismiss the celebration.
- Native trailing swipe actions reveal Delete. A confirmed removal clears the
  row and cache, corrects eligible XP/Kinetics and cannot be reversed by a later
  source edit. A failed correction rolls back atomically; an old phone read
  cannot restore the removed row.
- Skills contains skills and total level. Inventory contains the coin pouch.
  Compact skill detail opens its training entries directly below the level.
- Tab panels have no close X. Repeat taps retract them, retained detail survives
  switching tabs, and Back is part of the panel. Map is disabled in the closed
  gate release. The resource island uses the shared Watch artwork and real HP,
  combat, Energy and Kinetics values; unknown readings remain dashes.
- Read timestamps and source diagnostics are under Settings. Hosted layout tests
  hold a refresh open and compare scroll bounds, content size and offset before,
  during and after it on both Skills and Settings.

## Automated evidence

| Check | Result |
| --- | --- |
| `./scripts/test.sh`, macOS | 2,094 tests / 240 suites passed |
| Pinned Swift 6.2.4 Jammy Linux `swift test --skip-update` | 2,094 tests / 240 suites passed |
| Broad signed iOS model run | 291 Swift Testing tests / 38 suites passed |
| Focused iOS presentation and source-status run | 17 XCTest cases passed |
| Phone feedback timing/cache/wire tests | 4 Swift Testing cases passed |
| Native interaction checks | Six focused cases pass across qualifying runs: manual forge, two closed-gate/panel cases, retained navigation, grid/pouch fit, real workout exclusion |
| Disposable HTTPS QA server + normal phone UI | Recorded workout → native swipe/Delete → total level 15 → repeated DELETE 204 → source update → history remains empty |
| XcodeGen reproducibility | `./scripts/regenerate-project.sh --check` passes, including its five generator tests |

Native verification uses a dedicated iPhone 17 Pro simulator, iOS 26.5, and
signed Debug builds. Linux used the cached build image
`ironroad-notification-build:d68c6b9` with the pinned runtime from the Dockerfile;
the current Sources, Tests and fixture directories were copied inside the
disposable container before the run.

Local logs: `/tmp/ironroad-phone-feedback-tests.log`,
`/tmp/ironroad-phone-feedback-linux-final.log`,
`/tmp/ironroad-phone-feedback-native-tests-2.log`,
`/tmp/ironroad-phone-feedback-native-final.log`,
`/tmp/ironroad-phone-feedback-final.log`,
`/tmp/ironroad-phone-feedback-visual-final.log`,
`/tmp/ironroad-phone-feedback-polish.log`.
The final Log run additionally opens actual training entries directly below
the compact skill level, then repeats the complete swipe/removal/source-update
flow with the red native Delete action and translucent Log background.
Intermediate native failures included the new coin pouch's effect on a grid-only
occupancy assertion, an accessibility container hiding the forge button ID,
and local acceptance-runner setup/fixture mistakes. These were corrected and
their affected checks rerun. The broad native run is not claimed as a wholly
green XCTest/UI run; the focused reruns qualify those fixes.

## Captures

The September 13 follow-up removes the health icon's visible black matte using
the same screen compositing as `WatchMasterStyle`. The heart artwork is
unchanged. The native closed-gate test passes and `health-icon.png` confirms
the island surface is visible around the heart.

![Health icon on the island](health-icon.png)

The images are native simulator captures, not design mock-ups. Empty skill and
inventory captures use the ordinary unconfigured release shell. The removal
captures use an isolated loopback QA database and one captured workout fixture.

| Skills | Inventory |
| --- | --- |
| ![Skills](skills.png) | ![Coin pouch](inventory.png) |

| Compact skill detail | Forge waiting for Collect |
| --- | --- |
| ![Compact detail](skill-detail.png) | ![Manual forge](forge.png) |

| Native swipe action | Corrected Skills after removal |
| --- | --- |
| ![Native Delete](swipe-delete.png) | ![Corrected Skills](after-removal.png) |

## Release boundary

No physical app was installed, no Fly deployment occurred and no real workout
was removed. The new authenticated DELETE route must be deployed before the
phone's Delete action can succeed against production. Existing clients and the
correction wire reason remain compatible; no database migration is added.
Physical-device feel and accessibility remain release checks.

Roadmap nodes are `sh-phone-feedback`, `nt-forge-manual-pacing`, and
`sh-workout-exclusion`. The Pages mirror is available; this session has no
Claude Artifact publishing tool for the graph's separate artifact URL.
