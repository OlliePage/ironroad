# Watch visual and feature contract

**Date:** 2026-09-09. **Revision:** 02, five-point user review. **Branch:** `codex/watch-visual-contract`.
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

**Implementation checkpoint (2026-09-10 London):** this contract and its visual
master are preserved on `master` through PR #62. AD-018 accepts the delivered
native presentation, including the 40 pt Recovery moon, 32 pt Move Points map,
aligned resource cards and the selected equipped/unarmed artwork. These density
corrections supersede earlier illustrative hero sizes. Read the
[current completion tracker](2026-09-09-watch-native-implementation.md) and
[physical acceptance record](../operations/2026-09-09-watch-visual-device-acceptance.md)
for delivered behavior: 77 tests pass on the real Watch Ultra; normal installation,
live Watch reads and automatic companion exchange are proved. Physical gestures,
accessibility, phone-away behavior and the compatible server deployment remain
open. The baseline in section 2 is the historical planning inspection, not today's
list of missing implementations. The permanent entry point is the
[Watch design record](../../design/concepts/watch/README.md).

## 1. Outcome and authority

**September 13 launcher amendment:** Ollie chose smaller launcher text to keep
the accepted hexagons instead of the automatic stacked-card fallback. Limit the
launcher's Dynamic Type to `.xLarge`, including its compact resource island.
Apply this only to the root content, before registering navigation destinations;
Home and detail screens retain their normal larger-text layouts. This supersedes
the launcher's larger-text resource panel rule below. The Watch's system-wide
text setting is unchanged. See the [restoration record](../operations/2026-09-13-watch-design-restoration.md).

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
message-only final-level notices. Revision 02 explicitly replaces the parchment
visual with the dark gold concept; the notice ownership and dismissal remain.
This programme extends those surfaces;
it does not reinstate retired paging, duplicate polling owners or an alternate
launcher. A new arrangement inside the Home destination is allowed.

### Revision 02 review contract

The [nine latest supplied images](../../design/concepts/watch/2026-09-09-review-02/README.md)
are preserved unchanged with hashes and embedded in the master inspector. They
bind five corrections: dark gold celebration, accurate paper-doll equipment,
compact four-stat island, 28-slot inventory and connection-focused Settings.
These are explicit user choices and supersede conflicting revision 01 treatments.
New candidate files remain proposed until concrete visual acceptance.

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
| R03 | Raised, inset bottom resource island | Slim hit points / Combat level / Energy / Move Points rail, per revision 02; golden boot means Energy | W1 |
| R04 | One illustrated active objective with countable progress | Current earned clue scroll, no expiry/streak prescription, real casket reward rather than invented XP | W6 |
| R05 | Large skill icon, clear level, next-level progress, separate recent earnings | Fifteen actual skills, authentic curve; Today XP requires complete dated data | W3 |
| R06 | Skill illustration, warm gold illumination and celebratory focus | Black background, large skill icon and gold rays; final-level copy and native dismissal, no custom reveal steps | W4 |
| R07 | Recent contributions beneath a skill and date-grouped history | Crown/list date navigation; no tiny calendar strip or training guide | W3/W8 |
| R08 | Equipment/character composition, illustrated rewards and restrained chart styling | Real worn items; no daily/weekly countdown quests, consecutive-day streak or invented bonuses; celebration shares W4 | W5/W6/W8 |
| R09 | Compact skill grid, strong receipt hierarchy, quick recent activity | Grid density conditional on legibility; all 15 skills in fixed order; finalised lifting results, no live per-exercise award claim | W3/W4/W8 |
| R10 | Meaningful next unlock and milestone progress | Existing catalogue/world requirements only; no advanced-lift prescription, invented carry capacity or new XP reward economy | W9 |
| R11 | Total-level-led Home, character portrait and recent skill highlights | Existing character source, maximum 15 × 99 = 1,485; Combat label uses the existing Fitness value; next-level progress instead of a 2,000-XP daily target | W2/W3 |

The broad speech rule and existing exercise-labelled historical screens are
inconsistent. This programme adds no training prescriptions and does not rewrite
historical receipts. New activity/quest copy must be reconciled to the accepted
copy contract in its feature work order before implementation.

## 4. Screen contracts

### W1: compact four-stat island

Revision 02 adopts the slim proportions of review image 6, replacing the oversized
two-resource block. It appears on Launcher and Home, with four icon/value cells
in fixed order: **Hit points, Combat level, Energy, Move Points**. The standard
visible rail is 30 pt high, 12.1% of the 248 pt preview viewport; the original
44 pt face consumed 17.7%. Its independent interaction area is 44 pt high. Reserve
that whole area below scrolling content, including outer honeycomb cells.

The standard 46 mm layout has four separate navigation targets. HP and Combat
open Character stats; Energy opens Energy history; Move Points opens the read-only
journey summary. A 40 mm Watch cannot fit four 44 pt-wide targets: the slim rail
becomes one full-width target opening Character stats, which includes all four
values and Energy/Move Points links. At larger text, a labelled two-by-two resource
panel joins the scroll content. Never shrink labels to force four tiny targets.
The island is absent from celebrations, equipment and other details.

**Data bindings:** Combat level is a display label for the existing
HeadlineNumbers.fitnessLevel projection, not a new formula. The illustrative
15-skill state gives 4; CombatStatistics gives maximum HP 20 + 4 × 4 = 36. This
master shows full health, 36/36, with no active fight. Native current HP must
come from authoritative active-fight state; never substitute maximum HP while a
fight has reduced it. Without confirmed fight/character state show unavailable.
The display-label choice does not rename Fitness fields throughout the engine.

Energy uses its existing boot, validated balance and detail denominator /100.
Move Points use a distinct token and signed integer, including negative balances;
there is no cap or Apple activity-ring meaning. The detail uses existing balance,
regionID, position and spendable facts, without inventing transaction history.
Unknown is an em dash, not zero. Standard rail values omit denominators and text
labels to stay compact; accessible names and detail screens supply full meaning.
Each source owns its own timestamp/stale state. No new spend, travel or fight
write, merged fake snapshot or duplicate polling owner is introduced.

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

Replace the parchment with the dark gold composition in review image 1 / R06:
black background, a large skill illustration, restrained radial rays behind the
icon, skill name, gold “Level Up!”, and “You are now level N.” The illustration
and native text are separate. No parchment frame or bright full-screen paper.
The master uses Chest, because that is the skill raised by its receipt; it does
not relabel a real Ironroad skill Agility to copy the reference literally.

One final-level message per actually raised skill; native scrolling/dismissal;
no required Next/Skip/Continue or intermediate-level animation. Preserve immutable
receipts, correction exclusions, connection-generation ownership, canonical render
acknowledgement and the existing haptic boundary. Reduce Motion immediately shows
the final static glow and the same facts. Lighting runs once, never continuously.
This user instruction supersedes the earlier parchment visual decision only.

### W5–W11: substantive destinations

| Feature | Required visible outcome | Data prerequisite |
|---|---|---|
| W5 equipment | Full-body paper doll with flanking equipment slots, selected-slot inspection and a recognisable held weapon matching the worn item | Reuse integrated equipment read model; reconcile `/equipment` and fight bag/worn contracts before adding any broader item claim; no mutations |
| W6 clue scroll | One current illustrated scroll, countable progress and actual casket result | Merged current non-expiry/one-open-scroll rules; authoritative Watch read contract, no client-created reward |
| W7 recovery | Moon-led restoration receipt, actual resulting Energy, truthful sleep-data state | Existing privacy-bounded replica; no sleep duration/stage extension |
| W8 history/trends | Date-grouped real receipts, optional complete weekly XP trend | Explicit complete-window aggregate/data contract; no consecutive-day streak |
| W9 next unlock | One real next relevant catalogue/world requirement, or truthful no-next-unlock state | Versioned unlock lookup linked to actual skill/catalogue state; no new reward calculation |

### W5: equipment identity and artwork

The new master uses a proposed full-body pixel-painted character holding the
same weight-plate mace as the real Ironbound Barbell asset. The name remains the
catalogue name; it is not silently renamed to an invented item. Eight slot
positions are inspectable; empty slots use dim outlines, the occupied weapon
slot uses the actual item picture. Selecting an empty slot does not change the
character. Baseline linen, trousers and boots are clothing, not invented equipped
armour or bonuses. Additional authoritative slot types remain inspectable through
the native detail/list; the eight-position arrangement is not a new engine schema.

Production must bind the still, worn slot and item detail to the same appearance
revision and equipment fingerprint. A newer item response cannot retain an older
character render with the wrong weapon. Preserve a matching old snapshot together
or show appearance updating/unavailable. Equipped, unequipped, swapped and missing
asset cases each need native proof. The HTML is one static illustrative loadout;
its candidate is not an approved bake of the real current player.

### W10: 28-slot inventory

Use a scrollable grid of 28 spaces, with item art in occupied cells, a quantity
for stacks, empty spaces visibly empty and equipped state visibly distinguished.
At 46 mm use four columns, at 40 mm three, and at larger text two with readable
names. Tap an occupied space to inspect the item, with a link to Equipment.
The fixed skill grid remains a separate destination. Empty spaces are not rewards,
skills, buttons that do nothing or speculative locked slots.

The current master owns one illustrative item. Native reads must reconcile the
existing general equipment and fight bag models, specify stable slot ordering,
stack identities and whether a worn item remains in this inventory projection.
Clue scrolls stay outside the bag. The server does not enforce the intended
28-slot capacity yet: if a response exceeds 28 occupied spaces, show a labelled
overflow continuation rather than hiding or deleting items. This feature does
not add equip/use/drop/purchase writes or silently impose capacity on the server.

### W11: connection-focused Settings

Remove Skills and Energy navigation from Settings. Say what the Watch is
connected to in the iPhone's words ("Connected to Ironroad.", "Connected to the
test world."), because players have no Prod, Dev or Fly.io (29 December 2026).
Keep separate **Hevy**, **Server** and **iPhone** connection states, **last
successful iPhone sync**, and **Force iPhone sync**.
World comes from the scoped connection configuration; a server that is neither
says "Connected to your server.", never Ironroad. Switching the review control
changes illustrative fixtures only; the production Watch does not switch worlds from this screen.

Hevy status requires server-reported integration health with its own timestamp.
Server status requires an actual result from the configured backend. WCSession
reachability alone proves neither. A stopped server makes Hevy status unverified,
not a fresh green connected badge; historical statuses carry their check time.
An unreachable phone can coexist with a healthy server and vice versa.

Force sync requests the companion's latest permitted configuration/data and
refreshes the appropriate scoped reads. It never triggers Hevy ingestion, workout
replay, XP changes or a new app-write credential. One in-flight request disables
duplicate taps; show pending, acknowledged completion, unreachable phone, timeout
and retry. Update last-success only after a validated response for the active
connection generation is applied. Retain the previous success timestamp on error;
ignore late responses after world/identity changes. Required payload fields and
server-health endpoint must be pinned before the native work order is ready.
The HTML demonstrates these states with a local timer and zero network calls.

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
| Resource targets / compact grouped rail tapped | Correct destination; no write request; no duplicate polling owner | `resourceRoutesReadOnly` |
| First/last Home rows and outer honeycomb cells | Reachable outside reserved island bounds | `islandReachability` |
| No history / bounded incomplete history | Empty/unavailable summary; no invented Today/week total | `activityCompleteness` |
| Skill at 1 / skill at 99 | Correct progress or mastered state using shared curve | `skillLevelBoundaries` |
| Correction / unchanged / decreased levels | Receipt stays factual; no congratulations | `celebrationExclusions` |
| Same event via push/read, or late old render | Existing dedupe and captured acknowledgement remain intact | Existing canonical Watch receipt tests plus `artPreservesReceiptOwnership` |
| Sleep disabled / no data / active / needs attention | Existing distinct connection states; no inferred read-permission denial | `recoveryConnectionStates` |
| Empty equipment / genuine worn item / missing art | Truthful state; visible missing-art defect cannot count as approved art | `equipmentStateAndArt` |
| Equipped item changes while image is loading | Image and item agree on the same fingerprint; no old mace with a new item | `equipmentAppearanceRevision` |
| Inventory 0/1/28/overflow slots; stack changes | All owned items remain visible, stable ordering and correct counts | `inventorySlotProjection` |
| Hevy/server/phone independently unavailable | Separate factual states; no success inferred from a different service | `settingsIndependentConnections` |
| Sync pending/success/error/timeout; double tap | Single request; last success changes only on applied valid reply | `settingsCompanionSync` |
| World/identity changes with sync in flight | Cancel or reject old completion; no state or credentials cross worlds | `settingsSyncScope` |
| Compact / enlarged text / Reduce Motion / VoiceOver | Readable content, reachable controls, unchanged semantics, no forced animation | `watchVisualAccessibility` |

Single sources: resource projections belong to their scoped read owners, skill
facts to shared Core, portraits to their appearance revision, notices to the
versioned content catalogue, art provenance to the asset manifest. The Watch
never awards XP or mutates Health data. Early features issue read requests only; W11 additionally requests the latest
companion transfer without triggering upstream ingestion. The existing receipt
acknowledgement is preserved, not reimplemented.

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
