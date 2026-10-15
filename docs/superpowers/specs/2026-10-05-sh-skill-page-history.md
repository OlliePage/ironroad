# A skill page that tells you where you stand: peak, decay, memory and twelve weeks

**Status:** Not built. Brief written 5 October 2026 so this is picked up in due course. This draft PR is its tracking home: build it on this branch (roadmap node `sh-skill-page-history`), tick the checklist, then mark the PR ready.

## Summary

Tapping a skill on the Skills tab should tell the player where that skill stands, not only what level it is. Release 1 (PR #285, TestFlight build 3568) already added the level shown as current over base, a progress bar and "N XP to level M". What is still missing is the other half of the "Checking a skill" concept: three small boxes (Peak, Decay, Memory) and a line graph of the last twelve weeks of XP. This matters because Atrophy (the nightly loss of XP in skills you stop training) and muscle memory (double XP while you climb back to a level you once held) are both live in the game but invisible on the page that would explain them. Most of the data exists on the server already; two figures the Decay box needs do not reach the app yet, so this brief includes a small server addition.

## What the player sees today

The skill page (`Apps/iOS/PhoneSkillDetailScreen.swift`) shows a hero card (icon, name, "CURRENT LEVEL", the stacked current-over-base number and the progress bar with "N XP to level M"), then for a lifting skill the list of lifts and a row called "XP HISTORY", and for every other skill the XP history inline. An "active effects" panel appears only when the player is wearing equipment that affects the skill. Nothing shows the peak, whether the skill is decaying, whether muscle memory is paying out, or how training has trended.

Captures: before, `design/reviews/2026-10-03-app-audit/before/16-skill-chest.jpg` and `17-skill-xp-ledger.jpg`; after Release 1, `design/reviews/2026-10-03-app-audit/after/PC4/16-skill-chest.jpg`. The canvas artboard is "Checking a skill" at https://claude.ai/artifact/A5914tKZUcovcV7TP3HPES. The register findings that Release 1 closed are F20 ("'69 / 99' reuses the slash that means current over base on the grid") and F21 ("No XP to next level or progress on the skill's own page"); F22 ("'XP LEDGER' is a developer word") closed in PC8. The register still says "open" for all three; that is stale.

The concept board (`ConceptSkillPage.dc.html`, labelled "Half built") shows one phone, top to bottom, for the Chest skill:

1. The page title "SKILLS" and a "‹ Back" link.
2. The hero card: the Chest icon in an octagonal stone tile, "CHEST", the level as "69" over a small "69", a green progress bar at 62%, "62% to level 70" on the left and "41,180 XP to go" on the right. This part is built.
3. Three boxes in a row, each with a small grey label, a value and a caption: **PEAK 69 "today"**; **DECAY "Safe" "for 21 days"**; **MEMORY "None" "nothing lost"**. Not built.
4. A card headed "LAST 12 WEEKS" with "XP PER WEEK" at its right: a gold line graph on a dashed midline, a faint gold fill under the line, a small square marker on each weekly point, the latest point in bright yellow, and the captions "12 weeks ago" on the left and "this week" on the right. In the sample the line rises overall and has one rest week dropping to zero. Not built.
5. The lift card ("Bench Press, best 79.3 kg, 60 TIMES") and an "XP HISTORY ›" row, both built.

The side notes say the twelve weeks are "a line, so a good month looks like one and a rest week shows as a dip, without judgement", that the existing pause setting would show in these boxes when it is on, and that the page "reports what happened. It never tells you what to train." The XP-to-go figure and the weekly values in the concept are illustrative.

## Ollie's decisions

- Concept feedback on the canvas, 3 October 2026: the level reads current over base like the grid (69/69), and "the twelve weeks are a line graph, not bars".
- Design ruling, 3 October 2026: "nothing pauses atrophy", the existing Settings pause being the one exception. Real muscles decay, so potions and shakes must never freeze decay. The Decay box must therefore only ever show the Settings pause, never any other cause of "safe".
- The skill page keeps to reporting. It does not recommend training (concept note).
- Repository rule (CLAUDE.md, 4 October 2026): no accessibility work. Use fixed text sizes and keep only `.accessibilityIdentifier`.

## What to build

### What the player gets

Below the hero card, in this order: a row of three boxes, then (above or below the lifts, `[ASSUMPTION]` below the hero and above the lifts, matching the concept) the twelve-week graph card.

- **Peak** shows the highest level the skill has reached through training, ignoring decay. "today" when the current level equals it, otherwise a caption such as "you are 3 below" (wording for Ollie to approve on the review build).
- **Decay** shows "Safe" with the days left before decay would start when the skill is inside its grace period, "Decaying" with the XP lost so far when it is not, and "Paused" when the Settings pause is on.
- **Memory** shows "None" with "nothing lost" when current level equals peak. When current is below peak, muscle memory is paying out, so it shows "Active" with a caption saying XP counts double until the player is back at the peak.
- **Last 12 weeks** draws XP earned in each of the last twelve calendar weeks as a line with markers, fill and the two captions above. A week with no training is a zero point, not a gap.

### Technical approach

**What the app can already read.**

- The skills read (`GET /skills`, `SkillPayload` at `Sources/IronroadCore/SkillsPayload.swift:7-47`) already carries `peakLevel` (line 23, built from `SkillTotals.peakLevel`, `Sources/IronroadCore/SkillTotals.swift:54`) and `decayed`, the total XP Atrophy has removed (line 19). Muscle memory is active exactly when `level < peakLevel`, because the bonus pays while the total is below the XP at which the peak level starts (`Sources/IronroadCore/MuscleMemory.swift:70-114`).
- The app throws both away. `SkillGridViewModel` builds each `SkillSnapshot` (`Apps/Shared/PreviewSkillState.swift:12-42`) from `earnedXP`, `grantedXP`, `totalXP` and `xpToNextLevel` only (`Apps/Shared/SkillGridViewModel.swift:241-262`). Add `peakLevel` and `decayedXP` to `SkillSnapshot` and fill them there, in the seed state at `:305-330`, and in `PreviewSkillState`.
- `decayDaysRemaining` on `SkillSnapshot` is hard-coded to `nil` for every server-backed snapshot (`SkillGridViewModel.swift:255` and `:321`). It is not a working source for "Safe for 21 days". `decayWarning` is only the 24-hour forecast (`Sources/IronroadCore/SkillDecayForecast.swift`).

**What is missing and must be added on the server.**

1. Days until decay starts, per skill. Decay's clock is the skill's last earned-XP event (`lastFedAt`) plus the grace period for its group: 21 days for lifting, 7 for cardio and flexibility, 14 for prayer (`SkillDecay.Rules`, `Sources/IronroadCore/SkillDecay.swift:45-85`). The pause moves that date, and `SkillDecay.graceEndInstant(lastFedAt:graceDays:pausedIntervals:)` (`SkillDecay.swift:316-340`) already computes the correct instant, which the nightly store and the projection both use. Expose its result as a new optional `decayStartsAt: Date?` per skill, and add an optional per-skill field or an additional section (builder's choice, but keep it optional so older apps decode, matching how `decayed` and `peakLevel` were added; see the decoder comment at `SkillsPayload.swift:51-55`). The pause state itself is already served by `GET /decay/pause` (`Sources/IronroadServer/WebhookRouter.swift:2490`) and held in the app by `Apps/iOS/PhoneDecayPauseStore.swift`; reuse that for "Paused".
2. Weekly XP for twelve weeks. Do not compute this on the phone from the ledger rows: `GET /skills/:skill/ledger` returns at most 100 awards (default 50; `SkillLedgerConstants` at `Sources/IronroadServer/Stores.swift:373-377`), and a lifting skill splits each workout into one row per exercise, so twelve weeks can exceed the page. Add an optional `weeklyXP: [WeeklyXPPayload]` (week start date, XP earned) to `SkillLedgerPayload` (`Sources/IronroadCore/SkillLedgerPayload.swift:128-156`), filled in `SQLiteSkillLedgerStore.entries` (`Sources/IronroadPersistence/SQLiteSkillLedgerStore.swift:35-`) from the same earned-XP table the awards come from. Count earned XP only, not granted XP or decay, so the graph is "what training you did" (`[ASSUMPTION]`; the concept says "XP per week"). Always return twelve entries, zero-filled. Define the week boundary once (Monday to Sunday in the player's time zone is `[ASSUMPTION]`; check how the Log and the diaries define a week and match them).
3. The muscle-memory ledger gap documented at `SkillLedgerPayload.swift:61-73` (the ledger has no row for the bonus XP) is a separate, known problem; do not fix it here, but do not let the weekly series quietly include or exclude muscle-memory XP without saying which in a code comment. `[ASSUMPTION]` exclude it, since the graph reports training, and muscle memory is a bonus paid on top.

**App side.**

- Add a small `PhoneSkillStandingRow` (three boxes) and a `PhoneSkillWeeklyGraph` view in `Apps/iOS/`, placed in the `VStack` in `PhoneSkillDetailScreen.body` (`Apps/iOS/PhoneSkillDetailScreen.swift:41-62`) after `hero`. Reuse `IronroadStyle` colours, `gameFont` and the `stoneSurface` card used by the hero (`:140-148`). There is no chart code anywhere in `Apps/` today, so draw the line with SwiftUI `Path` and `Shape`; do not add the Charts framework unless Ollie wants it, since the concept's square pixel markers and fill are a custom look.
- Fetch the weekly series through the existing `PhoneSkillLedgerViewModel` (`PhoneSkillDetailScreen.swift:212-`), which already refreshes on pull-to-refresh and after a workout finalises, so the graph updates with the page.
- Whole numbers with thousands separators for every XP figure, via `XPFormat.whole` (Core), per PC2.
- Keep copy to what happened; no instruction to train.

## Out of scope

- Telling the player what to train (the concept's "Keeps to" note), and any warning on the grid (that is `nt-decay-warning-ux`, already built).
- Changing how Atrophy or muscle memory work, including the pause cap.
- The ledger's missing muscle-memory row (known gap, `SkillLedgerPayload.swift:61-73`).
- Per-lift graphs (the lift page has its own history, node `sh-lift-history`).
- Any chart other than the twelve-week XP line; no trophy room (rejected 4 October).

## Depends on and blocks

- Depends on `sh-audit-punchcards` (PR #285 and the PC cards): the skill page's hero, `StackedLevel` and progress bar come from there and are shipped.
- Depends on `pr-pause` (merged): the Settings pause and `graceEndInstant` supply the "Paused" state and the corrected grace date.
- Depends on `nt-decay-warning-ux` (merged): the ledger already carries Atrophy rows and the `X-Ironroad-Decay-Ledger` header.
- Blocks nothing. It feeds `qa-audit-closeout` only as a recapture of the "Checking a skill" screen.

## References

- Concept board: `ConceptSkillPage.dc.html` ("Checking a skill"), at https://claude.ai/artifact/A5914tKZUcovcV7TP3HPES.
- Register: `docs/product/2026-10-03-app-audit-register.json` (F20, F21, F22).
- Plan: `docs/superpowers/plans/2026-10-03-app-audit-punchcards.md` (PC2 formatter, PC4 skill page).
- Captures: `design/reviews/2026-10-03-app-audit/before/16-skill-chest.jpg`, `.../after/PC4/16-skill-chest.jpg`.
- Reference branch: closed PR #286, `origin/claude/eloquent-mccarthy-pzms2x`. Its PC4 skill-page work covers only the hero and progress bar already shipped; the side-by-side verdict is in `/Users/olliepage/Developer/ironroad/.claude/state/audit-branch-comparison.md` (row F21: keep A's version, B's label shrinks, which the audit removes). There is no history-box work on that branch to port.
- Code: `Apps/iOS/PhoneSkillDetailScreen.swift`, `Apps/Shared/PreviewSkillState.swift`, `Apps/Shared/SkillGridViewModel.swift`, `Sources/IronroadCore/SkillsPayload.swift`, `SkillTotals.swift`, `SkillDecay.swift`, `MuscleMemory.swift`, `SkillLedgerPayload.swift`, `Sources/IronroadPersistence/SQLiteSkillLedgerStore.swift`, `SQLiteSkillDecayStore.swift`, `Sources/IronroadServer/WebhookRouter.swift` (ledger route at `:274`, pause at `:2490`).
- Specs: `docs/superpowers/specs/2026-09-15-decay-pause-design.md`, `docs/superpowers/specs/2026-09-23-decay-warning-ux-design.md`, `ironroad-app-spec.md` (Atrophy section).

## Acceptance and proof

- Chest at 69/69 shows PEAK 69 "today", DECAY "Safe" with a day count, MEMORY "None". A skill whose current level is below its peak shows the lower current level in the decay colour, PEAK at the higher level, DECAY "Decaying" with XP lost, MEMORY "Active".
- With the Settings pause on, DECAY reads "Paused". With no pause and no other mechanism, nothing else can make it read "Safe" beyond the grace date (guard against the "nothing pauses atrophy" ruling being worked around).
- The graph always has twelve points; a week with no training sits at zero; a player with no history sees twelve zero points and no crash.
- A server test seeds earned XP across thirteen weeks (including a skill with more than 100 per-exercise rows) and asserts exactly twelve zero-filled weekly entries with the right sums. A client test decodes a ledger payload without `weeklyXP` and without `decayStartsAt` (an older server) without failing.
- A scan or unit test asserts the Decay box's date comes from `graceEndInstant`, not a second formula.
- After captures, saved in `design/reviews/2026-10-03-app-audit/after/skill-history/`: a trained skill (Chest), a decaying skill, a paused state, a brand-new skill with no history. Review them side by side with the concept frame, not the text of this brief.
- Release-log line (`Apps/Shared/releases.json`): "Each skill page now shows your peak, decay, muscle memory and twelve weeks of XP." (80 characters)

## Open questions for Ollie

- Should the twelve-week line count only XP earned from training, or also XP granted by lamps and diary rewards? This brief assumes training only.
- Should the weekly total be shown as a number on tap (for example "62,400 XP, week of 21 September") or is the line alone enough?
- Peak caption wording when the skill is below its peak (for example "you are 3 below"), since the concept only shows the "today" case.

## Checklist

- [ ] Add `peakLevel` and `decayedXP` to `SkillSnapshot` and fill them from `SkillPayload`; update seed and preview states.
- [ ] Server: expose `decayStartsAt` per skill from `SkillDecay.graceEndInstant`, optional on the wire, with a decode test for older payloads.
- [ ] Server: add the zero-filled twelve-week `weeklyXP` series to `SkillLedgerPayload`, with the thirteen-week and over-100-rows test.
- [ ] Build the three-box row and wire the Peak, Decay (including Paused from `PhoneDecayPauseStore`) and Memory states.
- [ ] Build the twelve-week line graph in SwiftUI `Path`, matching the concept (markers, fill, dashed midline, latest point highlighted).
- [ ] Guard tests green; `./scripts/test.sh` passes; roadmap claim made on this branch.
- [ ] Take the four after captures and save them under `design/reviews/2026-10-03-app-audit/after/skill-history/`.
- [ ] Add the release-log line to `Apps/Shared/releases.json`.
- [ ] Ship in its own TestFlight build (`make update`).
- [ ] Update the audit canvas artboard "Checking a skill" and release roadmap node `sh-skill-page-history` (`claim.py --release`).

## Review-build caption decision — 15 October 2026

Ollie approved **“At peak”** and **“N levels below”** (with the actual gap),
in direct response to the native trained/decaying captures: “Approve these captions”.
This supersedes the illustrative “today” / “you are 3 below” wording above and
clears the requested wording review. It does not clear final UI/runtime or release gates.
