# Floating shell qualification, 15 October 2026

Integrated source `277943eca08e980b1fce3b04b8075c7b4d8de03b` passed the full host gate and affected reference-phone native/UI matrix. The later Bonus OFF integration is `f5c49c470e8c4adae85c06d1886e22c8a1925115`; its shell geometry, keyboard implementation and tests are unchanged. The geometry evidence below is reused for that slice. Its final affected checks passed: 113 focused host tests in 12 suites and the generic native build, both exit 0. The receipts are `verification/final-bonus-integration-{host,native}.{json,log}` under the owning external Scratch.

| Gate | Observed result |
| --- | --- |
| Final affected checks on `f5c49c47` | 113 host tests / 12 suites and generic native build; both exit 0 |
| Full host suite on `277943ec` | 4,081 tests in 477 suites; exit 0 |
| Reference native/UI matrix on `277943ec` | 15 test definitions, 17 parameterised runs; zero failures/skips; exit 0 |
| Small phone | Native layout/render, nine shell UI cases and standalone Log Lifts Back/search covered by retained matrix and focused follow-ups |
| Final small keyboard follow-up | Three cases passed with real in-window keyboards; a3acc323-built binaries, separately recorded from the checkout's later 277 merge |
| Disabled-drag control | Intended failure at zero movement versus required 20 points; exact source bytes restored |
| Art, branding and whitespace | Passed |

The final keyboard guard waits up to five seconds for a software keyboard taller than 150 points, wholly inside the window, with more than 10 keys. It retains real tap/type/value checks, focused-field clearance and unchanged rail/panel frames. Native captures show complete 82.4, EXAMPLE and URL inputs above the actual keyboards on both phones. The Body Weight input also clears its Done toolbar.

Two initial small-phone failures came from test setup: a URL tap placed the caret inside the text rather than at its end, and six blind swipes moved the Home heading above the viewport. The revised tests require changed text containing the complete insertion and scroll the real heading into view before checking its whole frame and 20-point lower fade clearance. The keyboard guard also exposed an off-screen keyboard that still reported existing keys; waiting for its actual presentation resolved this with the original app source. The experimental row-identity change was removed.

The actual production capsule renders 1,234 Hitpoints, 49 Power, red -123 Energy and 2,547,123 Kinetics at 323 and 350 points. OCR checks every cell's complete digits; direct image inspection confirms the pixel commas and minus. Whole-shell smoke fixtures have unanswered HP/Energy/Kinetics readings, so their captures qualify layout and resource presence. The separate populated render supplies the formatted-number proof.

[PC5 captures and provenance](../../design/reviews/2026-10-03-app-audit/after/PC5/provenance.json) contain the gate, Skills, Equipment, keyboard, Home and moved-pill Home at both phone sizes. Reference JPEGs follow the runbook's 1748-pixel / quality 85 export; small images retain their native 750 x 1334 size. Full-resolution originals and original failure/control results remain externally with hashes. No real credential or valid setup code appears in the captures.

Five slow and five fast Settings swipes did not close the panel on either phone. F49 remains unproven. The standalone Log Lifts fixture establishes its Back/search interaction separately from the complete-shell tab checks.

The reference result retains the existing runtime warning `Invalid frame dimension (negative or non-finite)`, also present before the capsule extraction. These unsigned simulator checks cover UI behaviour; HealthKit entitlements, live resource data, physical devices, deployment and TestFlight require their own evidence.

The owning external node Scratch is `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-shell-floating-bar`. Its `verification/qualification-resume.md`, run JSON/logs, xcresults and raw capture manifests preserve exact source/binary provenance. Both owned simulators were verified Shutdown after qualification. Unique evidence must be preserved before roadmap teardown; root owns final review, integration checks and acceptance.


Final independent review approved clean source checkpoint `3c934d40`, verified all14 capture hashes and raw check receipts, and found no P1/P2 blocker. F49 remains unproven after five slow/five fast Settings swipes; this source merge does not close that finding or establish physical/live-data/TestFlight acceptance. The separately recorded invalid-frame warning remains a limitation.
