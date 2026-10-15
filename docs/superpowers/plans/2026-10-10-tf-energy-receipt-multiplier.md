# Workout Energy receipt shows a paragraph of estimate copy → show only the XP multiplier
Status: proposed; no implementation or device verification claimed.
App: Iron Road (6817876444, uk.co.ollie.ironroad); inspected source: 9932471a6ee9ac93748b0a90cdedb66f4ff4dd59 (origin/master, 10 Oct 2026).
Roadmap node: `tf-energy-receipt-multiplier` (area energy, feeds go-game-loop).
Related PRs:
- Companion plan (separate draft PR): `tf-energy-balance-tuning`, effort-based workout cost and slower passive recovery. Independent of this one; either can land first.
- #343 (merged 6 Oct, "Energy corrections with level protection, automatic checks and history") — commit fb5a6bc5b introduced the "ORIGINAL ENERGY ESTIMATE" / "Started at about N/100 Energy · X → Y XP" history wording this report asks to remove.
- #333 (open draft, `sh-energy-truth`, "Energy that tells one story on every screen") — its checklist item "Replace the Energy headline and explanation strings with one shared outcome-copy function … raise the receipt note to a readable size" covers the same strings, but it was written on 4–5 Oct, before #336–#348 added the cached-estimate wording, and it never decided what the receipt should say. It does not cover this change. This plan is the delta: it settles the receipt wording (a multiplier only) and should be cross-referenced from #333 so its builder does not reintroduce sentences. #333's server-published policy table, equipment boosts, strength-standards exclusion and title work are untouched here.
- #348 (merged 6 Oct, "Explain Energy in the app Wiki") — the Wiki already explains tiers and multipliers (`Apps/iOS/PhoneWikiScreen.swift:136-147`), so removing the receipt sentence loses no explanation. Wiki text needs no change for this part.
- #337 (merged, live XP policy) — unaffected; this part changes presentation only.

## Evidence
Submission markers and content hashes:
- `testflight:local-apple:6817876444:AJHNV83GMam8T2Oh3gHVuac` — evidence_sha256 `8560b75e7bc63d77120a114ff7be5e97ccf528456256ead19ff5d03b6c29f858`

Affected build, device, date, surface: build 3581 (≈ master 40b5e6a3, 6 Oct), iPhone (iPhone18,1, iOS 27.0.1), 8 Oct 2026 14:27 UTC; Adventure Log workout row (and, by the same code, the workout detail page and the Home latest-workout panel).

Observed symptom: the tester asked for the Energy copy to be removed because it does not fit and is not relevant, and for it to be shown "just as a multiplier". The attached screenshot is a crop of the right-hand side of the Energy block on a logged workout: a header "ORIGINAL ENERGY ESTIMATE" above the line "Started at about 89/100 Energy · 59,043 → 59,043 XP". A screenshot attached to a different report (issue 12) shows the whole row: on the left a gold boot with "ENERGY COST −19 Energy", on the right "ORIGINAL ENERGY ESTIMATE / Started at about 83/100 Energy · 48,230 → 48,230 XP", directly under the workout's own "+48,230 XP" header. At Normal Energy the before and after XP figures are identical, so the sentence restates the total the row already shows.

Reproduction: reported, not reproduced on device. Traced in source (below); the strings are deterministic for any workout scored from a cached Energy reading.

Coverage limitations: the screenshot is a crop; no device run in this phase.

## Investigation and proposed change
Verified source:
- `Apps/Shared/RecoveryEnergyPresentation.swift:190-201` — `historyHeadline` returns "ORIGINAL ENERGY ESTIMATE" (or "ORIGINAL RESULT · FULL XP") and `historyExplanation` returns "Started at about \(balance)/100 Energy · base → awarded XP" (or "No Energy reading was available, so you earned full XP.") whenever `hasEstimatedOrProvisionalEnergyReceipt` (`:126-130`, policy `energyEvidence` with `evidenceSource` `cachedSnapshot`/`none`). Since Energy went live on 6 Oct every new workout takes this path.
- `Apps/Shared/RecoveryEnergyPresentation.swift:132-185` — `headline` ("FRESH LEGS · 1.10× XP" etc.) and `explanation` ("Started at about N/100 Energy · X → Y XP. Checked next time you open Ironroad.") used on Home.
- `Apps/Shared/RecoveryEnergyPresentation.swift:96-113` — `EnergyReceiptCopy` registers every variant with `DisplayCopyRegistry`, so copy scans see them.
- `Apps/iOS/PhoneAdventureLogScreen.swift:823-899` — `PhoneWorkoutXPContext` / `PhoneWorkoutEnergyCost` render "ENERGY COST −N Energy" on the left and `historyHeadline` + `historyExplanation` on the right; used by the Log row (`:490`) and workout detail (`:615`).
- `Apps/iOS/PhoneHomeScreen.swift:598-615` — Home latest-workout panel renders "N Energy cost", `headline` and `explanation`.
- The payload already carries `multiplier` (numerator/denominator) and `tier` (`Sources/IronroadCore/RecoveryEnergyXP.swift:170-200`), so the multiplier is available without any server change.

Hypotheses: none needed; the copy is intentional from #343, and the request is a product decision to replace it.

Expected behaviour (Ollie, TestFlight 8 Oct, answers 10 Oct): the Energy block on a workout shows the Energy cost and the XP multiplier that applied, nothing else. No starting balance sentence, no before→after XP, no "original estimate" framing. Decisions: the multiplier is written "×1.00" (leading ×, two decimals: ×1.10, ×1.00, ×0.75, ×0.25); the change applies to the Log row, the workout detail page and the Home latest-workout panel together; while a workout's Energy is still pending it shows a muted "×—". The XP formula and the multiplier values are unchanged.

Change steps:
- [x] Claim the roadmap node (`tf-energy-receipt-multiplier`, claimed 10 Oct 2026, pushed to master).
- [x] Add one shared multiplier label on `RecoveryEnergyXPOutcomePayload`, e.g. `multiplierLabel` → "×1.10" / "×1.00" / "×0.75" / "×0.25" from `multiplier` (exactly two decimals, leading ×), with tier colour from the existing `colour`.
- [x] Pending outcome: show a muted "×—" (IronroadStyle.muted) instead of "Base XP is recorded while Energy finalisation is pending." Also replace Home's separate pending sentence (`PhoneHomeScreen.swift:617-620`, "Base XP is recorded and will appear after pre-workout Energy is verified.") only if it sits in the Energy block; leave the skill-breakdown notice alone.
- [x] Provisional (no reading, paid full XP): show "×1.00" like any other Normal result; drop "ORIGINAL RESULT · FULL XP" and its sentence.
- [x] `PhoneWorkoutEnergyCost` (Log row and workout detail): right-hand side becomes a small "XP" caption over the multiplier value, mirroring the left-hand "ENERGY COST / −19 Energy" pair; remove the explanation line. Same for `outcomeNotice` (rows without a debit).
- [x] Home latest-workout panel (`PhoneHomeScreen.swift:598-615`): replace headline + explanation with the same multiplier label, keeping "N Energy cost" on the left.
- [x] Remove the now-unused `historyHeadline`/`historyExplanation`/`explanation` variants and update `EnergyReceiptCopy.registration` so the copy registry lists only what ships.
- [x] Update tests that pin the old sentences: `AppsTests/iOS/PhoneWorkoutHistoryPolicyTests.swift:120-140`, `AppsTests/Shared/EnergyForecastTests.swift`, `Tests/iOSUITests/IronroadWorkoutOutcomeAcceptanceTests.swift`; keep `PlayerCopyDeveloperWordScanTests` green.
- [x] Release-log line in `Apps/Shared/releases.json` (implementer adds it, today's London date), e.g. "Workout Energy now shows just its XP multiplier."
- [x] Add a note on draft PR #333 that the receipt wording is settled as multiplier-only.

Acceptance:
- A presentation test that fails today: for an applied cached-estimate outcome at balances 0, 22, 89 and 100, the Log row's strings are exactly "−N Energy" and the multiplier label, and contain neither "Started at", "→", "ORIGINAL" nor "/100".
- Provisional outcome renders "×1.00" and no "No Energy reading" sentence; a pending outcome renders "×—" in the muted colour.
- Home latest-workout panel shows the same label as the Log row for the same workout.
- Simulator capture of the Log row and workout detail on a 402-point-wide iPhone layout showing the two-column block fits on one line each side with no wrapping.
- No change to any XP value: an existing XP total test for the same fixtures stays green.

Simulator verification (iPhone 17 Pro, iOS 27.0, 10 Oct 2026):
- [x] App-hosted `PhoneWorkoutHistoryPolicyTests` (15) and `EnergyForecastTests` (12) pass.
- [x] 402-point captures of the Log row, workout detail and Home panel at ×1.00, ×1.10 and pending ×— (one line each side, no wrapping).
- [ ] `IronroadWorkoutOutcomeAcceptanceTests` needs the disposable QA server runner; not run here.

Open questions: none. Format, scope and pending state were settled by Ollie on 10 Oct 2026.
