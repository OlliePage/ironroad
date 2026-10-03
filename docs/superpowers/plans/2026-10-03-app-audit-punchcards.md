# Audit punchcards: every finding fixed at its root, and proven

> **For agentic workers:** REQUIRED SUB-SKILL: use superpowers:subagent-driven-development or superpowers:executing-plans. One punchcard per pull request, worked in order. Steps use checkbox (`- [ ]`) syntax.

**Roadmap node:** `sh-audit-punchcards` (shell). It absorbs `sh-in-frame-standards-collections`, now paused.
**Register:** `docs/product/2026-10-03-app-audit-register.json`. These are the 50 findings from the 3 October audit, each traced to a file and line on master `9a893a0a`.
**Evidence:** the audit canvas is <https://claude.ai/artifact/A5914tKZUcovcV7TP3HPES>, and the "before" captures are in `design/reviews/2026-10-03-app-audit/before/`.

## Goal

The audit captured every screen a TestFlight player can reach and recorded 16 faults and 34 polish items. Traced in code, they come from ten causes rather than 50 separate defects. Each cause gets one punchcard. A card fixes the cause once, at the root. It also adds a guard: a test that fails if the same kind of problem reappears anywhere in the app, not only on the screen where it was seen. It then proves the result with "after" captures of the same screens, taken the same way as the "before" ones.

The work is finished when the register has no `open` or `unproven` finding. Every finding must end as `closed` (with its guard and after-capture recorded), `not-a-fault` (with the reason) or `decided` (with Ollie's ruling).

## How proof works

1. **The register is checked by a test.** Card PC0 adds `RegisterTests`. It fails if:
   - any finding lacks a root and card;
   - a `closed` finding names a guard test that does not exist in the repository;
   - a `closed` finding names an after-capture file that does not exist;
   - a `not-a-fault` or `decided` finding has no recorded reason.
   So a finding cannot be marked closed by assertion.
2. **The capture run is repeatable.** Card PC0 writes down the exact capture procedure that produced the "before" set and fixes the QA server so it runs on master: the rig, the sample history, the simulator and the screen sequence. Each card re-runs the steps for its own screens and saves the results under `design/reviews/2026-10-03-app-audit/after/<card>/`.
3. **Guards find recurrences beyond the audited screens.** Most guards are source scans, which read the app's Swift files and fail on a banned pattern, for example a system font in a player screen. Existing exceptions are listed in an allowlist that may only shrink. A new screen therefore cannot reintroduce the cause either.
4. **The final card repeats the whole audit.** The last step re-runs all 29 captures and puts each "after" beside its "before" on the audit canvas.

## Findings owned elsewhere

Two sessions claimed overlapping work earlier on 3 October. Their findings stay in this register, so closure is checked in one place, but they are fixed in those sessions' own plans:

- `sh-first-run-truth` owns F01 (the wordless gate), F04 (the Setup pill) and F05 (the Energy forecast versus the server's policy). See `docs/superpowers/specs/2026-10-03-first-run-and-truth-design.md` on `claude/sh-first-run-truth`.
- `nt-celebrations` owns F30 and F33 (the casket opening in a system sheet with no reveal). Its spec places the casket inside the stone-and-bronze frame.

When either lands, PC0's register test is updated, and the finding is closed against that pull request's guard and capture.

## Already settled

- **F29** (Drop between Equip and Examine) is `not-a-fault`. Drop asks for confirmation, and the order is the approved design of 23 September.
- **F49** (a swipe closed Settings) is `unproven`. PC5 must reproduce it before fixing or dismissing it.

## Decisions for Ollie before the cards that need them

1. **The house font's licence (F50, blocks PC1).** `Apps/Shared/Fonts/README.md` says `runescape_uf.ttf` has conflicting CC BY-ND terms and is "for the local prototype only; do not submit a build containing it for public distribution". It is used at 348 places and ships in TestFlight builds. The options are to clear the licence with its author, or to move the house face to a licence-clean pixel font. Pixelify Sans is already bundled under the OFL, but its 5 reads as S (F37), so it would need checking or replacing.
2. **Armour and the catalogue (F26, F34, gate PC10).** These need `it-self-serve-catalogue` and `it-progression-contracts`. Should they be scheduled now, or should PC10 close only the art and lookup findings (F31, F46) and leave F26 and F34 open against those nodes?

## Order

PC0 comes first. Then the small, isolated cards (PC2, PC3, PC4), then the shell (PC5), then truth and copy (PC7, PC8), then connection (PC9), then presentation (PC6). PC1 follows once the font decision is made, and PC10 depends on the catalogue answer.

---

### PC0 · The register test, the capture run and a working QA server

**Closes:** none directly; it makes every other card provable.
**Cause:** the QA server cannot start on master. `Sources/ironroad-qa-server/Entrypoint.swift` drops `activityScoringEnabled`, and `ServerComposition.build` refuses to boot when scoring version 6 carries activity rules without it. That fix is written and tested on `claude/design-audit-captures` and moves here.

- [ ] Bring the QA server fix and its `QAServerConfigurationTests.activityScoringGate` test onto this branch (node `qa-rig-activity-flag`).
- [ ] Add `Tests/IronroadCoreTests/AppAuditRegisterTests.swift`, which locates the repo via `#filePath` as `ReleaseLogFileTests` does, and enforces the four rules under "How proof works".
- [x] Commit the 20 "before" captures (JPEG, about 5.4 MB) to `design/reviews/2026-10-03-app-audit/before/`, with a README listing the build, the data and each screen.
- [ ] Write `design/reviews/2026-10-03-app-audit/capture-runbook.md`, covering the exact rig commands, the simulator, the Settings entry and the tap sequence for each of the 29 screens. Pass the simulator to `ironroad-qa` explicitly, never via `booted`.
- [ ] `./scripts/test.sh` green.

### PC1 · One house face and named text styles (R1). Waits on decision 1.

**Closes:** F07, F28, F37, F38, F44, F50 (and the font half of F47).
**Cause:** the app has one pixel font, `IronroadStyle.gameFont`, but no shared text or icon styles. There are 418 system-font call sites in iOS and 98 in watchOS, against 348 game-font sites. A second pixel family (`celebrationFont`, Pixelify Sans, 25 sites) was added with no single-face rule. Collections rows take SF Symbol names (`PhoneAdventureLogScreen.swift:244,254,263`).
**Root fix:** a single licence-clean house face, plus named styles in `IronroadStyle`: title, label, body, number and link. A `SectionLabel` view and a pixel `IconAsset` replace hand-written `.font(.system).tracking()` and `systemName:` in player screens.
**Guard:** `PlayerTypographyScanTests` fails on `.font(.system(`, semantic text styles, `celebrationFont` or a non-chevron `systemName:` in `Apps/iOS` and `Apps/watchOS` player views. Existing sites go in `typography-allowlist.txt`, which may only shrink, and this card empties it for the audited screens. A second test checks that `Apps/Shared/Fonts` holds only licensed faces, each with its licence file.
**Proof:** recapture Home, Inventory, the diary visit, Collections and the strength standards.

- [ ] Ollie's decision on the face recorded in the register (F50).
- [ ] Styles added; the audited screens migrated; the allowlist reduced.
- [ ] Guard tests added and green; captures saved; F07, F28, F37, F38, F44 and F50 closed in the register.

### PC2 · One XP formatter and one XP view (R2)

**Closes:** F17, F23, F40.
**Cause:** there are four iOS XP formatters. `PhoneHomeXPFormat` and the outcome screen's `xpText` show whole XP. `PhoneSkillXPFormat` (`PhoneSkillDetailScreen.swift:1658-1664`) and `PhoneLogFormat` (`PhoneAdventureLogScreen.swift:1778-1784`) show up to two decimal places, even though `PhoneLogFormat`'s own comment says whole XP. XP also appears in four type styles.
**Root fix:** `XPFormat` in `Apps/Shared` (whole XP, grouped, rounding half to even) and an `XPAmount` view with a fixed size set. The four formatters are deleted.
**Guard:** `XPFormatTests` checks that 16,434.61 renders as "16,435" and 227,016.8 as "227,017". `XPFormatScanTests` fails on `fractionLength(0...2)` or a new `*XPFormat` type in `Apps/`.
**Proof:** recapture the scrolled Home, the Chest XP history and the Log receipt.

- [ ] Shared formatter and view; all 31 call sites moved; old formatters removed.
- [ ] Guards green; captures saved; findings closed.

### PC3 · Text that fits: line limits, priority and reserved space (R3)

**Closes:** F25, F27, F39, F41.
**Cause:** text sits in shrinking containers with no line limit, layout priority or reserved space. Specifically:
- receipt tiles shrink both the name and the XP (`PhoneAdventureLogScreen.swift:1546-1597`);
- ledger rows have no line limit (`PhoneSkillDetailScreen.swift:680-770`);
- titles are uppercased with no limit (`:448-452`, and similar at about lines 1058, 2056 and 2094);
- the Kinetics count is overlaid on enlarged art (`KineticsInventoryIcon.swift:9-18`).

**Root fix:** a shared `TileLabel` with the name above the value, so neither shrinks. A `lineLimit(1–2)` rule for titles, using mixed case for routine titles. A badge slot that reserves space for the count.
**Guard:** `SkillNameFitTests` renders all 15 skill names in the receipt tile at default and large type and asserts none truncates. `UppercasedTitleScanTests` fails on `uppercased()` with `gameFont` and no `lineLimit`. A badge test checks that a four-digit count does not intersect the art.
**Proof:** recapture the Log receipt, the Chest XP history and the Inventory.

- [ ] Shared label and badge; sites migrated.
- [ ] Guards green; captures saved; findings closed.

### PC4 · Finish the half-migrated components (R4)

**Closes:** F03, F18, F20, F21, F24, F43.
**Causes:**
- The grid moved to `StackedLevel`, whose comment says the "/99" denominator "says nothing", but the skill page still shows `level / maximumLevel` (`PhoneSkillDetailScreen.swift:152-158`).
- Workouts rows hide the system link chevron, but Collections rows don't (`:238-260` against `:331`).
- The within-level progress bar is unlabelled (`PhoneSkillGridScreen.swift:100-104`).
- The skill page shows no progress at all.
- Lifts without art fall back to a bare "#n" (`:902-913`).
- The phone and Watch Home heroes were written separately, so the phone leads with Power level and the Watch with Total level (`PhoneHomeScreen.swift:93-100`, `WatchCharacterHomeScreen.swift:20-29`). Ollie confirmed on 3 October that this disagreement is a bug.

**Root fix:**
- The skill page uses `StackedLevel` and the grid's progress component, with a "to level N" label and XP remaining.
- All `NavigationLink`s in `List` rows hide the system chevron and draw the card's own.
- Lifts with no art fall back to a generic pixel lift icon.
- One shared headline model feeds the phone Home, the Watch Home and the complication, so all three lead with the same number.

**Guard:** `MaximumLevelDenominatorScanTests` fails on `maximumLevel` rendered as a denominator. `ListLinkIndicatorScanTests` fails on a `NavigationLink` in a `List` without `navigationLinkIndicatorVisibility(.hidden)`. An accessibility-value test checks the bar reads "N percent to level M". A test asserts the phone and Watch Home models expose the same headline metric.
**Proof:** recapture Skills, the Chest page, the Chest XP history, Collections, and phone and Watch Home.

- [ ] Skill page header and progress; link indicator; bar label; fallback icon.
- [ ] Guards green; captures saved; findings closed.

### PC5 · One chrome contract for the shell (R5)

**Closes:** F02, F06, F10, F19, F35, and F49 once reproduced.
**Cause:** what the capsule shows is decided per destination (`PhoneRootScreen.swift:75` drops it on Skills, and `:346` drops Power level on Equipment). Unconnected values render as dashes (`:1690,1696`). The shell is sized from a `GeometryReader` with no keyboard rule (`:240-249`, and zero `ignoresSafeArea(.keyboard)` in the repo). The panel's viewport clips hard (`PhoneShellOverlay.swift:211-216`).
**Root fix:** a `ShellChrome` value that every destination shares, so the capsule shows the same four facts everywhere, with one "not connected" presentation. The shell ignores the keyboard safe area, and the panel scrolls the focused field into view. The viewport gets a fade at its bottom edge.
**Guard:** `ShellChromeTests` iterates every `ShellDestination` and asserts four capsule facts and no dash when unconnected. A UI test focuses a Settings field and asserts the rail frames are unchanged. A UI test asserts that no destination's first hidden section starts within 20pt of the clip. A UI test reproduces F49, then either closes it with a fix or marks it `not-a-fault`.
**Proof:** recapture the gate, Skills, Equipment, Settings with the keyboard open, and Home.

- [ ] `ShellChrome`, keyboard rule, viewport fade; F49 reproduced or dismissed.
- [ ] Guards green; captures saved; findings closed.

### PC6 · An in-frame container for detail screens (R6)

**Closes:** F45, F47. F30 and F33 are tracked here but owned by `nt-celebrations`.
**Cause:** feature screens present their own system sheets and menus of links. There are 10 `.sheet(` and 4 `.fullScreenCover(` calls in player iOS code. The strength standards are built from default SwiftUI styles. Collections is a two-link menu inside `if let itemLog, let pets`, so it renders nothing if either store is missing.
**Root fix:** `InFrameDetail`, an overlay inside the panel with the shell's header and back control, following the existing `PhoneClueScrollParchment` precedent (`PhoneInventoryScreen.swift:131`). Collections opens straight onto the item collection with Pets as a second section. The strength standards are rebuilt as pixel rows in the diary style.
**Guard:** `PresentationScanTests` fails on a new `.sheet(` or `.fullScreenCover(` in player code outside a shrinking allowlist. A test checks that Collections is never empty when a store is missing.
**Proof:** recapture Collections and the strength standards, plus the casket once `nt-celebrations` lands.

- [ ] Container built; Collections and standards moved into it; allowlist reduced.
- [ ] Guards green; captures saved; findings closed.

### PC7 · The server's facts drive the copy (R7)

**Closes:** F15, F16, F36, F42, F48. F05 is tracked here but owned by `sh-first-run-truth`.
**Causes:**
- The Energy forecast is computed from the balance alone, with hard-coded multipliers (`PhoneEnergyCard.swift:136-138`, `RecoveryEnergyPresentation.swift:158-165`).
- Workout receipts read a per-row policy, and rows written before migration v33 default to `energyEvidence` (`Database.swift:1546`), which expires to "Energy unavailable".
- The Energy card prints the raw Hevy title (`PhoneEnergyCard.swift:104-112`).
- Equipment boosts are hard-coded for the barbell (`PhoneEquipmentScreen.swift:~679`).
- The strength-standards matcher is barbell-only, and the screen gives one message for both "no lift" and "lifts that don't count" (`StrengthStandards.swift:156-165`).

**Root fix:**
- The server publishes its finalisation policy and multiplier table, and every Energy surface renders from that.
- Legacy `energyEvidence` rows are normalised once the policy is neutral.
- One shared outcome-copy function feeds Home, the Log and their details.
- Workouts get a derived display title.
- Boost rows are built from the catalogue's `xpBoosts`.
- The standards payload carries a count of near-miss sets and the exclusion reason.

**Guard:**
- With a neutral policy, no Energy surface renders any multiplier other than 1.00 at any balance from 0 to 100.
- No outcome copy contains "unavailable" or "evidence" under a neutral policy.
- No Energy string contains a fixture's raw routine title.
- Every `xpBoosts` entry produces a non-dash row.
- A dumbbell-bench fixture produces exclusion copy.

**Proof:** recapture Home, the scrolled Home, the Log receipt, Equipment and the strength standards.

- [ ] Server policy endpoint and client; legacy normalisation; shared outcome copy; titles; boosts; exclusion reason.
- [ ] Guards green; captures saved; findings closed (F05 with `sh-first-run-truth`).

### PC8 · The copy registry covers what the app says (R8)

**Closes:** F13, F14, F22, F32.
**Cause:** `DisplayCopyRegistry` scans content tables only, and its header puts app literals out of scope. It has no developer-word rule, so "XP LEDGER" is used at `PhoneSkillDetailScreen.swift:508` and in `LiftRecordCopy.swift:119`. Inbox rows join every gain into one sentence and treat Power as a skill (`PhoneLevelUpSequence.swift:66-80`). They take the first skill's icon (`PhoneNotificationOverlay.swift:118-132`). Fragments have no examine text, and the five-to-unlock rule is never shown.
**Root fix:**
- Extend the registry to scan player-facing literals in `Apps/` against a developer-word list ("ledger", "payload", "snapshot", "evidence").
- Rename "XP LEDGER" to "XP HISTORY".
- Inbox rows lead with the headline gain, list the rest on a second line, show Power on its own line, and use a shared level-up icon for multi-skill rows.
- Fragments get examine text, for example "Collect five to unlock the Iron Frame set".

**Guard:** `DisplayCopyRegistryTests` gains the app-literal scan. `historyCopy` never mixes `.fitness` into the skill list. Multi-gain rows use the shared icon. Every `.fragment` item has examine text.
**Proof:** recapture the Inbox, the Chest page and the casket contents.

- [ ] Registry scan and word list; renames; inbox rows; fragment text.
- [ ] Guards green; captures saved; findings closed.

### PC9 · Connection for players (R9)

**Closes:** F08, F09, F11, F12. F01 and F04 are tracked here but owned by `sh-first-run-truth`.
**Cause:** the Connection page shows the same controls whether or not the build carries keys (`SettingsScreen.swift:283-331`). The setup code is folded away (`:347-420`). The key fields are marked as passwords (`:408-419`). Saving a connection re-arms the inbox's launch rule (`PhoneOutcomeInbox.swift:296-321`).
**Root fix:**
- A build with keys shows only a world picker and a connected line, with the address and keys under a developer section.
- A build without keys shows the setup code first.
- The key fields use `.textContentType(.none)`.
- A connection change shows a waiting banner and never opens the inbox. The welcome card from `sh-first-run-truth` takes the first-arrival role.

**Guard:**
- A UI test with bundled fixture keys asserts no address field and no key disclosure.
- A test asserts the setup code is visible without the disclosure when there are no keys.
- A scan fails on `textContentType(.password)` in `SettingsScreen.swift`.
- An inbox test asserts that `invalidate` followed by refresh with 20 unseen does not open the inbox.

**Proof:** recapture the Connection page with and without bundled keys, the key entry, and the moment after connecting.

- [ ] Coordinate with `sh-first-run-truth` so the two plans do not change the same Settings code twice.
- [ ] Build changes; guards green; captures saved; findings closed.

### PC10 · A catalogue that is complete and has art (R10). Gated on decision 2.

**Closes:** F31, F46. F26 and F34 depend on the catalogue nodes.
**Cause:** the item catalogue lives in code. `EquipmentItemID` has one case, and the drop table has one row (`Equipment.swift:3-5,266-272`), against 48 approved artworks in `design/items/approved/armoury-v1`. The art lookup is split: `ItemArtworkAsset.name` holds the special cases, but the item log calls `Image(entry.assetName)` directly (`PhoneItemLogScreen.swift:120`). `ItemCatalog` derives `Item_<id>` names for assets that don't exist, so fragments fall back to a cardboard box. Equipment models the weapon slot only.
**Root fix:** every screen draws item art through `ItemArtwork(itemID:)`. Fragments get art. Then `it-self-serve-catalogue` turns the catalogue and drop table into data, and `it-progression-contracts` opens the armour slots.
**Guard:**
- `CatalogueArtTests`: every `ItemCatalog` and `ItemLogCatalogue` entry resolves to a real asset through the one lookup, with a shrinking allowlist of known gaps.
- `ApprovedArmouryRegisterTests`: every `armoury-v1/catalogue.csv` row is either registered as a game item or listed as deferred with a node.
- A test that every owned item with a slot has an Equip path, once the contracts land.

**Proof:** recapture the item collection, the casket contents, the Inventory and Equipment.

- [ ] Ollie's answer on decision 2 recorded.
- [ ] Single art lookup; fragment art; guards green; F31 and F46 closed.
- [ ] F26 and F34 closed when their nodes land.

### Closing step · Repeat the audit

- [ ] Re-run all 29 captures with `capture-runbook.md` on the then-current master.
- [ ] Add each "after" beside its "before" on the audit canvas.
- [ ] `AppAuditRegisterTests` green, with no `open` or `unproven` finding.
- [ ] Release `sh-audit-punchcards` to merged, then live once the after-captures are from a TestFlight build.
