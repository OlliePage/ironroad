# Back no longer covers scrolled rows on pushed phone pages

Roadmap node `sh-panel-back-header`. Ollie's captures of 25 September 2026
showed the yellow Back control drawn over the first training-history row on
Skills > Biceps and over a skill-split card on a Log workout page.

## Cause

`Apps/iOS/WorldMap/PhoneShellNavigationDepth.swift` added Back to every
pushed panel page as a top safe-area inset. SwiftUI scroll views extend
under an inset, and the panel surface is translucent over the map, so rows
scrolled visibly beneath the button.

## Decision

Back becomes a header row stacked above the page, in the panel's own
material, rather than scrolling with the content or sitting on an opaque
strip. The visual standard (`docs/art/visual-standard.md`) asks for clear
app chrome and keeps Ironroad's stone/bronze shell; an opaque band would be
a new material over the translucent panel, and Back scrolling away would
leave long histories with no visible way back. The settings sub-pages
(`PhoneSettingsPage`) already used this stacked header.

## Evidence (iPhone 17 Pro simulator, iOS 26.5)

On the old code the skill page's scroll area began at 213 pt while Back ended
at 256 pt; with the fix every page's scroll area begins at 257 pt, Back's
lower edge. Pages checked, with real workout data from the disposable
HTTPS QA server (captured `qa/fixtures/full-body-a.json`):

| Page | Scroll area top (pt) | Back bottom (pt) |
|---|---|---|
| Skills > Chest (training history) | 257 | 257 |
| Skills > Chest > View sets | 257 | 257 |
| Log > workout | 257 | 257 |
| Log > workout > exercise | 257 | 257 |
| Log > workout > exercise > set | 257 | 257 |
| Home > latest workout | 257 | 257 |
| Home > Energy | 257 | 257 |
| Bag > item > Examine | 257 | 257 |
| Settings > Workout diagnostics | short page, Back unchanged at top | |

`log-workout-scrolled.jpg` shows the Goblet Squat card clipped at the line
below Back. Permanent checks: `IronroadNativeReviewTests.testFullAppScreenTour`
(skill detail, scrolled) and `IronroadWorkoutOutcomeAcceptanceTests` (stored
workout page).
