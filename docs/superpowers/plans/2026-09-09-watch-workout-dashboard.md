# Native Watch workout dashboard

**Node:** `sh-watch-workout-dashboard`. **Branch:** `codex/workout-slice-integration`.

The workout home must use Ironroad's existing seven-cell, slotted honeycomb.
Ollie's September 9 correction confirms that the newer concept images refine
materials, not the already accepted launcher geometry. Commit `320a2e5` built
that geometry on September 2; `HANDOVER.md` and the world-map product contract
preserve it. The first separate four-button workout dashboard bypassed that
work and is superseded.

## Bounded implementation

- Share the existing `WatchHoneycombCanvas`, `WatchLauncherGeometry`,
  `WatchLauncherHexagon` and button treatment between workout home and Journey.
  Keep `HoneycombMould` and `WatchHoneycombMetrics` unchanged: seven equal regular
  hexagons, complete shared seams, 61–78 pt cells, a native two-axis ScrollView,
  deliberate pan room and the named Home anchor. Recentre on appearance,
  returning from a destination, scene activation and the initial zero-size pass.
- The 2–3–2 workout layout is Results / Workouts; Stats / Home / Journey;
  Refresh / Settings. Every cell opens an existing screen or performs an
  existing action. Home shows the actual total skill level and opens the
  existing Watch progress summary. Unloaded levels remain unknown; the Results
  badge uses the last server count. No placeholder game or resource systems.
- Refresh is a real button calling the existing hub, with a loading label and
  disabled state. Workouts and Results retain native List pull-to-refresh and
  their own buttons. Opening Home or Journey injects the same skill/history
  models and refresh closure; navigation never starts another polling owner.
- The brand and status stay outside the pannable viewport. Larger text uses
  seven full-width, vertically flowing actions; do not shrink prose to retain
  the compact grid. All destinations retain native Back and scrolling.
- Use charcoal, fine bronze boundaries, restrained warm gold/cream and bundled
  pixel art. Existing OSRS parchment congratulations remain unchanged.
- Preserve direct observation, request scopes, captured action guards, offline
  cache, direct Watch setup and receipt ownership. No backend, credentials,
  notification identity, XP, Energy or health-policy change belongs here.

## Checkpoints

- [x] Claim the node and define ownership before implementation.
- [x] Trace the earlier slotted launcher and preserve its shared geometry.
- [ ] Build the shared honeycomb and connect all existing workout destinations.
- [ ] Inspect small/wide/accessibility component exports and actual native fit.
- [ ] Verify native centring, pan/recentre, all seven actions and Back, plus the
  existing direct Watch workout/canonical flow with the companion shut down.
- [ ] Run affected geometry/Watch gates, final signed Release and project check.
- [ ] Save actual captures, update PR evidence and release the branch node.

Physical Watch installation and APNs transport remain separate operator gates.
