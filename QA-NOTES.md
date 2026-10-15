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
