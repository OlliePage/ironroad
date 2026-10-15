# Watch stat picker — PR #326

Authority: `docs/superpowers/specs/2026-10-05-nt-watch-stat-complications.md` and
Ollie's 15 October 2026 answers in the parent backlog session: add Hitpoints
and every existing resource stat to one configurable picker, retaining existing
complications and face configurations.

## Delivered behaviour

The configurable complication is labelled **Stats**. Power, Hitpoints, Energy
and Kinetics join Total level, Lowest skill and all fifteen skills. Power is
the default for a newly configured slot. Existing saved choices, widget kinds,
intent name, parameter name and raw identifiers remain unchanged; fixed Power,
Energy and Kinetics complications remain available.

The existing scoped readers supply Power and Kinetics; Energy remains the
phone-owned replica with its six-hour freshness window. Skill, Power, Kinetics
and Hitpoints use the existing one-hour clock. Energy debt uses the existing
red tint. Every accessory family uses the same resource art as the app.

Schema 3 adds the existing Watch character payload to the shared Keychain
snapshot. Schema 1 and 2 snapshots still decode; HP stays absent until the
Watch app publishes a character read. The publisher observes the same scoped
character model as the resource island, reloads the configurable widget when
resources change, and publishes the server's `sampledAt`. No new endpoint or
extension request is needed. An unresolved fight's unknown current HP clears
the old number; actual zero HP is displayed as zero. No value is fabricated
from seed skills or from a different connection.

The Skills deep link and stable identifiers are retained. Opening the app once
after updating publishes its existing reads; Watch Settings explains the picker.

## Verification

- Initial choices regression: behavioural RED (missing four cases), then GREEN.
- Skill-only resource guard: behavioural RED (four fabricated lowest-skill
  readings), then GREEN after returning nil for resource choices.
- Nine focused host tests link the production Core/support source: schema 1/2,
  round trip and validation, zero/unknown/stale HP, six-hour Energy, parity with
  existing readers, fresh canonical Power and held-response/account isolation.
- Watch app, extension and tests: generic arm64 `build-for-testing` passed.
- `python3 tools/art/validate_art.py`: all rows pass. HP artwork is an exact
  copy of the existing resource-island imageset; hashes are recorded below.
- `git diff --check` and project-plist validation pass.
- Dedicated Apple Watch Series 11 simulator, watchOS 26.5: **41 tests passed,
  zero failures**, across WatchComplicationTests, WatchSkillComplicationTests
  and WatchStatComplicationTests. Saved intent metadata, art in the extension,
  HP publishing/unknown/reload, all existing complication regressions and new
  stat source tests pass. The parameterised legacy-formula test runs twice.
- Rendered family sheets are retained as `sheet-colour.png`, `sheet-tinted.png`
  and `sheet-always-on.png`, with verified hashes in `render-sha256.json`.
  These are real SwiftUI renders, not a physical face-editor capture.
- Full repository Swift suite: not run by this worker; no scoring, server,
  workout, Health or ledger source changed. Native tests and focused data tests
  are separate evidence.

## Remaining acceptance

Inspect the rendered family sheets (including debt and unknown readings) and
face editor, then place several different Stats choices on a physical Watch.
Watch scheduling is system-owned; a complication is a last-known reading, not
a live HP display. No TestFlight upload, physical install or deployment is
claimed. The parent controller owns roadmap release/publication.

## Resource receipt

Builds, package checkouts, focused source-link harness, logs and test result
bundle: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/nt-watch-stat-complications`.
Build/cache directories are Time Machine excluded; the worktree is retained.
External volume UUID was verified before writes. Generic builds briefly measured
38 GiB DerivedData; after the runtime build it measured 783 MiB, plus 757 MiB
packages and 193 MiB focused output. Necessary internal simulator data uses the
parent's dedicated supported system pair: Watch `28152DCF-C105-4023-9EBB-4CE94ED9EA98`
(1.2 GiB), companion `3C7E570E-2001-4611-A247-A5455C4BF0C9` (2.0 GiB). After testing,
internal free space was 99 GiB and external free space 952 GiB. Root retains this
pair for follow-up/acceptance; this worker did not delete or shut it down.
No other task's simulator, worktree or data was changed. Exact final sizes,
runtime logs and simulator retention are recorded in the owning run ledger.
