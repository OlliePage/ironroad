# Watch visual delivery programme

**Date:** 2026-09-09. **Owner branch:** `codex/watch-visual-contract`.
**Scope of this change:** reference preservation, master HTML, product/asset
contracts and delivery breakdown. It does not implement the native features.
**Visual master:** [watch-master.html](../../../design/concepts/watch/watch-master.html).
**Binding behaviour:** [screen contract](../../product/2026-09-09-watch-visual-contract.md).
**Binding art:** [asset contract](../../art/2026-09-09-watch-assets.md).

**Implementation checkpoint:** Ollie subsequently approved revision 02 and asked
to build it. The [native implementation record](../../product/2026-09-09-watch-native-implementation.md)
and [native gallery](../../../design/reviews/2026-09-09-watch-native-master/index.html)
record the implementation merged through PR #62 and its remaining gates. The
unchecked programme rows below preserve the original work-order detail; use the
completion tracker for current status rather than dispatching them as wholly
unbuilt work.

**Pause checkpoint (2026-09-10 London):** the accepted normal phone/Watch build is
installed. All **77 Watch tests / 7 suites pass on the physical Ultra**, after a
Watch test-host framework runpath fix. **2,082 Swift tests / 238 suites**, both
Release compile gates and project regeneration pass. Direct Watch reads and a
fresh automatic companion exchange are proved. See the
[device evidence and remaining gates](../../operations/2026-09-09-watch-visual-device-acceptance.md).

Resume in this order:

1. Refresh the actual Fly release and use the production runbook to deploy the
   compatible master server. The current `/watch/character` check returns 404;
   verify the authenticated read and truthful unknown-HP states after deployment.
2. Finish the short physical operator matrix: four resource targets, Inventory
   Crown scrolling, manual iPhone sync, readability, VoiceOver, system large text
   and Reduce Motion, then phone-away relaunch. Record actual observations only.
3. Pin the complete dated XP read for W3/W8: timezone/windows, earned versus
   current/granted/corrected XP, completeness and empty/partial states. Then build
   Today and weekly summaries from that read. This is the next feature dependency.

The body-growth portion of W2, broader stack/capacity projection in W10 and real
unlock lookup in W9 remain separate unfinished work. Current visual approval
does not need repeating. No new feature implementation is started at this pause.

## Programme, not one giant builder PR

The accepted features should be separate end-to-end work orders. The reference
package includes PNGs, JSON and HTML; it must not be dispatched as a doc-only
Foundry builder plan. Publish/review this design input separately, then author
one doc-only work-order PR per ready feature. A builder implements on that
feature PR's branch. No placeholder PR numbers or implicit unmerged dependencies.

No repository `docs/protocol.md` or Foundry authoring section was found. Apply
the Foundry skill's precise acceptance discipline without inventing a configured
dispatcher/runbook PR. The original preparation's GitHub identity issue is now
resolved: the authenticated local `gh` session works with `GH_TOKEN` and
`GITHUB_TOKEN` unset for that command, as recorded in the lessons. Do not print
credentials. Code/docs continue through PRs; roadmap-only status follows the
repository's direct-master publication rule.

## Delivery slices

Sizes are relative engineering/art scope, not promises of elapsed time. Every
row owns its artwork, data contract, real route, error states and native proof.

| ID / roadmap node | Deliverable | Production boundaries | Depends on | Done evidence |
|---|---|---|---|---|
| W0 / `sh-watch-art-production` | Art inventory, reusable material and Energy-screen exemplar | `WatchEnergyDetailScreen`, existing boot/moon; new Watch-local art exports/material; no new health data | This reference package; no unmerged Watch code required | Real Energy scene in two Watch sizes, source/export manifest, critique and concrete visual acceptance |
| W1 / `sh-watch-resource-island` | Slim HP / Combat / Energy / Move Points island, character stats and journey summary | Existing launcher/Home, hub-owned scoped journey read, `SkillsAPIClient`, `JourneyStatePayload` | W0 and merged `sh-watch-phone-parity` baseline | All four stats route correctly; compact grouped target; same values in detail; unknown/offline/scope-switch/negative balance; no spend calls |
| W2 / `sh-watch-character-home` | Total-level/character Home with recent progress | Existing Home, same hub; approved appearance-to-still source | W1 and actual character still identity/export contract | Correct portrait and level; recent details open; unavailable state; native default and enlarged text |
| W3 / `sh-watch-skill-receipts` | Refined skill detail, Today XP and recent contributions | `WatchSkillDetailScreen`, shared skill data, complete dated activity read | W0, merged current Stats/receipt baseline and pinned complete-day data contract | All 15 skill assets; 1/99 boundaries; dates/corrections; complete-day totals proven on fixture |
| W4 / `nt-watch-art-polish` | Dark gold, icon-led level-up celebration replacing parchment | `WatchLevelUpDialog`, shared notice art; native notification scene where applicable | W0 and merged `nt-watch-level-up-surfaces` | Actual raised skills only, no custom steps; existing correction/dedupe/render ownership tests and native captures |
| W5 / `sh-watch-equipment-art` | Paper doll, flanking slots and exact held-item appearance | Integrated `WatchEquipmentReadModel`/screens; read-only catalogue and appearance | W0, merged equipment baseline, character still contract for portrait | Empty/worn/swapped/offline states and matching appearance fingerprint; no equip writes or fictional bonuses |
| W6 / `sh-watch-clue-card` | One live illustrated clue scroll and completed casket fact | Existing Quests route; scoped authoritative quest read | W0, merged `it-scroll-rules`, accepted quest copy/data shape | Active/none/completed/offline states; no expiry or reward invention |
| W7 / `sh-watch-recovery-summary` | Consolidated morning/restoration receipt | Existing Energy detail and privacy-bounded replica | W0 | Actual applied restoration/balance/connection state; no raw sleep fields or sleep XP |
| W8 / `sh-watch-activity-trends` | Date-grouped receipts and complete weekly XP summary | Current workout/receipt models plus complete-window read | W3's dated activity contract | Week boundaries/partial data/empty/corrected history; no daily streak |
| W9 / `sh-watch-next-unlock` | Real upcoming requirement card | Existing skill and versioned item/world catalogues | W3 and canonical unlock lookup contract | True requirement or honest absence; no invented level rewards |
| W10 / `sh-watch-inventory-grid` | 28-slot inventory grid and item inspection | Existing inventory/fight bag reads; stable stack and slot projection; no item writes | W0, merged equipment baseline and reconciled inventory projection | 0/1/28/overflow, stacks/worn state, every slot reachable at 40/46 mm and larger text |
| W11 / `sh-watch-connection-settings` | Hevy/Fly.io/iPhone status, Dev/Prod badge and force companion sync | Existing ConnectionSettings/WCSession; pinned status payload and scoped sync acknowledgement | Merged `sh-watch-phone-parity`, explicit status/connection-generation contract | Independent outages, last success, pending/timeout/retry, duplicate taps and late old-world reply |

W0 is the first bounded implementation. W1/W2 are the first Home release.
W3/W4 improve the earned-progress loop next. W5/W10 build the connected equipment and inventory flow. W11 corrects Settings
independently of the art pipeline; W6/W7 add the remaining useful destinations.
W8/W9 follow only when their complete data/contracts exist. This ordering is
priority; the dependency column is the actual build constraint.

## Task 1 — establish the design input (this change)

- [x] Preserve eleven originals with dimensions, provenance and SHA-256 hashes.
- [x] Record accepted reference-to-feature adaptations and visual fidelity bar.
- [x] Inspect current master and newer Watch integration source; name overlap.
- [x] Deliver the interactive, self-contained HTML master with source notes.
- [x] Validate routes, both sizes, state controls, embedded images and font.
- [x] Link master/spec/asset contract/delivery plan in both directions.
- [x] Publish planning status with evidence; keep implementation nodes designed.
- [x] Apply the five-point review to the master, preserve its nine images, and
  record W10 inventory / W11 Settings as separate implementation slices.
- [x] Create proposed paper-doll and HUD-heart art with exact built-in imagegen
  prompts; actual native export/appearance proof remains unfinished.

## Task 2 — W0 art production and a real Energy exemplar

**Files:** audit existing `Apps/Shared/SkillAssets.xcassets/Energy/` and sample
Chest/Endurance/Prayer artwork; create `design/production/watch/manifest.json`,
candidate/source sidecars and native evidence; modify
`Apps/watchOS/WatchEnergyDetailScreen.swift`; introduce Watch-only exports in
`Apps/watchOS/WatchArt.xcassets/` and `WatchArtStyle.swift` only if needed.
Update `project.yml` and regenerate project if target membership changes.

**Production call site:** the existing Energy navigation link opens
`WatchEnergyDetailScreen(settings:)`. New materials and approved art render
there using the same `RecoveryEnergyDeviceSnapshot`; no separate fake screen is
the production evidence. Preserve the existing screen's XP-tier/history facts.

- [ ] Audit WA-01/02/03 and the three WA-05 sample icons at the exact usage sizes.
  Record existing asset pass/rework; preserve passing artwork rather than
  commissioning an unrelated family.
- [ ] Produce the deficient art from the named references with exact prompts
  and source lineage. Present concrete candidates and record the art director's
  choice; the already accepted direction is not reopened.
- [ ] Prepare clean native-size exports, manifest and target membership. Validate
  hashes, transparency, resolution and no baked text. This is visual work; no
  artificial TDD test is required to prove an illustration is attractive.
- [ ] Add a rendered Energy test in `AppsTests/watchOS/WatchEnergyArtTests.swift`
  using the existing `RecoveryEnergyPreviewFixtures` and a real hosted view.
  Assert the actual balance, history and connection text and the presence of
  the required visible illustration; missing-art case must fail. Do not merely
  search Swift source or assert a preview dictionary.
- [ ] Run the new test against the old rendering and record its meaningful
  failure, then implement only the material/art change at the real call site.
- [ ] Prove fixture values: `moonRestoration` starts at 100, spends 39 and restores
  27, ending at 88; replica removes duration/detail. `noHistory` shows 100 and
  no history, `missingSleep` shows 59 with no sleep data, `offlineSaved` shows
  60 with its saved update. Preserve values from the fixture, not reference art.
- [ ] Run privacy/replica tests and Watch rendering tests; inspect actual 40/46 mm
  app captures and enlarged text. Independent art critique and Ollie's concrete
  visual acceptance precede a claim of finished art.
- [ ] Run the canonical implementation gates below; commit assets, native code,
  evidence and work order together. Then release the W0 node with those files.

W0 write/action scope: no server, HealthKit, equipment or XP writes. Existing
read/refresh behaviour remains. Build outputs and manifest writes are developer
artifacts, not app state. No new credentials, operator command or production
service is introduced. Later state-changing features require their own full
action/idempotency matrix; none is smuggled into a visual PR.

## Task 3 — author and dispatch each later feature

- [ ] Rebase its fact base on merged master; preserve actual final integrated
  symbols rather than reintroducing older Watch implementations.
- [ ] Copy only that feature's acceptance rows into its work order and map every
  row to an actual file, production route and named proof test.
- [ ] Pin fixture arithmetic for every new displayed total. Resolve API shape,
  permission, date zone, completeness, cache scope and request cancellation before
  marking a read feature ready. No "sum the recent list" shortcut.
- [ ] Name each unmerged prerequisite as a real `Depends on: OlliePage/ironroad#N`
  line once its PR number is known; use a wave only for actual prerequisites.
- [ ] Include the corresponding asset IDs, visual-master screen IDs and required
  native captures. Missing production art is a failed requirement, not a code-only
  completion. Keep checkbox/HANDOFF state with the code on the same branch.
- [ ] Run the skill readiness checklist and publish only the bounded ready work
  order, draft and without lifecycle labels. Never dispatch this entire programme.

## Canonical native implementation gates

Run from the feature checkout. Select dedicated simulators, never a user's
configured live profile. Record UDIDs and Xcode/runtime versions in evidence.
The environment variables below are populated from those named test devices;
empty values must fail the preflight. Use normal signing for runnable tests.

```sh
./scripts/test.sh
./scripts/regenerate-project.sh --check
python3 tools/art/validate_art.py
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
  -configuration Release -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
  -configuration Release -destination 'generic/platform=watchOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
test -n "$WATCH_ART_SMALL_UDID"
test -n "$WATCH_ART_LARGE_UDID"
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
  -destination "platform=watchOS Simulator,id=$WATCH_ART_SMALL_UDID" \
  -parallel-testing-enabled NO -jobs 1 test
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
  -destination "platform=watchOS Simulator,id=$WATCH_ART_LARGE_UDID" \
  -parallel-testing-enabled NO -jobs 1 test
```

Run named focused tests while developing; final evidence includes the full gates
and nonzero executed counts. Pre-existing art-validator failures must be compared
with the same master baseline and reported explicitly; do not silently whitelist
new failures. Unsigned compile artifacts are never installed for Keychain proof.

HTML-master validation is separate: regenerate, browser-test every named route,
verify font/image decode, inspect compact/enlarged screenshots and run
`git diff --check`. Browser success is not native Watch proof.

## Runbook and release

RUNBOOK DELTA: future W0/W1 native rollout must add the visual evidence locations,
asset revision and signed-Watch check to the feature's release record. No
configured runbook PR was found; keep the record in this repository rather than
posting to an unrelated Foundry example. This planning change alters no deployment
procedure. OPERATOR TODO: physical-Watch install/review after a signed candidate
exists; APNs proof remains with the existing notification release programme.

## Readiness verdict

**Design package ready for visual iteration; not a bulk Foundry dispatch.** W0
has a concrete independent build boundary, but its standalone work order should
be issued only after this reference input is merged and the selected native
asset candidates are identifiable. Production candidate creation can start now.

W1/W4/W5 depend on integration work not yet merged at inspection. W2 needs the
actual appearance-to-portrait contract. W3/W8 need the complete-window data
contract. W6 needs current scroll rules and copy. W9 needs an authoritative unlock
lookup. W10 needs stable bag/stack/overflow ownership. W11 needs actual service
health, world identity and a scoped companion-sync completion contract.
These are named engineering/art deliverables, not questions that prevent
finishing the master visual or making the first art candidates.

## HANDOFF NOTES

- Current phase: HTML master complete; browser proof passes 112 screen/state cases, 15 skill links, seven launcher destinations, 20 reference dialogs and the five revised interaction flows, with no external requests or page errors. The 14 art-validator failures are unchanged from b50ead4; zero new failures.
- Revision 02 supersedes parchment, the oversized two-resource island, a stock
  character, the single-card inventory and navigation links in Settings.
- First implementation: W0 audit/candidates and real Energy exemplar. W11 can be
  prepared independently once its connection/status data contract is pinned.
- Do not overwrite `codex/workout-slice-integration`; it has active unrelated work.
- Native implementation, production asset acceptance and physical-device proof
  have not happened in this planning session.
- No PR was opened or claimed dispatch-ready by this document.
