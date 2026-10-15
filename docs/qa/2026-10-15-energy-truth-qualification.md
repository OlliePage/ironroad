# Energy presentation qualification, 15 October 2026

Implementation checkpoint `8ef0a794`, normally integrated with current master at `13048931ade1bf12510e9d0e8e40e258e1e4ecdf`. The subsequent production change is one guard in `PhoneWorkoutXPContext`: pending explanations belong to the existing empty XP breakdown, so the context prints explanations only for settled outcomes. Home pending copy and saved multipliers are unchanged by that correction.

## Changes and boundaries

- The existing `/sync` response now carries an optional validated policy table, generated from the same scoring rules as the server. A valid current table wins; older responses retain the existing live-policy or newest-saved-policy fallback. Malformed optional tables cannot discard the rest of sync status.
- Forecasts explicitly say **NEXT WORKOUT**. Saved receipts say **WORKOUT XP** and use their original multiplier. Current policy never rewrites a past outcome. The Energy explainer's multiplier paragraph also reads the table.
- Only the Energy card derives the shortened workout title. Home's latest-workout title and Log retain the recorded title.
- Equipped boost rows come from actual resolved equipped catalogue effects, including exercise restrictions. The summary precedes the figure. A stale barbell hidden by bag equipment contributes no advertised boost.
- The diary's strict barbell standards count known same-movement equipment exclusions. Unknown/custom, unrelated movement, warm-up and invalid sets cannot create an exclusion. Completion rules are unchanged.
- Shared pending copy and the settled-explanation hooks use the house font at 11pt. The existing multiplier is 15pt with a 12pt caption.

The brief's assumed legacy misclassification is not established by schema history: genuine applied Energy outcomes and deadline settlements predate v33. Root confirmed there is no reliable repair predicate or repair receipt. **v80 remains unused.** Existing policies, XP and immutable calculation receipts are preserved; the migration guard checks that old facts remain unchanged and no legacy calculation receipt is invented. No production data was queried or changed.

The optional read-only `neutralReason` identifies only a proven historical reading deadline from persisted settlement facts. Modern immediate cached estimates with `evidence_source = none`, phone-declared unavailable readings and immediate-neutral policy do not imply a missed deadline. The proposed deadline sentence remains **unapproved and unimplemented**. No elapsed time was treated as approval.

## Verification

Raw receipts live under `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-energy-truth/verification/`.

| Gate | Exact scope and result |
| --- | --- |
| Focused host | `focused-final.log`: 73 definitions / 10 suites, exit 0; both policy guards each exercise all 126 supported balances. |
| Full integrated host | `integrated-130-host.{json,log}`: source 13048931, 4,120 definitions / 484 suites / 9 targets, exit 0. |
| Generic native | `integrated-130-native.{json,log}`: source 13048931, `BUILD SUCCEEDED`, exit 0. |
| Native policy | `pc7-native-focused-2`: all 16 EnergyForecast definitions passed. |
| Native receipt/component coverage | All 20 XCTest definitions have a passing run on unchanged production source, combined from the focused run and bounded affected follow-ups below. This is combined evidence, not a claim that a later whole-class run passed. |
| P3 regression | Old context condition: native once-only test fails with exactly two sentence matches rather than one, for both pending policies. Original source SHA restored; `pc7-pending-restored` passes 1/0/0, exit 0. |
| Actual Home scroll | `pc7-home-bounded-scroll` passes 1/0/0, exit 0. Production Home inside a 560pt content viewport; asserts real overflow and more than 20pt scroll. |
| Art validation | `art-validation.log`: all rows pass, exit 0. No art assets changed. |

The full host and generic-build receipts predate the single P3 UI guard. Subsequent native tests compiled the corrected production app. Full host was not repeated for that conditional UI-only change, as directed by root. The later #329 integration and its affected checks belong to root; these results must not be attributed to that future merge.

Failed evidence remains failed:

- `pc7-native-focused`: a test-only fixture omitted required nil arguments and failed compilation; corrected in tests.
- `pc7-native-focused-2`: 18 XCTest cases, two OCR failures; 16 EnergyForecast definitions passed. Card, equipment and pending-copy cases passed individually.
- `pc7-native-affected`: diary passed; three other cases failed an overly restrictive OCR matcher. Vision returned `x0 75` / `x0.75`, while the exact label tests and inspected pixels showed `×0.75`.
- `pc7-native-ocr-corrected`: only the three affected cases reran, 3/0/0, exit 0. Numeric matching tolerates the observed decimal/spacing OCR and joined multiplier prefix; it does not ignore digits. Exact formatted-label assertions remain strict.
- `pc7-pending-negative-control`: intentional failure, retained with its sole owned source snapshot and SHA restoration receipt. This is regression sensitivity evidence, not a passing test.

## PC7 captures

Five runbook-sized JPEGs and exact provenance are in `design/reviews/2026-10-03-app-audit/after/PC7/`. Root directly viewed and accepted them as **injected production-component evidence only**.

| Image | What it proves |
| --- | --- |
| `13-home.jpg` | Actual Home component: 0 Energy, current neutral forecast, shortened card title. |
| `14-home-scrolled.jpg` | Same models after verified actual scroll: recorded raw title, saved ×0.75 receipt, current forecast still labelled for the next workout. |
| `23-equipment.jpg` | Actual equipped catalogue effect, with restriction, visible before the figure. |
| `25-log.jpg` | Actual Log component and saved reduced multiplier, readable house-font caption. |
| `19-diary-standards.jpg` | Actual diary component and judge-produced dumbbell exclusion progress for one authored standard task. |

These use controlled local models and existing preview construction paths. The diary book is a single-task test subset. They are not a live account, full-shell, production-server or physical-device capture. Black unused window space and the Home 560pt viewport are retained. Initial unrestricted Home frames fitted without scrolling and were identical; they remain raw only and are not promoted as scroll proof. No new production fake-data routes, live connection changes or fabricated input views were added.

## Runtime and retention

Root explicitly transferred `3C54457A-7493-47B1-9DBC-B53EAE5E0F7C` (iPhone 18 Pro, iOS 27.0). Only this simulator was booted and used. It is verified **Shutdown**, with its existing data retained; no wipe/delete or other-device changes. `runtime-release.json` records the handoff.

Builds, caches, logs, original PNGs and result bundles are on the verified SSD. Seven temporary internal xcresult bundles (12,644,812 original bytes total) were copied externally and every file SHA-verified. Supported attachment export added SQLite query indexes to four external bundles; those derivative indexes are preserved separately and the exact original bundle manifests were restored and reverified. Only the owned internal duplicates were removed after no-open-file checks. See `internal-staging-transfer-receipt.json`; no raw failure evidence, simulator data, build output or foreign data was deleted.

Keep external raw successes, failures, negative-control snapshot, logs and build output under root's acceptance/archive hold. Source snapshot review owner is root, review date 29 October 2026; that date is not deletion authority. Reports should remain at least 90 days. Root owns teardown, graph, PR publication, final integration and merge. No deployment or TestFlight occurred.

Outstanding: root's #329 integration/affected checks and narrow final review; only the proposed missing-reading sentence awaits owner approval and later implementation/render verification.

## Final integrated source

Root normally integrated Visitors and personal-best main at `262a475b`, preserving all release notes, the shared pending-copy fix, Bonus context and gated personal-best rows. Fresh-context narrow review approved this exact source, verified all five capture hashes and their real dirty-source provenance, and confirmed the pending note negative control. The affected host checks and combined Phone/Watch generic native build passed on this integrated code. These checks supplement the 4,120-test qualified baseline; earlier native component captures retain their original executable/source labels.

The completed source may merge separately. Owner approval of the proposed deadline sentence is still pending, and that sentence remains unimplemented. Full-shell/live account, physical delivery, deployment and TestFlight acceptance remain parent follow-ups. The legacy-row repair assumption was not established; v80 remains unused and old awards/receipts are preserved.
