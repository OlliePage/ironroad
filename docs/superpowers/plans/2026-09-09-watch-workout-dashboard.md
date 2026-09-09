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
- [x] Build the shared honeycomb and connect all existing workout destinations.
- [x] Inspect small/wide/accessibility component exports and actual native fit.
- [x] Verify native centring, pan/recentre, all seven actions and Back, plus the
  existing direct Watch workout/canonical flow with the companion shut down.
- [x] Run affected geometry/Watch gates, final signed Release and project check.
- [x] Save actual captures and PR evidence; branch release accompanies this record.

Physical Watch installation and APNs transport remain separate operator gates.

## Branch evidence

Implementation `a1bbd36` is tested as `cb088b6` in the isolated Watch checkout.
An independent source review found the extracted geometry, hexagon and button
style equivalent to the original apart from access control; Core mould/metrics
remain unchanged. Home/Journey receive the existing hub models and refresh
closure. All seven actions exist in the compact and large-text paths, and
native Back remains visible.

The actual 40 mm Watch opens with Home centred at recorded total 151. A diagonal
native drag pans the cluster; opening Results and using native Back restores
the original centre. Stats, Home, Journey, Refresh, Workouts and Settings also
work. Recorded history opens the full workout title, metadata, XP and canonical
Chest/Back congratulations. The companion remains shut down. Selected unaltered
captures are saved with the [gallery](../../../design/demos/watch-workout-style/index.html).

- `./scripts/test.sh --filter HoneycombMouldTests`: **7 tests / 1 suite pass**,
  including parameterised equal edges/dimensions, twelve shared seams, reachability,
  regular aspect ratios and zero-size layout. Log:
  `/tmp/ironroad-watch-restored-honeycomb-required-check.log`.
- Signed Watch affected export: **1 test / 1 suite passes** in
  `/tmp/ironroad-watch-honeycomb-export.log`. Actual native screenshots establish
  compact geometry; compact ScrollView ImageRenderer outputs are blank and
  excluded from the gallery. Card/header exports cover 162/198 pt and large text;
  the large-text launcher export shows all seven readable actions. No native
  46 mm or native accessibility-size traversal is claimed.
- Final combined signed Release and phone/Watch signature/version/independent
  flag checks pass: `/tmp/ironroad-watch-restored-honeycomb-release.json` and
  `/tmp/ironroad-watch-restored-honeycomb-release.log`. Both extension signature,
  resource, asset and source-whitelist audits pass in
  `/tmp/ironroad-watch-restored-honeycomb-extension-audit.log`.
- `./scripts/regenerate-project.sh --check` passes, including its five generator
  tests. The earlier complete signed Watch gate remains **57 tests / 5 suites**;
  the final presentation-only change receives the targeted gates above.

Production, canonical XP, notification identities and physical devices were
not changed by this launcher correction.

The saved gallery passes a headless Chrome check of all seven tabs at 1200 px
and 375 px: all images decode, no page errors and no horizontal overflow.
Receipt: `/tmp/ironroad-watch-honeycomb-gallery-check.json`. The Watch retains
its own saved connection and total 151 after termination/relaunch on `cb088b6`.
Native Test/Save is retained from the unchanged form at `4b04815` (17:35), while
current connection fields and launcher/navigation captures are from `cb088b6`.

After acceptance, the isolated QA server was stopped using its identity-checked
lifecycle script. Its transient setup code, private config, database and fixture
stash were removed; redacted status/cleanup receipts remain at
`/tmp/ironroad-watch-native-qa-owm2t53t/final-redacted-status.json` and
`stopped-receipt.json`. Final state was one workout, total 151, canonical result
seen and zero unread. No production or Simulator profiles were changed.

Roadmap status is published to master and the configured Pages mirror. This
session has no Claude Artifact publishing tool, so the separate
`meta.artifactUrl` preview cannot be refreshed here; the Pages mirror carries
the current status.
