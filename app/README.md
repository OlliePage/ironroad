# iPhone and watch apps

For day-to-day physical-device updates, use `make -C tools update` and check progress with
`make -C tools update-status`. It installs the latest merged master on the existing iPhone
and Watch apps without opening Xcode. Both Settings screens show the version and
source commit. See the [app update guide](../docs/operations/app-updates.md) for
device requirements, logs and the distinction from Fly deployment.

`app/Ironroad.xcodeproj` contains two runnable SwiftUI targets:

- `Ironroad` — the companion iPhone app. Its preview and reference simulator
  are configured for iPhone 17 Pro.
- `IronroadWatch` — the single-target watchOS app embedded in the iPhone app.

Both targets use the approved rich **Iron Road** app icon from 8 September
2026. The [brand kit](../design/branding/index.html) contains the source,
downloadable size variants and matching companion emblems; export details are
in [SkillAssets.md](sources/Shared/SkillAssets.md#app-icon).

Open the project in Xcode 26 or later, choose either shared scheme, select a
matching simulator and press Run. The iPhone shell uses the accepted tab
panels: Skills, Challenges (formerly Quests, then Notice Board; renamed 28 Sep 2026),
Inventory and Worn Equipment across the upper rail;
Map, Home, Adventure Log and Settings across the lower rail. Each opens a
translucent, full-height panel connected to its own tab, revealing over 450 ms
from the appropriate edge. Tap the same tab or the close button to return to
the journey. Skills and Inventory fill their panels; Map opens the parchment
terrain chart with native zoom, pan, position and landmark inspection. See
[`native tab overlays`](../docs/product/2026-09-08-native-tab-overlays.md).
Open Settings from the lower-right
control and enter the deployed server's HTTPS URL, `READ_API_KEY`, the
iPhone-only `APP_WRITE_API_KEY`, and the scoped `NOTIFICATION_WRITE_API_KEY`.
The logically distinct values are stored atomically in one device-only iPhone
Keychain record. Only the read and notification-write keys are included in the
versioned context transferred to the paired Watch; the app-write key and APNs
tokens are explicitly excluded. Beside it travels one more record, `WatchGrant`:
the Watch's own narrow key, which the iPhone asks the server for. With it the Watch
opens boxes, rubs lamps, changes gear and sends finished outings by itself. See
[the design](../docs/superpowers/specs/2026-12-26-watch-key-design.md). Both grids retain a
URL-scoped cache of the last successful response; `PreviewSkillState.swift` is
used only by Xcode previews.

Both targets bundle and register the unmodified RuneScape UF bitmap font from
`app/sources/Shared/Fonts`. It is intentionally limited to this local prototype: the
download page and the font's embedded licence/embedding metadata disagree, so
read `app/sources/Shared/Fonts/README.md` and obtain clarification before distributing
the app.

Both skill grids use the fifteen supplied illustrations from
`design/SKILL LOGOS`. Their label-free transparent derivatives live in the
shared `SkillIcons.xcassets` catalogue, so iPhone, Watch and workout XP
attribution always use the same art. `tools/scripts/extract-skill-logos.swift`
rebuilds those assets deterministically without modifying the source designs;
the exact source-to-skill map and provenance are in `app/sources/Shared/SkillAssets.md`.
The surrounding cells are rendered separately as a near-square, stepped-corner
slate lattice, which keeps live levels, progress and decay state independent of
the artwork.

The Adventure Log reads `GET /workouts` and drills into
`GET /workouts/{id}` with that same read key. Detailed exercise/set attribution
exists only for workouts scored after the server's additive workout-history
migration. Earlier awards remain honest summary-only rows; the app does not ask
the server to fetch or re-score old Hevy data.

Each iPhone Skill Detail also reads `GET /skills/{skill}/ledger`. Its Active
Boosts & Buffs panel renders only server-provided effects. It reports the
equipped Ironbound Barbell's +5% effect on qualifying Chest/barbell exercise XP
and otherwise reports base XP; no lamp, event or pet bonus is inferred
on-device. Tapping the XP Ledger card opens newest-first entries.
Post-migration earned XP is itemised by exercise occurrence with its
contributing-set count. Tapping one of those exercises lazily reads the saved
workout trace and shows every original set in source order: recorded weight,
reps, distance or duration, RPE, scored status and the exact selected-skill XP.
Zero-XP and unscored sets remain visible with the server's reason. Granted XP
and pre-migration awards remain clearly identified aggregate rows with no false
drill-down affordance.

The Skills footer shows Total Level and links to Worn Equipment. Its fifteen
cells fill the available height; larger accessibility text reflows and scrolls.
The avatar and equipment presentations remain driven by the existing models. Inventory
and Worn Equipment read `GET /equipment`; the first slot can hold the unique
common Ironbound Barbell after it drops from a terminal scored workout.
Equipping it through the iPhone-only write route fills the weapon socket and
avatar layer and activates +5% Chest XP on standard Chest/barbell Hevy
templates. The other ten sockets and 27 backpack slots remain honest empty
extension points.

The checked-in project is generated from `app/project.yml` with XcodeGen 2.46.0.
You only need XcodeGen when changing project structure, not to open or run it.

## Energy and Apple Health sleep

The iPhone Home screen includes the golden-boot Energy card and an Energy
detail/history screen. Completed workouts spend Energy, complete three-hour
rest intervals restore it, and an optional Apple Health sleep connection can
add a moon-labelled restoration event. Workout results also show the persisted
Energy cost. Sleep never earns XP and Energy never blocks workout ingestion.
The complete balance immediately before workout start finalises the existing
base XP at `1.10x` when exactly 100 (Fresh legs), `1.00x` at 30–99, `0.75x` at
10–29, or `0.25x` below 10 (Exhausted).
The boot and moon are transparent shared assets extracted from the supplied
concept sheets; their source files and provenance are recorded in
`app/sources/Shared/SkillAssets.md`.

The iPhone is the owner of the combined `0...100` ledger. It fetches immutable
workout debit intents from `GET /energy/workout-debits`, then folds them with
local passive-rest and sleep events. The per-server document is stored under
Application Support with atomic replacement, backup exclusion and data
protection. The Watch HUD and tap-through history render a monotonic replica:
one versioned WatchConnectivity generation carries the server URL/read key plus
the balance, state and at most 20 privacy-bounded ledger rows. Sleep rows retain
only a generic cause and applied Energy delta—never sleep or Deep duration. No
raw sample, stage, source, UUID, or HealthKit cursor crosses that boundary, and
the last accepted Watch snapshot remains available offline, in a file that is
left out of backups too (`BodyFigures`).

Sleep recovery is off by default. Enabling it in Settings asks for read access
only to Apple Health `sleepAnalysis`. The app does not request write access. The
Watch app reads finished outings and cycling power from Health, and never sleep or
heart rate. The iPhone's observer/background delivery
is best-effort, so launch and foreground refresh also run an anchored
reconciliation. Duplicate and overlapping samples are unioned, tracker sources
are selected deterministically, and explicit additions/deletions correct the
same stable night event rather than crediting it twice. At least 90 minutes of
exact automatic Deep sleep creates a separate visible top-up (for example,
`+27`, then `+3`). When sleep is enabled, missing or stale evidence keeps XP
pending and can only fall back to neutral `1.00x`; it is never treated as Low or
Exhausted. Explicitly disabling sleep makes the non-sleep ledger authoritative,
and passive recovery always continues. Disabling the feature stops
observation and removes the local sample index and anchor while retaining the
derived Energy ledger.

## Completed workout notifications

Notifications describe only completed Hevy workouts whose Recovery Energy
result is terminal. Ironroad receives no live start/progress data from Hevy, so
there is intentionally no active-workout Live Activity, timer or distance
banner. The server freezes the effective XP, level transitions and versioned
copy before it creates any delivery intent; the clients never derive those
facts from a push payload.

Notification permission is requested only after the user taps Enable in each
app's Settings. iPhone and Watch register independent APNs tokens and topics,
persist failed registration/disable work in their own Keychains, and rotate by
revision. Denial causes no repeat prompt and does not hide unseen outcomes.
The iPhone also exposes six server-backed content preferences with optimistic
revision conflict handling. The Watch has no screen for them, though its own key
may change them.

In the foreground, iPhone suppresses the duplicate system banner and queues
one OSRS-style stone banner. The Home and Adventure Log badges lead to a
server-backed oldest-first inbox. A single unseen result opens directly; two
or three offer a waiting-results choice; four or more open the inbox. A tapped
notification routes by the validated event ID, fetches canonical facts, shows
the workout summary and RuneScape-style level-up reveal, and marks it seen only
after factual UI renders. Offline alert copy is bounded fallback context, not
authority. Malformed metadata opens the safe inbox and writes no receipt.

Watch uses its native long-look notification and then a four-beat compact
reveal with success/level-up haptics. Skip and Reduce Motion reveal final facts
immediately on both clients. Phase 1 never shows a loot claim when `reward` is
null.

Five `.apns` fixtures under `app/sources/Fixtures/Notifications` cover a summary,
multi-level gain, zero XP, malformed metadata and an unknown event. Simulator
commands, Apple App ID/profile setup, exact topics, credential handling and
rollback are in
[`docs/operations/push-notifications.md`](../docs/operations/push-notifications.md).

After changing app structure or capabilities, regenerate and run both compile
gates:

```sh
tools/scripts/regenerate-project.sh
xcodebuild -project app/Ironroad.xcodeproj -scheme Ironroad \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project app/Ironroad.xcodeproj -scheme IronroadWatch \
  -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Those builds compile the HealthKit and WatchConnectivity paths but cannot prove
them. Before treating the feature as device-verified, install normally signed
builds on a physical iPhone and its paired Watch, then:

1. Confirm launch starts at 100 without prompting for sleep access.
2. Enable sleep recovery, grant Apple Health sleep read access, and reconcile a
   known night containing overlapping intervals.
3. Redeliver, correct and delete samples; confirm one moon event is updated
   rather than duplicated, including after a background observer wake-up.
4. Confirm the Watch converges to the phone's balance, retains it offline and
   rejects an older snapshot.
5. Disable sleep recovery; confirm passive recovery and derived history remain
   while locally retained sample/anchor data is purged.

The implementation and generic simulator builds pass locally. Physical
iPhone/Watch HealthKit authorisation, background delivery, correction/deletion,
paired-device convergence, APNs registration/delivery and the closed-app
completed-workout proof remain pending operator work. No Energy or notification
server changes have been deployed to production.
