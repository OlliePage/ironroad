# Fitness, Energy and Kinetics complications

Ollie requested Watch-face complications for Fitness level, Energy and Kinetics
after accepting the restored honeycomb. Ironroad previously shipped no WidgetKit
extension, so it could not appear in the face editor. This is the first complication
release; the older selected-skill/total-level/lowest-skill proposal remains future work.

## What appears on the face

**Physical design review, September 13:** Ollie confirmed build 1341 renders the
values, then rejected the three-level icon/value/name stack and the coin's solid
white silhouette on a tinted face. The next presentation treats each circular
complication as one game object: a struck Kinetics coin with its balance as the
raised denomination, or a larger weapon/boot paired with a large value. Remove
the names from the rendered complications; retain them in the picker and full
VoiceOver descriptions. No generic grey disc sits behind the symbols.

The coin rim and denomination use native Core Graphics drawing, rasterized to
88 pixels before WidgetKit receives it. Its tinted version
uses separated rings, mint marks, transparent space and a clear number so the
face tint cannot flatten it to a filled circle. Weapon and boot lighting is
encoded in the bounded bitmap's alpha for tinted faces. Full-colour contexts
retain the existing sprites and warm metal palette. A small clock appears only
for an older reading; the symbol remains visible. Always On avoids bright fills.

Three independently selectable complications appear under **Ironroad**: **Fitness**,
**Energy** and **Kinetics**. Each supports circular, rectangular, inline and corner
slots on compatible faces. Circular and rectangular content can also appear in
the Watch Smart Stack. Installation makes the choices available; it does not
change the wearer's chosen face or its slots.

- Fitness uses the existing `HeadlineNumbers.fitnessLevel` formula over the same
  successful `/skills` read as the app. It is not total level or a new health score.
  Tapping opens Skills.
- Energy shows the existing iPhone-owned `0...100` balance and a gauge where space
  allows. Tapping opens Energy. The complication never estimates restoration,
  reads HealthKit, awards XP or changes the ledger.
- Kinetics shows the banked wallet balance. Rectangular slots also show the existing
  remainder towards the next 4,000-XP Kinetic. Tapping opens Kinetics.

The existing weapon and golden boot designs are retained. Complications
rasterize these icons to at most 56 pixels before WidgetKit archives the view;
shrinking a SwiftUI frame alone does not shrink the underlying image. Face tinting
uses artwork whose alpha retains detail; full-colour contexts retain the original art. Values have
compact formatting in small slots and full spoken values. Unknown data is `—`,
not a seed level or a fabricated zero. A real zero balance remains visible.

## Freshness and connection boundaries

The Watch publishes a small atomic snapshot into a dedicated shared Keychain
access group. It contains only the saved HTTPS read configuration, connection
generation, the three display facts and their individual timestamps. App-write
and notification-write credentials, workout history and raw sleep data are absent.
The Watch's original private Keychain group stays first, preserving existing setup.

Fitness and Kinetics request `/skills` directly when WidgetKit requests a timeline.
They retain the most recent successful scoped read offline. An absent wallet in a
newer successful response clears an older balance, including on a later offline
reload. A response held across a connection change is discarded before cache write
or display. The extension never writes the Watch's connection snapshot.

Energy uses the latest validated iPhone replica received by the Watch. Source
timestamps are preserved. A clock marks Fitness/Kinetics readings older than one
hour or Energy older than six hours; the full timestamp remains in VoiceOver.
These are display-freshness thresholds, not gameplay or recovery rules. A future
timeline entry marks a reading older even if the network stays unavailable.

Timelines request a reload after 30 minutes; watchOS controls actual timing.
The app also requests reloads for changed values or connections and periodically
for renewed timestamps. Complications are last-known facts, not continuous live
monitors. Open Ironroad once after installation to share the saved configuration
and readings, and open it whenever an immediate refresh is needed.

## Adding one

Touch and hold the watch face, choose **Edit**, move to **Complications**, select
a compatible slot, then choose **Ironroad** and **Fitness**, **Energy** or **Kinetics**.
Repeat for other slots. The same short guide is in Ironroad's Watch Settings.

## References

- [Apple: accessory widgets and Watch complications](https://developer.apple.com/documentation/widgetkit/creating-accessory-widgets-and-watch-complications)
- [Apple: keeping a widget up to date](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date)
- [Apple: sharing Keychain items between apps](https://developer.apple.com/documentation/security/sharing-access-to-keychain-items-among-a-collection-of-apps)

Build, regression and rendering evidence is recorded in the
[token-art verification gallery](../../design/reviews/2026-09-13-watch-complication-art/README.md).
