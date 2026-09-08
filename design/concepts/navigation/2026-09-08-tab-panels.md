# Full-height translucent tab overlays — interaction proposal

2026-09-08 · `sh-tab-panel-concept` · Proposal for Ollie's review.

The deliverable is a render and a motion study, not an approved architecture or
an implemented app change. The roadmap node tracks production of this concept
only. Illustrative data in the Log is not the owner's training history.

## Recommendation

Keep Ironroad's two navigation rails and persistent world. Open each destination
as a full-height, translucent stone panel attached to the tab that opened it.
Upper tabs open down into the world; lower tabs open up. Every panel fills the
same well between the rails, with the map and avatar visible beneath its tinted
background. A short, broad neck and continuous antique-gold outline connect the
selected tab to its panel. The panel and tab read as a single surface even when
the animation has finished.

The v2 render shows the map, Skills opening down, and the Adventure Log opening
up, both covering the whole well. The v2 motion study lets the reviewer tap the
existing tabs, reverse the motion, and vary the background tint. The current
simulator captures are included as the before reference. The first concept used
shorter opaque panels; Ollie's follow-up asked for full coverage and translucency,
which this revision explores. The v1 files remain only for comparison.

## What the current app does

- `Apps/iOS/WorldMap/PhoneShellOverlay.swift` aligns every panel to the bottom,
  always enters from `.bottom`, adds a grab handle, and only accepts downward
  dismissal. Partial coverage always leaves 132 points of map above it.
- `Apps/iOS/PhoneRootScreen.swift` supplies the selected content but no source
  button geometry. Settings uses a separate native `.sheet`.
- `ShellOverlayPresentation` already remembers destination depth and keeps
  visited trees mounted. Selecting the open tab already returns to the map.
  Preserve these useful behaviours.
- The installed simulator build was opened using `--ironroad-ui-smoke`, with
  `--ironroad-demo-skills` for the Skills capture. Its displayed levels are demo
  level-one values. The captures prove appearance, not freshness of that binary.

## Interaction rules to take into implementation

| Action | Proposed response |
| --- | --- |
| Tap Skills, Quests, Inventory or Equipment | Reveal the attached panel down from the exact upper tab. |
| Tap Home, Log or Settings | Reveal the attached panel up from the exact lower tab. |
| Tap the selected tab again | Retract into that same tab and restore the map. |
| Tap another tab | Switch in one tap; move the attachment to its source. |
| Tap Map | Close the panel. During a fight this tile remains Bag. |
| Tap Map while an overlay is open | Retract the overlay; do not also move or start an encounter. |
| Tap close, or use the accessibility escape action | Close and return accessibility focus to the source tab. |
| Open a skill, item or log detail | Navigate within the same attached panel, with a Back control and retained state. |
| Scroll longer content | Scroll within the fixed full-height overlay; keep both rails reachable. |

Use one panel at a time. Neither rail moves, dims or becomes inaccessible. Start
with a 68% smoky charcoal/olive tint and tune it on the device. The world and
avatar remain recognisable beneath it. Titles, icons and figures remain fully
opaque: apply alpha to the panel background, never to the entire content tree.
Use faint cell fills and a local shadow, not a second full-world scrim or a heavy
blur that erases the avatar. Use a rectangle with approximately 14-point corners
and an approximately 36-point-wide neck, not a triangular popover arrow.

Panel bounds stay constant across destinations: an inset of about 8–10 points
inside the map well, extending between the rails. Keep compact content at its
natural size instead of stretching cells to fill the overlay; the map remains
visible through unused space as well. Use one vertical scrolling region. Larger
text and the keyboard must scroll or reflow the content instead of shrinking
text. The mockup's compact skill cells are a proposed density change from the
current 90-point cells, to be checked at actual device size. The opaque-background
accessibility fallback keeps the connection and dismissal controls intact.

The visible map is a background while the overlay is open: do not pass touches
through to travel or encounters. Since it fills the well, returning primarily
uses the selected tab, Map, close or accessibility escape; do not rely on finding
an exposed strip of map. A slow idle avatar can preserve the feeling of the
world beneath it, but suppress strong background movement if it harms reading.

Suggested motion is 220–260 ms, anchored at the selected tab, revealing the panel
away from that edge with a very small settling movement. Do not scale text from
a tiny size or use a large elastic bounce. Closing reverses the opening. Under
Reduce Motion use a short fade. Do not attach a dismissal drag to the entire
scrolling panel; optional dragging belongs to its header and runs towards the
source tab. The close control and tab toggle always work without a gesture.

Retain the fight's upper-rail collapse and Map-to-Bag substitution. Bag opens up
from its lower tile. Platform permission prompts and system pickers continue to
use the system presentation appropriate to them.

## Architectural implications, if this proposal is accepted

Use the real button bounds in a common shell coordinate space. A panel host
needs the destination, source rectangle, source edge and available well
rectangle. Only the mask/chrome changes on opening; content remains at its
readable size. Preserve the existing retained navigation trees and their scroll
positions when switching tabs. Settings would join this shell presentation.

The map camera currently receives an obscured-bottom fraction and moves the
avatar into the exposed strip. For full-height translucent overlays, retain the
normal map camera rather than trying to escape an occlusion that fills the well.
The world stays mounted and visually present even at deeper navigation levels;
its controls remain inaccessible while covered. Test opposite edges, long
content, rapid tab switches,
retained navigation, accessibility focus, Reduce Motion and fight Bag behaviour
when building the real feature. The motion study is not that implementation.

## Alternatives considered

- Reversing the current tray for upper tabs fixes direction but leaves a generic
  sheet with no persistent visual relationship to the particular tab.
- A literal OSRS side rail spends too much portrait width on navigation and
  changes the established tab positions unnecessarily.
- Small speech-bubble popovers cannot comfortably hold fifteen skills or the
  28-slot bag; the contents still need a substantial rectangular panel.
- An opaque full-screen destination hides the world. The revised proposal uses
  full coverage with a translucent background and a persistent tab connection.

## Deliverables and checks

- `2026-09-08-tab-panels-v2.png`: current generated concept board; illustrative, not a
  simulator capture of implemented behaviour.
- `2026-09-08-tab-panels-v2.html`: current standalone clickable motion study using the
  existing app artwork, with illustrative content.
- `2026-09-08-tab-panels-v2-preview.png`: direct browser capture of that motion
  study, including the tint controls outside the phone.
- `2026-09-08-tab-panels-v2.prompt.txt`: exact prompt, generated using the built-in
  imagegen tool. Input photo-library references remain outside the repository.
- `2026-09-08-current-map.png` and `2026-09-08-current-skills.png`: before captures.

Verification completed in Chromium: fifteen skills and eight tabs; identical
panel bounds for Skills and Log; connected outlines from opposite rails;
one-tap switching; repeat-tap and Map dismissal; Escape with source focus return;
Reduce Motion fade; tint slider; opaque fallback; 375-point viewport without
horizontal overflow; all embedded images loaded. The game font loads and its
tab and skill labels fit after the embedded-font correction below. Browser
captures and the generated v2 board were visually inspected. The generated
board is illustrative; the HTML demonstrates the precise attachment geometry.
Roadmap build and whitespace checks accompany the commit. No Swift source is
changed; app tests are not evidence for an unimplemented concept.

The roadmap claim was published to master and the Pages mirror. The Claude
Artifact tool is unavailable in this Codex session, so its separate preview
cannot be republished here.

The standalone HTML embeds the existing icons and map capture. Its embedded
copy of `runescape_uf.ttf` corrects two invalid U+FFFF sentinel mappings that
Chromium's font sanitiser rejected, and recalculates the font checksums. The
app's source font is unchanged. Browser verification explicitly checks that the
game font loads, as image loading alone would miss a silent serif fallback.
