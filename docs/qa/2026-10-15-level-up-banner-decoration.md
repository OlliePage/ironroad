# Phone level-up banner decoration — 15 October 2026

Status: **source checkpoint, before native qualification**. Swift syntax,
art, brand and whitespace checks pass. Native type checking/build-for-testing,
focused test execution and component captures are pending the controller's
reserved build/simulator leases. No BFT, test or runtime pass is claimed.

## Approved appearance and source boundary

Current AD-043 and the [owner-approved specification](../superpowers/specs/2026-10-03-celebrations-design.md)
select the existing [02b banner](../../design/concepts/celebrations/2026-10-03/02b-medium-level-up-banner.png)
and its [exact prompt](../../design/concepts/celebrations/2026-10-03/02b-medium-level-up-banner.prompt.txt).
The implementation uses the same parchment strip, current skill/Power icon
and canonical title/final-level copy. A thin gold ring fills around the icon,
short stepped pixel rays appear above the strip and three small sparks sit
at the right. No bitmap is generated, copied or added.

Only [PhoneOutcomeBanner](../../Apps/iOS/PhoneOutcomeBanner.swift) opts into the
decoration. The shared `LevelUpNotice`, Notification/Watch notices, outcome
queue and `PhoneLevelUpSequence` remain unchanged. The open/dismiss callbacks,
canonical render acknowledgement, XP, haptics and sound are unchanged. The
15 October visible release note describes only this decoration.

The timeline runs for 1.1 seconds and then pauses with a filled ring; the
rays and sparks disappear. It is keyed by the actual canonical Page, whose
equality includes recorded facts and presentation/account identity. Per-run
tokens reject stale completion/cancellation after a page change. Disappearance
invalidates the run immediately. Decorative layers do not receive touches or
change the parchment's layout. No continuous effect or accessibility variant
is added. Character/pet scenes, return/welcome art and game activation are
outside this slice.

## Verification at the source checkpoint

- Clean claimed worktree: `nt-level-up-banner-decoration`, branch
  `codex/level-up-banner-decoration-20261015`, base
  `cc89847f38a59900a34a6bee3e8b0462ebb89515`.
- Reviewed the actual 02b image and original prompt alongside AD-043 and the
  current visual standard. Prompt metadata is retained as historical text;
  the later owner choice in the specification controls selection.
- Swift 6 parser passed the modified production view and new test file.
  Parsing is syntax evidence, not native compilation or type checking.
- Art validator passed; brand checker passed; local receipt links and
  `git diff --check` passed. Project regenerated using the supported pinned
  `scripts/regenerate-project.sh`, not hand edited.
- [Focused tests](../../AppsTests/iOS/PhoneLevelUpBannerDecorationTests.swift)
  were authored before the production change. Three narrow cases cover the
  finite effect and stale/cancelled runs using actual sequence Pages, including
  same-event canonical upgrades and account/render identity changes. One
  component test prepares peak/rest captures of the real parchment with exact
  canonical copy. Execution remains pending the native lease.
- Reuse `PhoneLevelUpSequenceTests` and the actual banner tests in
  `PhoneLevelUpNotificationPresentationTests` for sequencing, real dynamic
  copy/icons, dismissals, acknowledgement and queued-event boundaries. No
  full-suite or broad drawing-constant harness is required for this reversible
  decoration.

## Native/runtime next checks and resources

The controller schedules native compilation after history's final BFT and
the existing shared simulator after history and rosette. Do not start another
simulator or Watch. Generic iOS BFT must use external DerivedData and package
paths, jobs 2, driver batch count 2 and compilation cache disabled. Focused
native tests/captures need the explicit simulator lease before execution.
Visually compare the peak/rest images against 02b: same parchment/icon/copy,
visible thin ring, short stepped top rays, few right sparks, no clipping or
blocked actions. Capture the actual sequenced banner and retain account/row
replacement and acknowledgement regression evidence separately from visual
acceptance. Physical devices remain deferred.

The resumed qualification also includes
`testForegroundDecorationSettlesOverTheRealHomeAndKeepsQueuedReceipts`.
It hosts the actual `PhoneRootScreen` with its production inbox, receives a
canonical foreground outcome after the Home reveal, captures the live effect
and its resting state, and checks that completion leaves the receipt visible.
A queued workout must appear only after explicit dismissal; a stale prior
dismissal cannot consume it, and the normal inbox selection opens its canonical
detail. Only the external receipt transport is faked. This is hosted integration
coverage; it does not claim an actual screen tap. The existing banner and
sequence tests cover per-skill dismissal and stale page/account boundaries.
The root-overlay captures must specifically check rays drawn above the banner
against the real top safe area; standalone component captures cannot prove that.
This new definition has passed Swift parsing but has not yet been compiled or
executed. No source behaviour change was needed during read-only review.

Storage preflight verified writable SSD UUID
`74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`; measured free space was
931,145,875,456 bytes externally and 33,923,944,448 bytes internally.
Task scratch is
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/nt-level-up-banner-decoration`;
the syntax check names its external ModuleCache path and writes no build
products. No new dependency environment, native build or media output exists
at this checkpoint. Root owns leases, final review, graph, push, PR and merge.
