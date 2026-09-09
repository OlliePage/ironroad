# Watch workout screens: existing Ironroad style

**Node:** `sh-watch-workout-style`, claimed in `407eea0` on
`codex/watch-workout-style`. **Scope:** visual alignment only, from functional
Watch source `82d0904` and Shared connection ownership `157edfa`.
**State:** coherent styling source ready; visual exports and final signed
Watch/native gates pending on the integrated Watch lane.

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
  existing scaffold callers retain their current ScrollView. No launcher, Stats,
  Settings or model redesign.
- `AppsTests/watchOS/WatchWorkoutStyleTests.swift`: export actual reusable
  components at 162 pt, 198 pt and large text for visual inspection. No tests
  asserting decorative constants. Root registers new files; Tesla owns functional
  Watch work and actual small-device capture; root owns integration/release.

## Checkpoints

- [x] Inspect existing launcher/Settings, style helpers, assets and functional
  connection/root boundaries; coordinate exclusive Simulator ownership.
- [x] Replace generic List/SF-symbol presentation with Ironroad card composition.
- [ ] Export small/wide/large-text component captures; review layouts visually.
- [ ] Run existing signed Watch behavior tests on the styled source.
- [ ] Capture the real styled 40 mm connection/root/results and native field
  editing after functional proof; include wider/large-text evidence.
- [ ] Root review, integration and roadmap release.

## HANDOFF NOTES

No gameplay, XP, persistence, connection ownership, receipt or network behavior
changes. No new raster art, credentials, setup route or Apple portal changes.
The prior 55-test Watch gate is a functional baseline, not evidence for this
visual checkpoint. Component exports supplement actual Watch screenshots;
ImageRenderer cannot prove the platform's native editor or ScrollView behavior.

Static comparison to `07fc3ac` confirms both edited screens keep the complete
original accessibility-identifier set and `WatchConnectionDraft` is byte-for-byte
unchanged. The source-status facts now share one compact card instead of separate
default List rows; this preserves the status fields while reducing scroll distance
to recent workouts.

Root registered both new files through `scripts/regenerate-project.sh`; this
checkpoint includes the generated project. Noether independently reviewed the
bounded style diff and found no functional blocker. Root and Tesla will integrate
the styling with the separate empty-journal correction, then run one final full
Watch gate using the existing warm cache. Lovelace will repeat ordinary native
setup on the owned 40 mm Watch and inspect styled screens after that gate. No
hidden profile restoration or QA server mutation is part of that capture.
