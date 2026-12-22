# Watch stat picker — PR #326

> **Update, 22 December 2026.** Finished on PR #426, which contains this branch. What changed
> after the notes below were written:
>
> - **Hitpoints reads its own number** from the server, as Power does, so its slot no longer
>   shows the old-reading clock an hour after the Watch app was last open. It keeps the last
>   number offline, and an open fight still shows a dash.
> - **Power, Energy and Kinetics** picked from Stats use the drawing and the link of their own
>   complications: Kinetics is the struck coin, Power has no bar, and a tap opens that stat.
> - **The heart's black background is gone.** It showed as a square on tinted faces.
> - **A new Stats slot still starts on Total level**, not Power. Power has its own complication,
>   and leaving the default alone means a slot placed earlier cannot change.
> - **Before watchOS 26** the presets keep their old order, with Hitpoints added at the end.
>
> The sample sheets here show the 15 October drawing and need redrawing on a Mac. The tinted
> sheet does show every number and bar; the note below that says otherwise is wrong. The Always
> On sheet is the same picture as the tinted one, so Always On has not been shown separately.
> Fourteen data tests pass on Linux. The Watch app, its extension and the native tests have not
> been built since these changes.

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

## Physical picker correction

A signed development candidate from `5bee48b5` was installed as an update on
an iPhone 17 Pro (iOS 27.0.1) and Apple Watch Ultra (watchOS 26.6). Both apps
launched with their existing data; direct physical captures are retained in
the private run below. No uninstall, account switch, gameplay, upload or
deployment was performed. The original active face was preserved.

The actual iPhone Watch face editor offered the three fixed kinds and only
the first fifteen configurable presets, ending at Conditioning. Hitpoints,
the appended resource presets, Flexibility and Prayer were absent. This is
an observed result on this pair, not a claimed documented limit on every OS.
It blocks the original candidate's face acceptance.

The original provider incorrectly assumed watchOS had no configuration UI.
Apple's [watchOS 26 guidance](https://developer.apple.com/videos/play/wwdc2025/334/)
and [configurable widget contract](https://developer.apple.com/documentation/widgetkit/making-a-configurable-widget)
require an empty recommendations array to enable native parameter selection
on watchOS 26 and later. The correction uses that route; earlier systems keep
the existing presets. Saved widget kind, intent, parameter and case identifiers
remain unchanged, as does the default Power choice. The earlier-OS face editor
has not been physically qualified and its complete preset coverage is not claimed.

The availability-policy regression failed with the old behavior (one test,
two expected failures), then all ten focused production-source data tests
passed after the correction. A deprecated build-system invocation built the
tests without executing them; only the subsequent Swift Testing run counts.
The corrected signed candidate at `82e61423` passed a fresh combined generic
iOS build including the embedded Watch app and extension. Its iPhone and Watch
source revision stamps match that commit; all three bundles passed strict
signature verification. Both installed as normal updates, and the Watch
launched and was captured with its existing data. A fresh repeat of the ten
focused tests passed. The corrected physical picker repeat remains pending.

Private device receipts/captures, signing/source hashes and logs:
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/nt-watch-stat-complications/physical-20261015`.

## Remaining acceptance

The full-colour family sheet was visually inspected: resource values, debt,
four-digit total and unavailable marker are readable. The tinted and Always On
sheets show the icon artwork but lose most numeric, inline and progress
content against black; the two files have identical hashes. This is an
ImageRenderer observation, not a proven physical WidgetKit defect. Apple
[documents host tinting of primary and accent groups](https://developer.apple.com/documentation/widgetkit/optimizing-your-widget-for-accented-rendering-mode-and-liquid-glass);
the real face must still prove readability in those modes. Existing pixel
difference tests do not by themselves prove readable values.

Inspect the face editor, then place several different Stats choices on a
physical Watch and review full-colour, tinted and Always On readability.
Watch scheduling is system-owned; a complication is a last-known reading, not
a live HP display. The physical update installation above is proved; no TestFlight upload or
deployment is claimed. The parent controller owns roadmap release/publication.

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
