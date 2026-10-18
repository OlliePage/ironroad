# Approved celebration presenters — qualification checkpoint

**State: Watch runtime and visual gates passed.**
This is not a deployment or physical-device receipt.

Ollie approved the small-toast 01 direction with current assets and real earned
values, framed-casket 03 with the canonical casket and actual awarded items, and
Watch medium plate 08 on 15 October. The existing Sound/event foundations, 02b
banner and large rosette are retained. Welcome/character scenes and physical
Watch checks remain deferred.

## Qualification completed on 18 October 2026

This PR delivers the approved parchment and bronze Watch plate for canonical
level-ups and native notifications. Phone toast/casket work and workout XP
were delivered separately in #417/#419. Against merged #418 (`149c7caa`), this
PR changes no Phone or shared production orchestration.

| Gate | Tested source and result |
|---|---|
| Local host suite | `69c6fe31`: 4,180 tests in 494 suites passed; run `c2807e64`. |
| Canonical outcome, actual 162×197 and 198×242 viewports | `69c6fe31`: runs `d1869ee3` and `7d67f59d`, one UI test each. A real swipe reveals the initially offscreen action; tapping View levels opens Skills and dismisses the outcome. |
| Source and components | `69c6fe31`: run `cfac8bf8`, five generator tests, art validation, two byte-equal project generations and whitespace checks passed. One native component test exports four original Conditioning/Power plates at 162/198pt widths. Power uses the internal token `fitness`. |
| Signed Simulator build | `69c6fe31`: the same component pipeline built generic arm64 iOS Simulator Phone with embedded Watch, verified signing and source revision, then removed its products. This is not physical-device signing proof. |
| Native notification, actual 162×197 viewport | `f9048e15`: run `21a87916`, one UI test passed in 46.884s. One native swipe each way, actual Ironroad app-icon tap and canonical receipt opening passed. Two measured receipt drags revealed the complete caption. |
| Native notification, actual 198×242 viewport | `f9048e15`: run `33c2d3ea`, one UI test passed in 43.369s. One native swipe each way and the actual app-icon default response opened the canonical receipt. Its caption already fitted; no caption drag is claimed. |
| Original visual review | Root and independent reviewers passed both canonical flows, all four components and both notification flows. All 16 originals are preserved unchanged with [hashes and tested revisions](captures/2026-10-18-watch-celebrations/provenance.json). |
| Terminal cleanup | Every accepted pipeline reports `CLEANED`, with no cleanup or evidence errors. Both final notification runs stopped their owned process groups and deleted eight private paths and two owned profiles each. |

Native scrolling retains the frozen notification wording, "Your Conditioning
level is now 61." The real default response opens the canonical outcome, whose
own wording is "You are now level 61." Both complete strings are readable in
both viewport sizes. The test taps the native Ironroad icon; it does not invent
an Open button, launch the app as a fallback or inject a destination.

Only the notification test method changed between the qualified `69c6fe31`
inputs and `f9048e151c13b5f63a34a7e66e88c631536a7934`. All 2,442 other frozen
inputs, canonical/control methods and shared helpers remained byte-identical.
The older results retain their tested revision; they are not represented as
reruns at the later commit. Final QA, roadmap and proof-image edits carry no
runtime change and require a separate exact-source equivalence check.

The final 162pt test corrected a measured test-gesture overshoot. In failed
run `f553a22f`, the 34pt caption began only 16.5pt below the viewport, then
ended above it after 12 broad swipes. The final test uses bounded, measured
receipt drags and keeps the full containment and hittability assertions.
Earlier failed runs remain failed evidence; a successful simulated push alone
never qualified the notification UI. Initial Phone failures and their six
historical images below remain separate from final acceptance.

Current paired-Watch admission/runtime floors are 76/60 GiB internally and
130/110 GiB externally. Assessed private scratch is 48 GiB, build/runtime RAM
is 6/4 GiB and Xcode uses two jobs. Ownership, leases and budgets precede
allocation; shared lifecycle cleanup covers every terminal outcome. Parallel
admission uses measured aggregate reservations. Historical 30/20 GiB readings
below do not define the current gate. Borrowed SourcePackages and legacy
outputs without original ownership proof remain protected.

External receipts and bounded logs are under
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/nt-celebration-presenters/`,
including `nt-watch-paired-v1/evidence/` and the independent review notes.
Useful evidence is retained for at least 90 days. No production deployment,
activation, TestFlight upload, APNs delivery or physical Watch qualification
is claimed. Welcome #314/#283, physical Watch #326, links/QR and unselected
Calf Press/Deadlift High Pull remain deferred. Common drops and character/
return work retain their authoritative-input and technical holds.

## Original implementation scope

- Confirmed Barbell and bag-wear changes produce one ephemeral small notice.
  Unchanged, refused, stale and mismatched returned equipment does not. Captured
  read/write URL and keys, account identity, version and accepted state guard
  the notice/haptic after response publication as well as before it.
- The root pill uses current item art/name below the upper rail; it fades out
  after two seconds. Expiry is ID-scoped. Backgrounding clears visible content
  without making a consumed notice new; configuration replacement clears its
  local state. Mounting the overlay does not replay a store's previous event.
- Lesser/Standard lamp XP comes only from the matching authoritative ritual
  result after its reveal. Empty-ID predictions, duplicates, zero XP and larger
  grades do not produce the small XP toast. Existing spend/haptic ownership stays
  in the lamp book. Workout XP later merged separately in #419; common-drop
  routing remains held for authoritative rarity and mixed-bundle rules.
- The casket retains the approved rig, actual response item stacks, timing,
  replay/retry and TAKE ALL boundaries. A native bronze/stone surround and
  adaptive row geometry replace the plain presentation. Three item-name lines
  fit the existing row reserve at narrow widths.
- The shared Watch plate draws current subject art with native parchment/bronze
  and the house font. Outcomes retain the short existing level-up copy;
  notifications retain supplied frozen title/body. It adds no Watch audio,
  receipt acknowledgement or replacement native action. The inherited Dynamic
  Type cap was removed from the owned notification file.

## Initial 15 October evidence (historical)

| Gate | Observed result |
|---|---|
| Pure presentation contracts | Four tests pass: account/active/ID expiry, exact confirmed lamp values, safe result timing/de-dup and casket counts 0–12 at narrow/wide widths. |
| Initial native RED | Missing new store notice/view/injection APIs failed as expected before integration. |
| Publication-race RED | Two runtime tests failed on stale equip/bag notice and haptic emission. The failed runner later waited in simulator diagnostics; its stack sample and partial raw output are retained. It was stopped only after the test summary, and that partial bundle is not represented as readable. |
| Native build | Phone scheme build-for-testing, including embedded Watch application, passed before the latest Phone corrections. |
| First complete Phone run | 28 tests: 26 passed, two failed. The bag write-key-only publication race needed a raw-key recheck; Home OCR read the face's initial I as J. The actual root mounted and expired the toast without changing equipped state. |
| Native captures | Four production Phone component PNGs and two actual Home attachments preserved. Narrow casket review exposed a truncated name; the first Home image caught the entrance transition. Both source corrections await new captures. |
| Art and source hygiene | Art validator passed; touched source has identifiers only and no prohibited accessibility variants. |
| Host scan RED → GREEN | Full host RED found stale typography/accessibility entries and an unbounded Watch subject. Removed only those four obsolete rows and bounded the subject to two lines; 14 focused scan tests then passed. |
| Full host suite | 4,173 tests across nine targets passed, exit 0, after the scan corrections. Exact RED and GREEN logs/receipts are preserved externally. |

The initial raw-key/OCR/name/capture failures above were subsequently qualified
in the independent Phone delivery. The completed Watch gates and notification qualification are recorded in
the 18 October checkpoint above;
initial captures are not relabelled as final acceptance.

## Initial draft-review images (historical)

These are the **earlier** native run, not renders of the unbuilt corrections.
[Provenance](captures/2026-10-15-celebration-presenters/provenance.json) records
the original paths, raw result, status, exact PNG hashes and source limitation.
The six files total 6,609,682 bytes and were copied without resizing or edits.

| Capture | Review status |
|---|---|
| [Narrow casket](captures/2026-10-15-celebration-presenters/component-casket-narrow-first.png) | Seven actual item stacks; one name truncates. Three-line correction unrun. |
| [Wide casket](captures/2026-10-15-celebration-presenters/component-casket-wide-first.png) | Actual items and quantities in the native frame. |
| [Narrow toast](captures/2026-10-15-celebration-presenters/component-toast-narrow-first.png) | Current Barbell asset and canonical confirmed name. |
| [Wide toast](captures/2026-10-15-celebration-presenters/component-toast-wide-first.png) | Same native component at the wider width. |
| [Home mid-entrance](captures/2026-10-15-celebration-presenters/home-toast-mid-entrance-first.png) | Mid-animation overlap of upper rail; opacity-only correction and settled capture unrun. |
| [Home expired](captures/2026-10-15-celebration-presenters/home-toast-expired-first.png) | Pill gone; equipped item unchanged. Overall run still failed. |

## Initial evidence and resources (historical)

Owning external Scratch:
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/nt-celebration-presenters/`.
The compact `ledger.md`, `source-freeze.json`, command receipts, capacity traces,
raw results and capture manifests record exact paths and hashes. The original
complete Phone result is 94 files / 5,896,305 bytes; all hashes were rechecked
after extracting selected attachments from a bounded verified inspection copy.
That disposable inspection copy was removed. Four component PNGs total
1,035,214 bytes. Original raw evidence remains retained for review.

Relocatable build, package, module and temporary paths are explicitly external;
the supported Time Machine exclusion control was applied to rebuildable paths.
The initial native wrapper enforced a 30 GiB internal free-space floor and 48 GiB
owned external-output cap. Capacity stopped that Phone rebuild at 29.86 GiB,
before its test phase. Only its own process and recorded simulator were stopped.

The sole owned simulator was iPhone 17 Pro/iOS 26.5
`0F812D25-683E-4674-990C-0BFDACF74013`. Tool-required internal data measured
2,344,898,560 bytes after boot. After raw/capture preservation, Shutdown and
active-user checks, it was deleted through `simctl`; its canonical directory is
absent. APFS free space after deletion was 29.24 GiB, so no material recovery is
claimed. No Watch was created. Foreign simulators and physical devices were
untouched. That historical capacity hold is not the current native admission gate.

Host runs used the warmed external `host-build`, Swift cache, module cache and
node `tmp`, jobs 2, with a 20 GiB host floor; no simulator/native command ran.
`full-host-final.json` retains RED; `host-scans-green.json` and
`full-host-green.json` retain GREEN. All 17 frozen Swift hashes stayed unchanged
during each GREEN run. The full rerun took 76.65 seconds; minimum internal free
was 22.57 GiB, and owned external peak was 43.64 GiB. Root observed 5 GiB swap
allocated / 4.26 GiB used on the shared machine; growth is unattributed. No OS
relocation or foreign process action was taken. Native was below its
30 GiB capacity floor at that checkpoint. `host-green-input-freeze.json` preserves
that exact historical input; current qualification uses the floors above.
