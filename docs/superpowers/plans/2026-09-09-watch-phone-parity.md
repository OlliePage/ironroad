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
  existing app-write contract. Quests has the same availability as iPhone; do not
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
- [ ] Geometry tests prove added cells retain complete seams and reachability;
  the centre control remains fixed while the honeycomb scrolls, and each cell
  can pan into the unobstructed centre.
- [ ] Native small Watch: all destinations/Back, pan and centre action, gear
  state, readable unavailable Quests, no Journey and no credential-entry fields.
- [ ] Paired configuration delivery is exercised where the available Simulator
  transport supports it; distinguish adapter/model tests from actual WC transport.
  After sync, direct reads and cached state still work without the companion.
- [ ] Final affected Shared/Watch tests, signed combined Release and resource/
  signature/project checks pass; update screenshots, handover, PR and roadmap.

The existing per-skill congratulations and durable XP/seen identities are
unchanged. Production deployment, physical APNs and the existing calibration
owner decision remain separate gates.

## Qualification record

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

Native paired transfer, the signed combined Release
and refreshed gallery are recorded below when their evidence completes.
