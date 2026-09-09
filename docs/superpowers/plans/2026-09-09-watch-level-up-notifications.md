# [Size M] Watch parchment level-ups and notification artwork

**Node:** `nt-watch-level-up-surfaces`. **Branch:** `codex/watch-progression-receipts`.
**Date:** 2026-09-09. **Source checkpoint:** `d10f19a`.
**State:** message-only and fallback-art signed tests, actual native captures and
generic Watch Release passed on this branch.

This is the Watch implementation of the
[notification channel work order](2026-09-09-level-up-notification-channels.md),
building on the [canonical Watch receipt](2026-09-09-watch-progression-receipts.md).
The final user instructions supersede the earlier combined summary artwork and
the custom Watch Continue/Skip controls:
each raised skill gets one congratulations showing its final level. A recorded
Chest increase from 1 to 30 produces one page saying “Your Chest level is now 30.”
Other raised skills have their own cards in the standard scroll view. There is no
intermediate-level sequence, jump count, XP total, combined headline, page/date
footer or custom button on the celebration paper. Native dismissal closes it.

## Contract and ownership

The Watch uses `LevelUpNotificationContent.notices(for:)` from the shared Core
contract. Schema-2 receipts select actual positive changes in their frozen current
Stats snapshot, including collateral gains; schema-1 receipts use their frozen
award rows. Neither path recomputes levels from XP. Corrections, unchanged levels
and decreases never produce a celebration page.

The page uses the shared `LevelUpParchment`, bundled pixel skill art and Watch
typography. Its primary sentence fits the 40 mm screen. All raised-skill cards and
the complete receipt exist in a standard scroll view, with no paging or reveal
state. Raw workout XP, signed current Stats, neutral correction facts and the
stored View levels action remain in the receipt below the cards. The sheet's
normal close control dismisses it. Reduce Motion sees the same static content.

The accepted presentation still captures its UUID, connection generation and
immutable receipt. Same-ID content updates replace displayed immutable facts
without a timer or a hidden reveal state. Corrections never have congratulation
cards. The existing canonical render boundary alone creates seen intent; existing
haptics still use actual recorded increases. Stored action routing continues to
reject retired presentation identities.

The category-matched `WKNotificationScene` uses
`WatchLevelUpNotificationController` and the strict Core preview parser. It shows
one bounded, frozen per-skill notice with local art. The version marker, skill
token, final level and `notification_id` must match the parent event contract.
Old aggregate or malformed metadata falls back to ordinary bounded text. The
scene has no canonical fetch, receipt, haptic or seen dependency. The level-up
category has no custom action button. The ordinary notification response retains
the parent event ID and existing canonical fetch route, while native dismiss is
ignored; distinct per-skill notification IDs do not create duplicate receipts.

Tesla owns only Watch production files, their existing tests and this work order.
Lovelace owns Shared paper/art resources and generated project registration.
Noether owns Core notices, APNs payloads, per-skill delivery and fixtures. Root owns
integration, roadmap publication, PR and deployment. No Apple portal, production
server or physical notification registration was changed here.

## Mini tasks

- [x] Claim and publish `nt-watch-level-up-surfaces` before source changes.
- [x] Prove old Watch beats miss the required per-skill/Reduce Motion intro.
- [x] Implement the initial captured-identity sequence and compact paper.
- [x] Preserve canonical receipt, correction, seen, haptic and Skills routing.
- [x] Add the native category scene, strict preview and ordinary-text fallback.
- [x] Correct the actual smallest-screen layout after a rendered viewport failure.
- [x] Amend canonical/native copy to one final-level sentence per raised skill.
- [x] Gate large jumps, same-ID upgrades, held controls and native isolation.
- [x] Run the signed suite and Release compile for the per-skill checkpoint.
- [x] Replace the now-superseded paging UI/state with message-only scroll cards;
  remove the level-up category's custom action and obsolete control tests.
- [x] Run the amended signed suite and capture the real message-only sheet and
  separate native notices; prove the ordinary native tap enters the result route.
- [x] Complete the amended generic Watch Release compile.
- [x] Qualify the later user-requested skill icon in the connection/offline/not-found
  fallback, including strict invalid/legacy handling and actual native-tap capture.
- [ ] Integrate the phone-owned final asset/project checkpoint and verify actual
  Watch build inputs at the integrated revision.
- [ ] Root review/release of the branch node after final integrated evidence.
- [ ] Physical phone/Watch permission, APNs and closed-app delivery proof under the
  operator release work order. Simulator injection does not satisfy this item.

## Runtime evidence

The signed command uses `IronroadWatch`, a dedicated Watch Simulator and
`/tmp/ironroad-watch-progression-derived-data`, with `-jobs 1`, parallel testing
disabled and one test destination. The 40 mm session-owned Watch is
`68EED94E-0457-4AC3-9851-90FACB9EA0A0`, paired with disposable companion
`F97DC386-DF5E-4A54-B2CD-0B5C398CB437`. The original dedicated 46 mm pair is kept
shut down while testing the small pair. No personal Simulator/profile is used.

| Checkpoint | Evidence | Result |
|---|---|---|
| Test-only `7696da6` against old Watch behavior | `/tmp/ironroad-watch-parchment-red.log` | 11 tests / 1 suite, 6 real issues in the two new per-skill/Reduce Motion tests; exit 65 |
| Initial implementation `6dee2b0` | `/tmp/ironroad-watch-parchment-green.log` | 40 tests / 3 suites, exit 0; actual 46 mm viewport exposed the new-level fact below the fold |
| Viewport fix `fbd34f9` | `/tmp/ironroad-watch-parchment-small-green.log` | 40 tests / 3 suites, exit 0; actual 40 mm primary facts and both controls visible |
| Final-level-only expectation against old jump copy | `/tmp/ironroad-watch-final-level-copy-red2.log` | 6 tests / 1 suite, 2 real copy failures; exit 65 |
| Shared final-level source `fe2fd86` | `/tmp/ironroad-watch-final-level-green.log` | 41 tests / 3 suites, exit 0; actual Chest 30 sheet still had the now-rejected custom controls |
| Release at `fe2fd86` | `/tmp/ironroad-watch-final-level-release.log` | Generic Watch Simulator Release build succeeded; superseded by the message-only amendment |
| No-custom-action test `99b0abd` | `/tmp/ironroad-watch-message-only-red.log` | 24 tests / 1 suite, 2 real failures: the old level-up category still declared View levels / Open; exit 65 |
| Old actual card against the new no-chrome requirement | `/tmp/ironroad-watch-message-only-visual-red.log` | Exact OCR rejected the visible page footer, Skip and Continue; exit 1 |
| Amended ownership regression | `/tmp/ironroad-watch-message-only-green2.log` | 36 tests / 3 suites, 2 real failures: an old same-ID canonical render could acknowledge after its immutable content changed |
| Final `544f63c` including full-content ownership fix | `/tmp/ironroad-watch-message-only-final-tests2.log` | 36 tests / 3 suites, no skips, exit 0 |
| Final generic Watch Simulator Release | `/tmp/ironroad-watch-message-only-release.log` | `IronroadWatch`, Release, generic Watch Simulator destination, jobs 1, `CODE_SIGNING_ALLOWED=NO`; build succeeded, exit 0 |

Per-skill signed result bundle before the message-only amendment:
`/tmp/ironroad-watch-progression-derived-data/Logs/Test/Test-IronroadWatch-2026.09.09_14-35-34-+0100.xcresult`.
The test host actually mounts the application sheet and waits for its captured
canonical render acknowledgement. `/tmp/ironroad-watch-final-chest30.png` is an
unmodified 324×394 screenshot of that real 40 mm app sheet. It shows the full
Congratulations/final-level sentence and both controls. The attempted external AX
Continue driver saw the underlying launcher instead of the sheet and is not
counted as interaction proof. Signed reducer/ownership controls did execute.

The overly narrow filter in `/tmp/ironroad-watch-final-level-copy-red.log` selected
zero tests. It is excluded from all evidence. The successful, nonzero suite rerun
is the `red2` entry above. Component ImageRenderer exports at 162/198-point widths
also exercise local artwork and larger text; they are supplemental to real scene
captures and are not represented as native notification execution.

Historical screenshots containing “3 levels gained” or the combined native summary
were useful viewport/scene diagnostics but are superseded by the final user
instruction. They are not the final design.

### Final message-only evidence

The final signed bundle is
`/tmp/ironroad-watch-progression-derived-data/Logs/Test/Test-IronroadWatch-2026.09.09_14-57-54-+0100.xcresult`.
The suite has seven facts tests, 24 notification-coordinator tests and five
message/preview tests. The reduced count retires obsolete paging behavior; it
does not skip those tests or weaken their former expectations. Static cards,
raw/current Stats separation, zero/decreased/correction exclusions, same-ID
upgrades, stale content/scope, uncertain seen retry and real app-sheet rendering
remain covered. `didRenderCanonical` and stored actions now both use the existing
full accepted-content/UUID/generation guard. Its previous UUID-only acceptance
was the real two-assertion regression above.

Two intermediate attempts are excluded from behavioral evidence: an export tried
to assign SwiftUI's read-only Reduce Motion environment key (removed in `92873c7`),
and a new assertion incorrectly expected View levels from a fixture whose stored
action is View workout (corrected in `544f63c`). The production fix preserves the
stored action and does not derive a new one from current level gains. The final
screen has no animation, timer or paging state under any motion setting.

All images below are unmodified actual Simulator screenshots:

- `/tmp/ironroad-watch-message-only-small-live.png` and
  `/tmp/ironroad-watch-message-only-final-small-live.png`: the real 40 mm app sheet,
  with separate Chest 30 and Triceps 12 cards and the normal close control. The
  final full-content guard changes no layout. Root independently inspected and
  approved this removal of controls. The exact no-chrome check passed in
  `/tmp/ironroad-watch-message-only-visual-green.json`.
- `/tmp/ironroad-watch-message-only-native-chest30.png`: actual category-matched
  system long look, strict per-skill fixture, no custom category action.
- `/tmp/ironroad-watch-message-only-native-triceps2.png`: a distinct native notice
  for Triceps 2 with its own art and final-level sentence, sharing the canonical
  parent workout ID. Native notification injection while the Watch was in its app
  grid did not produce a visible long look; the successful capture was made from
  the watch face after visibly waiting for native presentation.
- `/tmp/ironroad-watch-message-only-native-default-open.png`: tapping the ordinary
  native notification header opens the real connection-required result screen
  with the same frozen Chest notice. This disposable Watch has no server profile;
  the result is the expected canonical-route fallback, not a successful canonical
  server fetch. That path creates no canonical render/seen intent. The separate
  signed fake-client test proves canonical fetch only occurs on the app route and
  seen only after its captured render.

`/tmp/ironroad-watch-message-only-components/manifest.json` lists five actual
SwiftUI component exports at 162/198-point widths and larger text. These show
uncropped paper/art/text and complement the real 40 mm captures; they are not
represented as full native 46 mm notification screenshots. The existing dedicated
46 mm pair remains available for a later integrated capture if required.

### Follow-up: keep the known skill icon in a noncanonical fallback

After viewing the actual default-tap screenshot, Ollie asked for the skill icon
instead of the generic book on the connection-required result. Source `d10f19a`
uses the existing strict Core preview parser on original, untruncated APS fields,
then retains only its known skill hint in `WatchNotificationEnvelope`. The same
existing icon component now renders that hint for missing-client, transport-error
and not-found fallbacks. Legacy/malformed/oversized input keeps the generic book.
The hint supplies no current Stats, canonical XP, haptic or seen authority.

The meaningful RED at `f68e03f` exercised the actual fallback icon component:
`/tmp/ironroad-watch-fallback-skill-art-red.log` ran six tests in one suite with
two expected failures, exit 65. A valid Chest preview still selected the book and
rendered identical pixels to rejected metadata. Additional tests cover all three
noncanonical paths and require no seen/haptic mutation.

Final source `d10f19a` passed **38 tests in three suites**, no skips, exit 0 in
`/tmp/ironroad-watch-fallback-skill-art-green.log`. Its signed bundle is
`/tmp/ironroad-watch-progression-derived-data/Logs/Test/Test-IronroadWatch-2026.09.09_15-13-42-+0100.xcresult`.
Generic Watch Simulator Release also passed, exit 0, with the same command/settings
as above in `/tmp/ironroad-watch-fallback-skill-art-release.log`.

`/tmp/ironroad-watch-fallback-chest30-native-open.png` is the revised unmodified
40 mm screenshot after injecting the strict Chest 30 fixture and tapping the
ordinary native notification header. It visibly uses Chest art above the original
congratulations/final-level copy and the expected connection-required message.
The first capture attempt encountered a Simulator window-readiness race before
injecting anything; a bounded readiness wait then produced the real capture.
The earlier book screenshot remains historical route proof, not final artwork.

## HANDOFF NOTES

The previous source is reviewable at `fe2fd86`; root independently read its
canonical selection, captured ownership and native fallback and integrated it.
Its 41-test gate is historical evidence, not the final message-only gate. The message-only
source is `5949bc5` plus test correction `92873c7`, accepted-content fix `12e3ea6`
and exact stored-action test `544f63c`; the later fallback artwork adds `f68e03f`
and `d10f19a`. Root independently reviewed the message-only
source and approved both actual small Watch and native Triceps captures. Core notice
checkpoint `675836e` is included as `e82ca0e`. Shared paper checkpoint `5c56913` is
included as `3f44cee`; Lovelace registered the three new Watch source files in
`7227829`. The final shared asset catalog/project integration still belongs to
Lovelace/root and needs an integrated compile if those inputs change.

At this component checkpoint the Watch receipt retry state remains in memory,
as documented in the prior work order. Ollie's subsequent
[independent Watch amendment](2026-09-09-independent-watch-workouts.md) now owns
native setup/recovery and durable Watch receipt retry; that work remains active.
It supersedes the phone-directed fallback copy visible in this component's
historical screenshots. This notification component is branch-qualified, not a
claim that the complete independent Watch experience is ready. Physical
VoiceOver, haptic feel, APNs permission/token delivery and paired-device routing
remain operator evidence; Simulator captures prove local rendering and routing.
