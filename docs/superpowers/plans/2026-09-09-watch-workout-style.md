# Watch workout screens: existing Ironroad style

**Node:** `sh-watch-workout-style`, claimed in `407eea0` on
`codex/watch-workout-style`. **Scope:** visual alignment only, from functional
Watch source `82d0904` and Shared connection ownership `157edfa`.
**State:** the first style source `10955db` passed signed Watch/native gates;
the narrow full-width detail header `28955e4` then passed the focused visual
export (1 test / 1 suite, root-reported). Charcoal material source `19a5f1e` is
implemented and runtime-checked. The separate four-button radial composition
is superseded by Ollie's explicit instruction to retain Ironroad's existing
slotted honeycomb. Root's restored shared launcher source `a1bbd36` is awaiting
publication after geometry, signed builds and actual 40 mm native checks
passed as recorded below. Root owns final release/publication.

Use the supplied `/Users/ollie/Downloads/watch_concept.png` and
`watch_concept_2.png` as the material direction: near-black/charcoal
surfaces, fine bronze borders, warm gold/cream text and larger rich bundled
pixel art. The images do not replace the previously accepted hexagon geometry
or add their depicted Run Energy, sleep or fictional player-level mechanics.
The [shared honeycomb work order](2026-09-09-watch-workout-dashboard.md) owns
the restored 2–3–2 layout: Results / Workouts; Stats / Home / Journey;
Refresh / Settings. Home displays the actual total level and retains existing
decorative art; all seven actions use existing functionality. Connection,
source status, history and Results share
the new material through scoped helpers. Native scrolling, text entry,
navigation and dismissal remain. Body/help text stays readable and scales;
40 mm must not require tiny pixel prose.

## Owned files and boundaries

- `Apps/watchOS/WatchConnectionScreen.swift`: form composition and styling only;
  retain its draft model, actions, validation, lifecycle and accessibility IDs.
- `Apps/watchOS/WatchWorkoutsRootScreen.swift`: layout and existing data labels;
  preserve every route, read trigger, error/cache distinction and captured identity.
  The first pass is complete; root owns its shared honeycomb/list composition
  and the Workouts/Results scaffold opt-ins under the linked work order.
- `Apps/watchOS/WatchWorkoutStyle.swift`: narrow reusable card/field/button
  presentation, using current assets and colour tokens.
- `WatchSkillGridScreen.swift`: expose existing private style/scaffold/icon
  helpers and add a default-off native List variant to the scaffold. New Workouts
  and Results keep native pull-to-refresh with transparent row backgrounds;
  existing scaffold callers retain their current ScrollView. At the workout
  detail call site only, use `WatchWorkoutDetailHeader` so long workout titles
  wrap at full card width, with metadata and XP below. The shared log hero keeps
  its other callers. Launcher geometry restoration belongs to the linked work
  order; this material work does not redesign Stats, Settings or models.
  `usesWorkoutStyle` defaults false, `headerAssetName` defaults nil and
  `showsHeader` defaults true, preserving existing caller presentation. Connection
  opts in with bundled `NavSettings`; root opts in its own Workouts/Results calls.
- `AppsTests/watchOS/WatchWorkoutStyleTests.swift`: export actual reusable
  components at 162 pt, 198 pt and large text for visual inspection. No tests
  asserting decorative constants. Root registers new files; Tesla owns functional
  Watch work; Lovelace owns the final native style capture after his device
  handoff. Root owns integration/release.

## Checkpoints

- [x] Inspect existing launcher/Settings, style helpers, assets and functional
  connection/root boundaries; coordinate exclusive Simulator ownership.
- [x] Replace generic List/SF-symbol presentation with Ironroad card composition.
- [x] Export small/wide/large-text component captures; review layouts visually.
- [x] Run existing signed Watch behavior tests on the styled source.
- [x] Capture the real styled 40 mm connection/root/results and native field
  editing after functional proof; include wider/large-text evidence.
- [x] Re-export the narrow workout detail header at all three sizes (root gate).
- [x] Inspect both new user concepts and prepare scoped charcoal/bronze material,
  larger bundled-art and scaffold helpers without changing other consumers.
- [x] Inspect charcoal material/header exports and native connection/history/
  results/detail rendering. These do not accept the superseded radial home.
- [x] Qualify the restored shared honeycomb's initial centring, two-axis pan,
  recentring, all seven actions and native Back on the actual 40 mm Watch.
- [x] Repeat final honeycomb/detail/canonical captures and inspect wider/
  accessibility rendering after the shared launcher build.
- [x] Root review and integration; branch evidence is released with this record.

## HANDOFF NOTES

No gameplay, XP, persistence, connection ownership, receipt or network behavior
changes. No new raster art, credentials, setup route or Apple portal changes.
Component exports supplement actual Watch screenshots; ImageRenderer cannot
prove the platform's native editor or scrolling behavior.

The first-pass static comparison to `07fc3ac` confirms both edited screens keep the complete
original accessibility-identifier set and `WatchConnectionDraft` is byte-for-byte
unchanged. The source-status facts now share one compact card instead of separate
default List rows; this preserves the status fields while reducing scroll distance
to recent workouts.

Root registered both new files through `scripts/regenerate-project.sh`; this
checkpoint includes the generated project. Noether independently reviewed the
bounded style diff and found no functional blocker. Tesla integrated `10955db`
as `0f8ed91` after the separate empty-journal correction, then passed **57 tests
in 5 suites** in the signed Watch gate. Log:
`/tmp/ironroad-watch-independent-styled-final-tests.log`; bundle:
`/tmp/ironroad-watch-progression-derived-data/Logs/Test/Test-IronroadWatch-2026.09.09_16-56-17-+0100.xcresult`.
Generic Watch Release passed in
`/tmp/ironroad-watch-independent-styled-release.log`. Root integrated the style
as `cdac405`, passed project regeneration checking, and reports final signed
iOS Simulator Release at `bc2e877` passed with signed embedded Watch, independent
Watch flag, matching versions and both minimal notification extensions. These
gates precede the title-only follow-up; root will qualify its affected build.

Lovelace repeated ordinary native setup on the 40 mm Watch with its companion
shut down: blank secure editor → Watch-only setup code → Use setup code → Test
connection → Save on this Watch. The successful test and saved connection were
visible. Stats showed total 151; actual recent history and Results opened the
stored workout and canonical per-skill cards. Terminating and relaunching the
app retained the connection and total 151 with the companion still shut down.
The source-status card truthfully
said the disposable QA server's Hevy import was unconfigured while showing its
existing import. No hidden profile restoration or QA server mutation was used.
Keys remain masked; the setup code was cleared before screenshots.

Selected actual native captures are in `/tmp/ironroad-watch-workout-style/`:
`native-workouts.png`, `native-stats.png`, `native-results.png`,
`native-history.png`, `native-source-status.png`, `native-save-position.png`,
`native-connection.png`, `native-connection-fields.png`,
`native-empty-editor.png`, `native-code-cleared.png`, `native-canonical.png`
and `native-relaunch.png`.
The server's redacted status retained one workout, total 151, no unread results
and an already-read canonical result. Tesla's earlier functional native pass
proved the actual unread 1 → 0 transition; this style repeat does not claim
another transition.

The production card exports `watch-workout-style-small.png`,
`watch-workout-style-wide.png` and `watch-workout-style-large-text.png` in that
directory show 162 pt, 198 pt and 162 pt at `.accessibility1`. All were visually
inspected for natural wrapping. The connection-wrapper ImageRenderer exports
contain unsupported placeholders for Apple's native text fields and are not
field-proof or user-gallery images; actual native editor/field captures provide
that evidence at the 40 mm default text size. Simulator `simctl ui content_size`
reported unsupported on this Watch, so the larger-text evidence is explicitly
component rendering, not a physical or native large-text traversal.

The actual stored-workout screenshot revealed that `WatchLogHero` compressed a
long title between its icon and XP badge. The follow-up replaces only that
workout header with full-width wrapping title, readable metadata and a separate
XP row using the existing stone and book art. It adds those exact production
components to the existing export test; no cosmetic constants are asserted.
Root requested the focused visual export plus actual corrected detail capture,
without rerunning unchanged behavior cases that overwrite the valid QA profile.

The revised palette is `WatchWorkoutStyle.background`, `.panel`, `.raised`,
`.inset`, `.bronze`, `.gold`, `.cream` and `.muted`. Helpers retain the existing
subtle stone texture, with near-black fills, fine bronze edges and rounded
corners. Navigation art is the existing bundled asset at 42 pt; the workout
detail header uses bundled `NavLog`. The existing semantic body fonts and
`gameFont` relative scaling remain; XP passes an ordinary size to `gameFont`
and is not scaled twice. The default scaffold path and all models/actions are
unchanged. Previous brown-card captures and gates are historical evidence for
the first pass; they are not the final visual acceptance.

## Charcoal material evidence and superseded composition

Root integrated the charcoal material and first dashboard in tested tree
`4b04815`. The signed Watch gate passed **57 tests / 5 suites** in 17.286 s:
`/tmp/ironroad-watch-native-dashboard-tests.log`, bundle
`/tmp/ironroad-watch-progression-derived-data/Logs/Test/Test-IronroadWatch-2026.09.09_17-28-11-+0100.xcresult`.
The later centred radial source `931cdd7` / tested `662bcc2` passed its focused
export, **1 test / 1 suite**, in
`/tmp/ironroad-watch-dashboard-centred-export.log`. These are historical
behavior/material gates, not final honeycomb qualification.

Actual 40 mm native setup was repeated through the normal secure editor,
Use setup code, Test connection and Save on this Watch with the companion shut
down. The new charcoal Connection screen was usable, the code cleared, and
the saved profile loaded total 151. All four radial destinations, native Back,
Refresh, recent history, the full-width workout detail and canonical per-skill
cards worked; relaunch retained total 151. That functional regression evidence
remains useful, but Ollie explicitly rejected the four-button composition.
The final layout must share the existing launcher geometry instead.

`/tmp/ironroad-watch-workout-style/reference/` retains those baseline captures:
`native-test-save.png`, `native-empty-editor.png`, `native-code-cleared.png`,
`native-connection.png`, `native-connection-fields.png`, `native-stats.png`,
`native-results.png`, `native-history.png`, `native-source-status.png`,
`native-workout-detail.png`, `native-workout-detail-xp.png`,
`native-canonical.png` and `native-relaunch.png`. The actual full workout title,
74-minute duration and 33,128 XP are legible. All credential screenshots have
masked fields or blank/cleared setup-code content. Component exports in that
directory cover small/wide/accessibility material and title wrapping; they
retain the same native-editor limitations described above. Radial dashboard
images, including their centred revision, are explicitly superseded.

The restored root shares `WatchHoneycombCanvas`, `WatchLauncherGeometry`,
`WatchLauncherHexagon` and the existing button treatment with Journey.
`HoneycombMould` and `WatchHoneycombMetrics` remain the original geometry,
including complete shared seams and deliberate two-axis pan room. The linked
work order owns source `a1bbd36` and final branch release. The live disposable
QA rig remains available; source qualification is recorded below, separately
from release/publication.

## Final shared-honeycomb evidence

Source `a1bbd36` was integrated in the tested Watch tree as `cb088b6`. The
signed focused Watch export ran **1 test / 1 suite** in 0.221 s and passed:
`/tmp/ironroad-watch-honeycomb-export.log`; bundle
`/tmp/ironroad-watch-progression-derived-data/Logs/Test/Test-IronroadWatch-2026.09.09_17-55-55-+0100.xcresult`.
The existing geometry checks ran **7 tests / 1 suite** and passed, including
the required-check path: `/tmp/ironroad-watch-restored-honeycomb-geometry.log`
and `/tmp/ironroad-watch-restored-honeycomb-required-check.log`. The earlier
57-test gate remains behavior coverage before the shared launcher extraction;
it is not presented as a second full run on `a1bbd36`.

Root's final combined signed iOS/Watch Release passed in
`/tmp/ironroad-watch-restored-honeycomb-release.log`. Both notification extension
audits passed in `/tmp/ironroad-watch-restored-honeycomb-extension-audit.log`:
signed, embedded, matching versions, the expected extension point, fifteen
skill assets and the explicit source/resource boundaries. Root owns the
remaining publication/release marker.

On the actual 40 mm Watch, the restored initial 2–3–2 grid showed Home at the
centre with total 151. A diagonal native drag moved the canvas on both axes;
opening Results from that panned position and using native Back returned to
the original Home anchor. Every cell was exercised: Results, Workouts, Stats,
Home, Journey, Refresh and Settings. Each destination preserved native Back.
Home displayed real total 151/Fitness 4; Workouts opened the recorded history
and full-width detail (74 minutes, 33,128 XP); Results opened the stored Chest
16 and Back 29 congratulations with native dismissal. No client XP or level
values were constructed for those native screens.

Relaunch retained the local Watch connection and recentred Home at total 151.
The companion remained shut down throughout. Final redacted QA status reported
one workout, total 151, zero unread results and the canonical result still
read. The successful Test/Save setup above preceded the launcher extraction;
its unchanged Connection view was captured again on `cb088b6`, with the saved
key masked. No raw setup code or key appears in the evidence.

Final native files are in **`/tmp/ironroad-watch-workout-style/honeycomb/`**:
`native-launch.png`, `native-panned.png`, `native-recentred.png`,
`native-relaunch.png`, `native-stats.png`, `native-home.png`,
`native-journey.png`, `native-refreshed.png`, `native-settings.png`,
`native-connection.png`, `native-connection-fields.png`, `native-history.png`,
`native-results.png`, `native-detail.png`, `native-detail-xp.png` and
`native-canonical.png`. `native-test-save.png`, `native-empty-editor.png` and
`native-code-cleared.png` are copied from the preceding unchanged dark
Connection setup proof on tested source `4b04815`; Test/Save was captured at
17:35. They are not claimed as new Test/Save interactions on `cb088b6`.
The directory separates the restored layout from rejected radial images.

The same directory holds the current `watch-workout-style-{small,wide,large-text}.png`
and `watch-workout-detail-style-{small,wide,large-text}.png` exports, all inspected
for wrapping and complete text. `watch-dashboard-large-text.png` shows all
seven full-width actions with intact labels. **Do not use**
`watch-dashboard-small.png` or `watch-dashboard-wide.png` as visual proof or
gallery images: ImageRenderer produces blank content for the compact native
ScrollView/anchor composition. The actual native launch/pan/return captures
provide that proof on 40 mm. Wider material/title rendering and geometry tests
are covered; a native 46 mm run was not performed, preserving its existing
configuration. Physical Watch, physical VoiceOver traversal and APNs transport
remain separate operator evidence.
