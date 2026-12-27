# iPhone configuration and Watch parity

**Node:** `sh-watch-phone-parity`. **Branch:** `codex/workout-slice-integration`.

Ollie's latest September 9 direction supersedes manual Watch connection entry
and the optional-companion ownership policy. Configure Ironroad on the iPhone
once; the saved configuration syncs automatically to the Watch. The Watch still
uses the server directly and retains its saved progress when the phone is away.
The extra Journey name/launcher is removed. Watch navigation uses the same
non-game destinations as the iPhone, in the established slotted honeycomb, with
a fixed control that returns to its centre.

## Boundaries

- **Shared connection:** root delegates `ConnectionSettings`, Watch connection
  status UI and their tests to Noether. Save/switch/clear on iPhone is authoritative.
  Transfer only endpoint/read/notification-write credentials and existing bounded
  device state; app-write, Hevy and provider secrets never enter the Watch profile.
  Adopt automatically on delivery/activation/reachability; retain latest state
  through secure storage and relaunch. Reordered contexts, duplicate generations,
  clears and failed Keychain saves must not reveal or resurrect another scope.
  Legacy local profiles remain usable until the current iPhone state commits;
  they cannot permanently opt out of automatic iPhone changes.
- **Watch destinations:** Lovelace owns existing destination bodies and scoped
  equipment reads. Root owns shared destination selection, honeycomb layout,
  app routing, foreground hub integration, recenter control and recovery.
  Every non-game `ShellDestination` is reachable: Home, Skills, Adventure Log,
  Quests, Inventory, Worn Equipment and Settings. Names/icons come from that
  shared type. Map and the fight-only Bag remain on iPhone under the explicit
  gameplay exception. No new Journey tab or duplicate launcher.
- **Actual functionality:** existing direct Skills/ledger/workout/set/result
  reads remain. Inventory and Worn Equipment display the same server-owned and
  equipped item/effects as iPhone; equipment mutation remains with the phone's
  existing app-write contract **[26 December 2026: no longer. The Watch changes gear
  with a narrow [key of its own](../specs/2026-12-26-watch-key-design.md)]**. Quests has the same availability as iPhone; do not
  fabricate daily/weekly tasks. Results and the current Energy projection remain
  reachable. No battle, Move Point spending or new scoring system.
- **Geometry:** keep equal regular hexagons, full shared seams, generous hit
  regions and native two-axis panning. Add pan space for secondary destinations
  without shrinking cells. A floating centre button stays outside the scrolling
  content and returns to Home from any offset. Preserve initial/return centring
  and offer the complete destination set at larger text sizes.
- **Settings:** no Watch keyboard, setup code, key or URL-entry controls. Present
  automatic-sync status and a supplemental retry. Once configured, network or
  result errors must not repeatedly direct normal Watch use back to the phone.
  Platform-required notification consent remains a native OS action.

## Acceptance

- [x] Shared regression tests prove first sync, changed configuration, clear,
  legacy-local migration, stale/duplicate delivery, atomic storage and retry.
- [x] Shared destination contract covers every non-game iPhone tab and omits the
  two gameplay destinations. All cells/secondary routes use real current state.
- [x] Geometry tests prove added cells retain complete seams and reachability;
  the centre control remains fixed while the honeycomb scrolls, and each cell
  can pan into the unobstructed centre.
- [x] Native small Watch: all destinations/Back, pan and centre action, gear
  state, readable unavailable Quests, no Journey and no credential-entry fields.
- [x] Paired configuration delivery is exercised where the available Simulator
  transport supports it; distinguish adapter/model tests from actual WC transport.
  After sync, direct reads and cached state still work without the companion.
- [x] Final affected Shared/Watch tests, signed combined Release and resource/
  signature/project checks pass; update screenshots, handover, PR and roadmap.

The existing per-skill congratulations and durable XP/seen identities are
unchanged. Production deployment, physical APNs and the existing calibration
owner decision remain separate gates.

## Qualification record

**Source/test checkpoint:** `56ddab9`. Code and the work order are in draft PR #60;
none of this is a production deployment or physical-device installation.

- `./scripts/test.sh --jobs 1 --filter 'HoneycombMouldTests|ShellDestinationTests'`
  passes **13 tests / 2 suites**, including four canvas sizes, all sixteen
  complete shared seams and every destination's pan reachability.
  `/tmp/ironroad-watch-phone-parity-geometry.log`.
- The earlier configuration implementation fails the new automatic-adoption,
  clear and failed-write retry cases: **18 tests / 1 suite**, three failing
  cases with sixteen issues. `/tmp/ironroad-watch-phone-sync-red.log`.
- The deliberately direct equipment read fails the new cache, cancellation,
  scope and malformed-payload checks: **7 tests / 1 suite**, thirteen issues.
  `/tmp/ironroad-watch-equipment-parity-red-2.log`. The first attempted run
  crashed before test bootstrap and is not behavioral RED evidence. That
  crash exposed actor isolation inherited by a WatchConnectivity error callback;
  the actual callback is now tested from a detached task.
- Final full Watch Debug gate passes **72 tests / 6 suites**, zero failures,
  in 17.039 seconds. `/tmp/ironroad-watch-phone-parity-watch-green.log` and
  `Test-IronroadWatch-2026.09.09_18-53-58-+0100.xcresult` in its DerivedData log
  directory. This includes the real settings adapter, scoped equipment reads,
  first-demand hub refresh, receipt recovery and per-skill presentation.
- The final affected iPhone/Shared gate passes **62 tests / 6 suites**, zero
  failures, covering automatic connection ownership, stored credentials, setup
  codes, notification installation/coordinator and scoped read snapshots.
  `/tmp/ironroad-watch-phone-parity-shared-green-2.log` and
  `Test-Ironroad-2026.09.09_18-59-39-+0100.xcresult`. The first build caught an
  iOS-only Objective-C reply block crossing into MainActor; a reviewed, single-use
  synchronized bridge fixes that boundary without weakening concurrency checks.
  The Watch preprocessed implementation is unchanged by that final iOS fix.
- Independent review found and verified repairs for a Watch revision being
  mistaken for phone freshness, legacy credentials being loaded after migration,
  held-reply ordering, the off-main callback, first gear loading and Home's
  canonical workout route. Equipment uses the existing `WatchScopedRead` owner;
  screens never introduce a second polling loop or cancel another screen's read.
- Source `56ddab9` builds as a signed combined iOS Simulator Release. Phone and
  embedded Watch signatures, matching versions, the independent Watch flag and
  both notification extensions' signatures/strict resource boundaries pass.
  `/tmp/ironroad-watch-phone-parity-release.json`, `.log` and
  `/tmp/ironroad-watch-phone-parity-extension-audit.log`. Project generation
  `--check` passes after the generated project was committed.

## Native transport and navigation proof

Actual paired Simulator Settings entry used the iPhone's production Paste and
Save controls. WatchConnectivity automatically delivered that new connection;
no Watch entry or injected Watch profile was used. The Watch loaded the fresh
workout `watch-native-5e87da86aaf543bba3ef720423485bcd`, total level 151. With the
paired phone shut down, native Refresh and Watch termination/relaunch each
advanced the scoped history cache timestamp while retaining that workout and
level. The read-only connection screen reports automatic iPhone configuration.
Evidence and capture hashes: `/tmp/ironroad-watch-auto-sync-proof-xbe4qd1m/receipt.json`.
Before local setup, the phone attempted its retained/default development world;
this proof does not claim zero external read attempts. No production write was
performed.

The 40 mm Watch then opened Home, Skills, Adventure Log, Quests, Inventory,
Worn Equipment, Settings, Results and Energy from the honeycomb and returned
with native Back. A diagonal pan exposed the fixed centre control, which
returned Home to the centre. First entry into Inventory and Equipment completed
real scoped reads of the QA server's empty ownership state without manual
refresh or fabricated gear. Home's latest workout opened its detail and the
canonical result (Chest 16, Back 29); the actual receipt changed unseen 1 to 0.
The phone stayed shut down. Native captures and the redacted gear-cache proof
are in `/tmp/ironroad-watch-phone-parity-gallery`.

The checked-in [gallery](../../../design/demos/watch-workout-style/index.html)
and its README label these native captures separately from small/wide/large-text
component exports from the passing Watch gate. They exclude the obsolete
Journey/manual-setup screens. This establishes Simulator behavior, not a physical
Watch, physical VoiceOver traversal or APNs delivery.

The roadmap is released at branch evidence and mirrored to master. The Claude
Artifact publisher is unavailable in this session; the Pages mirror is updated,
without claiming the separate Claude artifact was republished.
