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
| Tap another tab | Keep the overlay expanded; switch its contents and move the attachment in one tap. |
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
inside the map well, extending between the rails. Following Ollie's review, the
fifteen Skills cells and the 28 Inventory slots fill the content area between
the header and footer: three columns by five rows for Skills, four by seven for
Inventory. Rows share the available height instead of using fixed 54-point skill
rows or 38-point inventory rows. Skill icons grow with the larger cells, and
inventory artwork uses `object-fit: contain` to preserve its proportions inside
the slots. Cell backgrounds remain translucent so the world is still visible.
Other destinations keep content at its natural size. Use one vertical scrolling
region for longer content. Larger text and the keyboard must scroll or reflow
instead of shrinking text. The opaque-background accessibility fallback keeps
the connection and dismissal controls intact.

The visible map is a background while the overlay is open: do not pass touches
through to travel or encounters. Since it fills the well, returning primarily
uses the selected tab, Map, close or accessibility escape; do not rely on finding
an exposed strip of map. A slow idle avatar can preserve the feeling of the
world beneath it, but suppress strong background movement if it harms reading.

Opening and closing now take 450 ms with gentler easing, replacing the 240 ms
reveal that read as a flash in review. Only the reveal mask moves; text does not
scale or fade during standard motion. Closing reverses opening, including when
a second tap reverses an unfinished transition. Switching destinations keeps
the panel expanded, so the world does not flash between tabs. Under Reduce
Motion, both the panel background and its contents fade over 200 ms. Do not
attach a dismissal drag to the entire scrolling panel; optional dragging belongs
to its header and runs towards the source tab. The close control and tab toggle
always work without a gesture.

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

- `2026-09-08-tab-panels-v2.png`: initial translucent concept board, before the
  full-grid refinement; illustrative, not a simulator capture of implementation.
- `2026-09-08-tab-panels-v2.html`: current standalone clickable motion study using the
  existing app artwork, with illustrative content.
- `2026-09-08-tab-panels-v2-preview.png`: direct browser capture of that motion
  study's current Skills layout, including the tint controls outside the phone.
- `2026-09-08-tab-panels-v2-inventory-preview.png`: current Inventory layout.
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

The review refinement was also checked in Chromium: both grids fill the complete
473-point content height with no overflow; Skills has five approximately
90-point rows and Inventory seven approximately 62-point rows. Skill names fit.
A portrait image injected for the check retained `object-fit: contain` within
its slot. The 450 ms transition stays in progress beyond the former abrupt
interval; repeated taps reverse from the current animation progress; tab changes
keep the background expanded; an old close completion cannot hide a newly opened
tab. Both background and content use the 200 ms Reduce Motion fade.

The roadmap claim was published to master and the Pages mirror. The Claude
Artifact tool is unavailable in this Codex session, so its separate preview
cannot be republished here.

The standalone HTML embeds the existing icons and map capture. Its embedded
copy of `runescape_uf.ttf` corrects two invalid U+FFFF sentinel mappings that
Chromium's font sanitiser rejected, and recalculates the font checksums. The
app's source font is unchanged. Browser verification explicitly checks that the
game font loads, as image loading alone would miss a silent serif fallback.
