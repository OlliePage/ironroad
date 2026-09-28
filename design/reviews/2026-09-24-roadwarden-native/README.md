# Roadwarden native review — 24 September 2026

Status: **paused at the user-requested handover; draft PR, acceptance incomplete**.

[Full handover and ordered next steps](../../../docs/operations/2026-09-24-roadwarden-completion-handover.md) · [Native capture gallery](index.html)

## Evidence

| Check | Observed result |
| --- | --- |
| Portable suite | 2,650 tests / 313 suites passed; 77 focused configuration tests also passed |
| Final native source | Signed build-for-testing passed (`build-stamp-visible.log`) |
| Final native execution | 13 XCTest + 4 Swift Testing checks passed (`native-tests-final.log`) |
| New UI acceptance class | Three tests compile; execution remains pending |
| Art | Repository validator and 28 export checks passed |
| Native captures | 26 iPhone SE 3 / iOS 26.5 captures; hashes verified against `captures/capture-manifest.json` |
| Source review | Independent review found no confirmed P1/P2 issues; no visual/device approval implied |

The final stamp capture was inspected after the final layout change: COMPLETE is visible above Continue. Earlier captures were taken during the same pass; the stamp image was replaced after its layout fix. The scene, notice-board portrait and arrival framing were inspected natively. These are isolated appearance fixtures, not live Health/server proof. The ordinary/interruption/return screens use the inert app shell.

Source assets keep the staff in the anatomical right hand; farewell waves with the left. Four-plane staging shares one distant landscape plate. The casket uses a 2D illustrated hinge transition. Static captures cannot qualify motion, accessibility navigation, or performance.

## Remaining acceptance

Run the new UI tests; record and review the full flow and background/skip behavior; capture a standard-size phone; perform VoiceOver and physical Health/proof acceptance; build Release including Watch; complete current-source Linux/Docker checks. Keep `ROADWARDEN_ENABLED` false until an explicit release decision. Other visitors remain a later phase.

## Retained evidence and storage

Small reproducibility receipts are in `evidence/`. Full logs, result bundles, runner and capture scripts remain at `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/roadwarden-completion` (6.0 GiB). This review pack is 23 MiB, and the app art catalogue is 23 MiB. Generated source art remains in the durable SSD library named in the handover.

The SSD UUID was reverified. Final observed free space: 403 GiB external / 24 GiB internal (below the 30 GiB warning threshold). CoreSimulator measured 9,772,700 KiB against the 7,099,504 KiB baseline: approximately 2.55 GiB growth, below the approved 4 GiB cap. The owned SE simulator was shut down; other devices were left alone. Screenshot staging files were removed after verified transfer. No production flags or live grants were changed.
