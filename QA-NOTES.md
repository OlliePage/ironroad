# TestFlight interface tidy-ups

Roadmap: `ui-testflight-small-fixes`. User approved screenshot mockups, then explicitly requested implementation on 7 October 2026.

## Changes

- Removed the iPhone Found equipment catalogue and its inventory/workout entry points. Individual equipment notifications still open their reward detail; server rewards and Watch discovery remain unchanged.
- Kept currency artwork horizontally centred. Ordinary collisions reserve space below the count; extremely short slots retain at least half-size art with a dark count backing.
- Moved Sleep recovery, Mindfulness and Pause decay onto Settings. Existing store bindings, Health access, allowance, status, errors and saving behavior remain. Optional explanations are inline disclosures. Body weight, cardio inputs and notification preferences retain their pages.
- Home omits the settled immediate-award headline and repeated sentence. Energy cost, pending processing, provisional evidence and applied adjustments remain.

## Evidence and scope

Private run: `ironroad-20261007-chat-01a11674`. Raw comments, screenshots and tester details remain outside Git. Affected reports are build 3574 (copy/settings) and 3579 (inventory). Evidence hashes use the collector canonical-content SHA-256; original attachments are preserved privately.

- `testflight:local-apple:6817876444:AK_7tG4NpmltEgYjqzH8vcc` — `5ed6189d4fc6b07329fe540d11fa5f95208def310b25a599c3157725aa6695aa`
- `testflight:local-apple:6817876444:AGTORtuMNKu3XSnO1EfN214` — `3371f3b93f63b3969628a2e4a8848bc3c9c00b60d20d0fbe16fcf18686d17ab4`
- `testflight:local-apple:6817876444:ANwo3EFJyE4sSNwVvqZ2w0I` — `57938b02b08c93e9e225268423fe6413cf0f7ff02ce8b55ddd502e7b39f15812`
- `testflight:local-apple:6817876444:AAObuYeSoj_DkJNERhb8gNU` — `ae2130c7ddd3c48bea83ccbc3bec9f8596c854defb14e5779229e1f400e4078a`
- `testflight:local-apple:6817876444:AORm3JFa_gtOfntmRWPmd8A` — `36c7d7b590c0c1f4ef99d1e544ccf5b72a3ee93b1c9adc742f040d77f9c4c6f9`

## Verification

- Full Swift package suite: 3,800 tests passed after removing stale typography exceptions and reusing the shared settings label. Initial run failed the typography guard; corrected without adding exceptions.
- Pouch regression harness: expected centre failures before fix, then 88 layout combinations passed, including narrow Watch slots.
- Art validator and diff whitespace checks passed.
- Signed iOS simulator build-for-testing passed. Selected native run passed 12 Energy forecast tests and 4 UI tests: direct rewards (six fixtures plus Equip/Keep), inventory, inline Settings, and pause/resume round trip. Xcode exited 0 with TEST EXECUTE SUCCEEDED.
- Initial pause checks failed because the old navigation helper tapped a clipped switch and then scrolled past it. Short directional drags now require the complete switch frame inside the visible viewport; the full pause/resume flow passed twice.
- Final result bundle: `native-final.xcresult`; full command/output in `native-final.log` in owned scratch. Xcode's post-test simctl diagnostic collection stalled; stopping this run's diagnostic child let the complete test result bundle finalise. Test assertions were not bypassed.
- Actual native Inventory and both Settings captures reviewed; centred pouch/count and wrapped labels are legible. The strengthened full-visibility Settings check passed in a separate completed run (`settings-final.log`, `settings-final.xcresult`). Exported images live under scratch `captures/`; mockup images are separate.
- Independent review found ownership-dependent acknowledgement wording on old rewards; changed to neutral “Reward recorded”.

## Qualification and storage

No merge, deployment, TestFlight upload or feedback deletion. Physical-device/paired-Watch acceptance is pending. Build scratch and worktree are on verified SSD; dedicated temporary simulator is internal under the standing storage permission. Scratch retains logs and result bundles for review. External scratch measured 5.9 GiB before final capture build. Dedicated simulator data measured 2.6 GiB internally. Temporary xcresult staging under `/tmp/ironroad-tidy-*.xcresult` was necessary for reliable result collection; bundles are copied and SHA-256 checked on SSD before removing temporary originals. Only this run's simulator and temporary files are eligible for cleanup. Internal free space remained above 80 GiB; external above 380 GiB at final verification.

Roadmap claim reached master and public Pages via the supported HTTPS mirror override. The legacy Claude artifact publisher is unavailable in this session; no artifact publication claimed.

## Concise Energy deadline receipt — 15 October 2026

Owner decision: use **“Energy timed out. Full XP.”** for the existing proven
`readingDeadlinePassed` settlement only. The saved outcome must validate and be
`neutralUnavailable` with `energyEvidence` policy and no evidence source.
Pending processing copy, other/unknown metadata and invalid outcomes keep their
existing presentation. No XP, payload/schema, server or historical-data changes.
Root recorded the two regression tests' RED (one expected nil explanation).
Focused package/persistence GREEN passed 11 tests across two suites in 0.100 s.
Art/branding/diff receipts are retained in external
`Scratch/ironroad/sh-energy-deadline-copy`. Root owns review/integration/shipping;
no native/device, production action or feedback deletion is part of this change.


## PR411 approved rosette final qualification — 15 October 2026

- Exact approved art is enabled; no XP/rule/schema changes. Source `87470f32`
  preserves protected receipt XP while classifying only identical live source
  facts as current. Explicit original/edited/removed/account boundaries remain.
- Full host: 4,169 tests / 492 suites pass. Native regressions: 28/28 pass;
  complete 1,676-file Apps/AppsTests/Core/project blob identity and 566 actual
  source SHA256 pins justify reuse. Final signed BFT `2eed0ff4` passes.
- Actual normal HTTPS Connection/Keychain/Log list/detail/cold re-entry UI passes
  one test. Readback preserves 436.40997035402467 XP, one 80→90 best, and frozen
  explicit original without best evidence. Root viewed/accepted actual captures
  and hosted finite sweep frames. Five exact PNGs total 4,551,886 bytes.
- [Final source/runtime evidence](docs/operations/2026-10-15-personal-best-presentation.md)
  and [capture manifest](docs/operations/captures/2026-10-15-personal-best/manifest.json)
  retain provenance and historic REDs separately. Private keys/codes/DB/raw typing
  results remain in owning external Scratch, never Git.
- Own server stopped exit 0; own guards/build/tests complete; leased simulator
  handed to root verified Shutdown with 80.1 GiB internal free. No further device
  use by this worker. Root owns graph/push/merge; physical/Watch/welcome/deployment
  remain deferred. No feedback deletion.

## Two additional approved lift pictures - source preparation, 19 October 2026

**Historical source-preparation state on 19 October: UNRUN / UNQUALIFIED.** Superseded by the 25 October qualification below. This was test and plan source only. No pair
integration, asset export, generator/import, host/native test, build, runtime
capture, commit or release was performed by this delegated writer.

- Authority: direct owner selection of L01 Calf Press (`91237BDD`) and L02
  Deadlift High Pull (`FA5D0DE1`), bound to exact images in the external
  `owner-art-review-decisions-20261019.json` receipt. Selection includes the
  presented L02 frontal-camera caveat; it is not native/runtime qualification.
- Added a separate dated pair set and two positive coverage/gap tests in
  `ApprovedHeldLiftArtworkTests.swift`. They exercise real shared coverage,
  `needsArtwork`, deliberate exclusions and the actual gap file. They are
  authored but have **not run RED**. Both must actually fail for the intended
  missing coverage/stale gaps before any production mapping, asset or gap edit.
- Original twelve-value approval set and its two positive tests remain intact.
  The historical pre-change test-file SHA256 is
  `967a6c9e0dfddc544a1bf6e64cac11e6bba9348a3558cf5ac64c7ea3d7a56a48`;
  original PR418 evidence remains dated historical proof. Exactly the approved
  pair leaves the test's `stillHeld` set, not the production gap file.
- Eight H neighbours retain negative coverage/gap tests despite visual owner
  approval. Their failed mechanical gates remain; no runtime adoption or
  acceptance waiver is inferred.
- Finite continuation: `docs/superpowers/plans/2026-10-19-approved-two-lift-art.md`.
  Reuse existing PR418 exports/proof screens. Future proof requires eight Phone
  originals (both workout/detail pairs plus Calf Press Log/record and skill/record)
  and four Watch workout-row/detail originals. High Pull receives no invented
  lifting skill/Log route. All original captures and source/runtime gates remain
  pending, including independent review.
- Root's receipt is
  `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/pr-remaining-20261015/overnight/approved-two-lifts-continuation-20261019.json`,
  run `8c00f7a4-77fd-4b1f-84fe-0c692eff3c1e`. Root owns lease/resource metadata,
  qualified common-control execution and all Git/graph/integration actions.
  Fake-backend control results are not actual reader/live cleanup qualification;
  the known Swift child process-group issue must be proven resolved before launch.
- This writer touched only the three delegated source paths, within 32 KiB
  additional source. No simulator, environment, cache, build binary, test output
  or source copy was created; no disposable runtime resource needs cleanup here.
  Unique unmerged source stays with root for the next authorised phase.


## Approved pair qualification — 25 October 2026

The exact L01 Calf Press and L02 Deadlift High Pull selections are integrated and
locally qualified for the specified Phone and paired-Watch simulator routes.
AD-046 remains the owner selection authority. H01–H08 and every parked scene,
welcome and character decision retain their existing holds.

- Actual product RED: `approved-two-lift-host-red-06-io-isolated`, run
  `b71a3e66-c876-4ea5-8461-e4b288f289bb`: five tests, the two intended positive
  failures, three passes, common CLEANED. Earlier control/setup failures are
  preserved separately and do not establish product RED.
- Deterministic two-PNG source export, source/export visual review, focused
  five-test GREEN and six source checks passed with clean owned-resource
  teardown. These unchanged proofs are reused, including art/brand validation
  and supported project regeneration. No old PR418/415/421 pipeline was rerun.
- Full host on complete freeze03: run `528fea55-4a33-4d21-b0ec-917bcc01181b`,
  **4,190 tests / 495 suites PASS**, before/after identical, common CLEANED,
  no cleanup/evidence/control errors or overruns. Independent review verified
  all 420 recorded PIDs, 301 groups and four leased paths absent.
- Phone: run `33b92fdb-3c42-4c60-8514-28b18ecc308f`, three bundle tests and two UI
  methods PASS, both installed catalogue assets verified, eight original
  1206×2622 PNGs reviewed by root and an independent reviewer. The original
  freeze02 binding remains intact. The sole freeze03 change is the Watch
  capture test; every other 6,831 entry matches, including Phone/product bytes.
- Watch: run `895897df-fe2a-431c-9230-7eb9fd70d709`, one control method followed
  by one artwork method PASS, both compiled assets verified. Root and an
  independent reviewer inspected all six original 324×394 PNGs: two complementary
  level-up control scroll states and four selected-art row/detail captures.
  The complete High Pull title is now clear of the native navigation fade.
  Each row used one bounded positioning gesture and two matching geometry
  samples. Common CLEANED; independent review verified all 200 recorded PIDs,
  119 groups, ten paths, both profiles, the pair and 13 leases reconciled.
- The previous Watch02 mechanical PASS/static visual HOLD is retained as dated
  evidence. Its screen-only containment check admitted a row under the native
  navigation fade. The correction changes only capture-test positioning and
  raw geometry provenance; artwork, shipping layout and fixture bytes are intact.
- Owner-approved runner bounds are 512 cumulative groups and 32,400 seconds of
  operational cleanup allowance, independently qualified before actual use.
  Two jobs, 4,096 identities, 2 MiB receipt, 0.5-second transition pool and all
  storage/memory/swap/identity/lease/ownership gates remain enforced. The ceiling
  is an operational estimate; safety cleanup is never killed at its deadline.

Immutable runtime receipts and all unmodified PNGs are retained for at least
90 days under
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/ch-approved-lift-art-2/`.
The authoritative continuation is
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/pr-remaining-20261015/overnight/approved-two-lifts-continuation-20261019.json`.
Freeze03 SHA256 is
`c484a04cce204e200d608f26e096da2edd9e3beaf731f042973dfe08bbb7b388`;
its canonical 6,832-entry host manifest is
`22fe6fd553bff929c0341fd0c56d69334bc550873f9a77dfe077b13ef4babc9a`.

Final commit/PR review must prove every runtime-bearing entry still matches
freeze03, allowing only QA-NOTES, this dated plan and the three generated
roadmap files to change. Precommit receipts are not relabelled as a new-HEAD
execution. Physical-device, motion and sustained-performance acceptance remain
separate. No app/backend deployment, TestFlight upload or activation is authorised.
