# Watch visual and feature contract

**Date:** 2026-09-09. **Branch:** `codex/watch-visual-contract`.
**Roadmap:** `sh-watch-visual-contract` (the planning package only).
**Status:** Ollie accepted the recommendations and the requirement that real app
art match the supplied concepts in calibre. This records that direction; it does
not certify unmade assets, unbuilt features or a physical Watch release.

Use the [interactive visual master](../../design/concepts/watch/watch-master.html)
for screen review; its inspector separates existing work, reference assets and
future implementation. It is HTML design evidence, not a native Watch build.

Read the [numbered originals](../../design/concepts/watch/2026-09-09-reference-contract/README.md),
[asset contract](../art/2026-09-09-watch-assets.md), and
[delivery plan](../superpowers/plans/2026-09-09-watch-visual-delivery.md) together.

## 1. Outcome and authority

The Watch has the depth, lighting, illustrated detail and clear hierarchy of the
accepted concepts, with real Energy, Move Points, progression and possessions.
The user can read Home in a glance and inspect details through native navigation.
Art quality and functional correctness are independent completion requirements.

Ollie's direction in this conversation: "its important that the art in the real
app is to the same calibre as the art in the concepts" and "I agree with your
recomendations". These approve the reference direction and reviewed adaptations.
They do not make the screenshots' sample numbers or abandoned mechanics true.

The spec, recovery design and September 6 decisions govern mechanics. The
September 8 workout-only amendment still governs that release's Energy policy.
The newer Watch work preserves the honeycomb, shared phone destinations and
message-only parchment congratulations. This programme extends those surfaces;
it does not reinstate retired paging, duplicate polling owners or an alternate
launcher. A new arrangement inside the Home destination is allowed.

## 2. Inspected baseline and outstanding integration

Source baseline: `origin/master` at `b50ead4`, inspected 2026-09-09. Current
integration checkpoint: `codex/workout-slice-integration` at `bb043bb`, inspected
read-only. Branch evidence is not merged or physical-device evidence. Recheck
these symbols on the eventual build base before dispatch; line numbers drift.

| Capability | Master baseline | Newer integration work to reuse |
|---|---|---|
| Navigation | `WatchHomeScreen`, shared mould, pannable hexagons | `WatchHoneycombLauncher.swift`, `WatchWorkoutDashboard.swift`, shared `ShellDestination` routes |
| Home | `WatchProgressHomeScreen`, actual levels and latest history | Existing hub/models injected into Home; no second refresh owner |
| Data | Energy replica, skill reads, workout detail | `WatchWorkoutHub`, `WatchScopedRead`, scoped caches and current Stats/receipts |
| Celebration | `WatchWorkoutOutcomeScreen` staged flow | `WatchLevelUpDialog`, shared parchment and immutable final-level notices; native dismissal |
| Equipment | Watch placeholder slots | `WatchEquipmentReadModel` and `WatchEquipmentScreens`: real read-only equipment facts |
| Materials | `WatchOSRSStyle`, stone surfaces, bundled icons | `WatchWorkoutStyle.swift`, native panel and field wrappers |
| Move Points | `GET /journey`, `JourneyStatePayload` | No inspected Watch balance/read destination implementation |
| Quests | Server clue-scroll store, Watch placeholders | Current no-expiry rule reconciliation remains a prerequisite |

The integration branch's setup, receipt, equipment and visual work must not be
counted again as wholly missing. Its source files are absent from this master
baseline; do not write callers against them until their implementation merges.
No runtime tests were run for this planning package.

## 3. Binding reference map

Reference IDs resolve through the checked-in `references.json`; originals are
immutable. Native reference-to-build comparisons must cite these IDs.

| Ref | What is adopted and its value | Adaptation / excluded literal content | Feature |
|---|---|---|---|
| R01 | Moon/cloud recovery illustration; an understandable resource receipt | Actual spend/restoration, no workout planner, fixed category costs, repeated low-Energy nag or manual sleep logger; name is Energy | W7 |
| R02 | Consolidated recovery summary and truthful data status | Energy restoration, no sleep XP or undefined quality score; exact sleep durations/stages remain off Watch; weekly chart awaits complete history | W7/W8 |
| R03 | Raised, inset bottom resource island | Two readable Energy/Move Points areas; no home combat HUD; golden boot means Energy, not Move Points | W1 |
| R04 | One illustrated active objective with countable progress | Current earned clue scroll, no expiry/streak prescription, real casket reward rather than invented XP | W6 |
| R05 | Large skill icon, clear level, next-level progress, separate recent earnings | Fifteen actual skills, authentic curve; Today XP requires complete dated data | W3 |
| R06 | Skill illustration, warm gold illumination and celebratory focus | Preserve newer message-only parchment, final-level copy and native dismissal; no custom reveal steps | W4 |
| R07 | Recent contributions beneath a skill and date-grouped history | Crown/list date navigation; no tiny calendar strip or training guide | W3/W8 |
| R08 | Equipment/character composition, illustrated rewards and restrained chart styling | Real worn items; no daily/weekly countdown quests, consecutive-day streak or invented bonuses; celebration shares W4 | W5/W6/W8 |
| R09 | Compact skill grid, strong receipt hierarchy, quick recent activity | Grid density conditional on legibility; all 15 skills in fixed order; finalised lifting results, no live per-exercise award claim | W3/W4/W8 |
| R10 | Meaningful next unlock and milestone progress | Existing catalogue/world requirements only; no advanced-lift prescription, invented carry capacity or new XP reward economy | W9 |
| R11 | Total-level-led Home, character portrait and recent skill highlights | Existing character source, maximum 15 × 99 = 1,485; Fitness in character detail; next-level progress instead of a 2,000-XP daily target | W2/W3 |

The broad speech rule and existing exercise-labelled historical screens are
inconsistent. This programme adds no training prescriptions and does not rewrite
historical receipts. New activity/quest copy must be reconciled to the accepted
copy contract in its feature work order before implementation.

## 4. Screen contracts

### W1: resource island

Shown on the existing launcher and Home. Two individually accessible navigation
targets: `Energy` opens the existing Energy history; `Move Points` opens a new
read-only journey summary. No spend, travel or equip action is introduced here.
The journey summary uses existing `balance`, `regionID`, `position`, `spendable`;
it does not promise a transaction history absent from the API.

Energy displays a boot and `balance/100`, with a text-accessible band. Move Points
use a distinct illustrated journey token and signed integer balance, with no cap
denominator or connection to Apple activity rings. Preserve a negative balance
when delivered by the approved correction projection. Unknown is `—`, never zero.
Both targets include readable labels, not colour-only meaning. Detail includes
each resource's own last successful update; independent sources are not presented
as one atomic snapshot.

The island uses layout-reserved bottom space. Scrolling a launcher cell or the
last Home row never puts its tap target under the island. Back, the system time
and rounded corners remain clear. At enlarged text, allow a taller/stacked
resource layout and scrolling rather than reducing type below the size floor.
Do not place the island over the celebration or detail screens by default.

### W2: Home

Total level and a truthful character portrait lead. A concise recent-progress
card and latest outcome follow in the existing scroll container. Island remains
available. Skill order is stable within the displayed group; asynchronous
refreshes do not continuously reshuffle cells. A selected skill opens its detail.
The current honeycomb and shared destination membership remain intact.

A portrait must represent the actual supplied character/equipment appearance
revision. Use the established still/bake path; no new Watch live-3D renderer.
Until that data-to-portrait contract is available, W2 is not ready to ship its
character requirement. A stock adventurer cannot satisfy it. An explicitly
labelled portrait-unavailable state is for errors, not the default finish.

### W3: skills and recent progress

Use `Skill.allCases`, `SkillSnapshot` and `LevelCurve`, not screenshot constants.
Hero contains skill, level and icon; next-level bar represents `snapshot.progress`,
not level/99. At 99 display mastered, keep XP visible and omit a fictitious level
100 target. Today XP is a dated earned-activity receipt, separate from current
net progression, granted XP and correction deltas. No arbitrary daily target.

Do not sum a bounded recent list and label it a complete day. W3's data work
order must pin date zone, window boundaries, correction semantics, completeness
and a real-fixture example before its Today/history UI is dispatched. The
existing `ledger(for:)` read is a starting point, not proof of completeness.
Three-column grid is optional only after small-watch/large-text comparisons pass;
retain fixed skill order and two-column fallback.

### W4: celebration

Enhance the existing shared parchment with concept-calibre skill art and a
restrained gold lighting treatment. One final-level sentence per actually raised
skill, native scrolling/dismissal, no required Next/Skip/Continue or intermediate
level animation. Preserve the immutable receipt, correction exclusions,
connection-generation ownership, canonical render acknowledgement and existing
haptic boundary. Reduce Motion exposes the same facts immediately. Notification
art remains separate from canonical fetch/seen logic.

### W5–W9: substantive destinations

| Feature | Required visible outcome | Data prerequisite |
|---|---|---|
| W5 equipment | Actual worn-item illustrations and character preview, followed by native readable item rows | Reuse integrated equipment read model; reconcile `/equipment` and fight bag/worn contracts before adding any broader item claim; no mutations |
| W6 clue scroll | One current illustrated scroll, countable progress and actual casket result | Merged current non-expiry/one-open-scroll rules; authoritative Watch read contract, no client-created reward |
| W7 recovery | Moon-led restoration receipt, actual resulting Energy, truthful sleep-data state | Existing privacy-bounded replica; no sleep duration/stage extension |
| W8 history/trends | Date-grouped real receipts, optional complete weekly XP trend | Explicit complete-window aggregate/data contract; no consecutive-day streak |
| W9 next unlock | One real next relevant catalogue/world requirement, or truthful no-next-unlock state | Versioned unlock lookup linked to actual skill/catalogue state; no new reward calculation |

## 5. State and boundary acceptance matrix

These are named future proof cases, not tests claimed to exist today. Each
feature's work order must map its applicable rows to actual test methods.

| Input/state | Visible/observable requirement | Proof case |
|---|---|---|
| Uninitialised resource/read | `—` and loading/unavailable state, no seed presented as a successful read | `resourceUninitialised` |
| Valid loaded Energy | Same validated balance/band in island and detail | `resourceSharedProjection` |
| Cached read then refresh error | Last valid value remains, stale/error visible in detail | `resourceOfflineCache` |
| Changed endpoint/read identity while response in flight | Old value, error and portrait cannot appear in new scope | `resourceScopeSwitch` |
| Invalid payload or older Energy revision | Reject replacement; keep valid scoped state | `resourceBoundaryValidation` |
| Zero versus negative Move Points | Display exactly 0 versus signed negative value; no clamp to 0 | `journeySignedBalance` |
| Both resource targets tapped | Correct destination; no write request; no duplicate polling owner | `resourceRoutesReadOnly` |
| First/last Home rows and outer honeycomb cells | Reachable outside reserved island bounds | `islandReachability` |
| No history / bounded incomplete history | Empty/unavailable summary; no invented Today/week total | `activityCompleteness` |
| Skill at 1 / skill at 99 | Correct progress or mastered state using shared curve | `skillLevelBoundaries` |
| Correction / unchanged / decreased levels | Receipt stays factual; no congratulations | `celebrationExclusions` |
| Same event via push/read, or late old render | Existing dedupe and captured acknowledgement remain intact | Existing canonical Watch receipt tests plus `artPreservesReceiptOwnership` |
| Sleep disabled / no data / active / needs attention | Existing distinct connection states; no inferred read-permission denial | `recoveryConnectionStates` |
| Empty equipment / genuine worn item / missing art | Truthful state; visible missing-art defect cannot count as approved art | `equipmentStateAndArt` |
| Compact / enlarged text / Reduce Motion / VoiceOver | Readable content, reachable controls, unchanged semantics, no forced animation | `watchVisualAccessibility` |

Single sources: resource projections belong to their scoped read owners, skill
facts to shared Core, portraits to their appearance revision, notices to the
versioned content catalogue, art provenance to the asset manifest. The Watch
never awards XP or mutates Health data. Early features issue read requests only;
the existing receipt acknowledgement is preserved, not reimplemented.

## 6. Visual completion and release

- [ ] All used artwork passes the asset contract at its actual rendered size.
- [ ] Reference ID → asset ID → production call site → native screenshot is recorded.
- [ ] 40 mm and 46 mm native captures show the complete required interactions;
  enlarged text, VoiceOver and Reduce Motion are verified separately.
- [ ] Original screenshots and native captures remain unaltered; comparison
  boards may annotate outside them. Browser layouts and component exports are
  supporting evidence, never substitutes for a real Watch scene.
- [ ] Blind critique meets existing art rubric: mean at least 8, no attribute
  below 6. Ollie's visual acceptance applies to the concrete delivered screen.
- [ ] Canonical tests/builds pass, actual output is recorded and source/asset
  revisions match the evidence. No placeholder or omitted asset passes by default.
- [ ] Signed physical-Watch check confirms legibility, tapping, Crown navigation
  and animation on wrist. Server deployment/Health policy changes are separate.

The accepted concepts settle the direction. New production candidates and the
first integrated screen still need concrete visual review under the existing
art contract; this is not a request to reapprove the direction. Any departure
from the reference is recorded with its reason and author, not silently called
"native adaptation".
