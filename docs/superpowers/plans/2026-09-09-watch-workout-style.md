# Watch workout screens: existing Ironroad style

**Node:** `sh-watch-workout-style`, claimed in `407eea0` on
`codex/watch-workout-style`. **Scope:** visual alignment only, from functional
Watch source `82d0904` and Shared connection ownership `157edfa`.
**State:** source `10955db` integrated and signed Watch/native gates passed.
The actual 40 mm review exposed a cramped existing workout detail header;
its narrow follow-up is ready for the visual-export gate and refreshed native
capture. Root owns final release/publication.

Use the existing Watch destination scaffold, stone surfaces, bronze borders,
warm gold/cream text, pixel headings and bundled navigation art. Connection,
Workouts, source status, recent workouts and Results should belong to the same
app as the current Watch launcher and Settings. Native scrolling, text entry,
navigation and dismissal remain. Body/help text stays readable and scales;
40 mm must not require tiny pixel prose.

## Owned files and boundaries

- `Apps/watchOS/WatchConnectionScreen.swift`: form composition and styling only;
  retain its draft model, actions, validation, lifecycle and accessibility IDs.
- `Apps/watchOS/WatchWorkoutsRootScreen.swift`: layout and existing data labels;
  preserve every route, read trigger, error/cache distinction and captured identity.
- `Apps/watchOS/WatchWorkoutStyle.swift`: narrow reusable card/field/button
  presentation, using current assets and colour tokens.
- `WatchSkillGridScreen.swift`: expose existing private style/scaffold/icon
  helpers and add a default-off native List variant to the scaffold. New Workouts
  and Results keep native pull-to-refresh with transparent row backgrounds;
  existing scaffold callers retain their current ScrollView. At the workout
  detail call site only, use `WatchWorkoutDetailHeader` so long workout titles
  wrap at full card width, with metadata and XP below. The shared log hero keeps
  its other callers. No launcher, Stats, Settings or model redesign.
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
- [ ] Re-export the narrow workout detail header at all three sizes and replace
  its truncated native screenshot with the corrected actual screen.
- [ ] Root review, integration and roadmap release.

## HANDOFF NOTES

No gameplay, XP, persistence, connection ownership, receipt or network behavior
changes. No new raster art, credentials, setup route or Apple portal changes.
Component exports supplement actual Watch screenshots; ImageRenderer cannot
prove the platform's native editor or scrolling behavior.

Static comparison to `07fc3ac` confirms both edited screens keep the complete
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
