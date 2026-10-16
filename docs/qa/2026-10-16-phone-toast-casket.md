# Phone equipment toast and casket — verified qualification

The approved Phone 01/03 slice is implemented independently of the Watch plate in draft #415. Confirmed equipment/wear changes and matching completed Lesser/Standard lamp results show actual item/XP notices. The adaptive framed casket retains actual stacks, quantities, opening/retry/replay and TAKE ALL behaviour. Broader workout XP/common drops and character scenes remain outside this slice.

## Source and review

Native-tested source: `d6412ae0432acd180783e4fdc1e0c50443f604a7`. The nine production and four original test files were extracted unchanged from reviewed parent `cf4fb3b132a3ef84b482ffbbe347b3b188719113` onto fresh master. The only later Swift change adds supported `Attachment.record(Data, named:)` to the existing component render test; it changes evidence transport. Baseline Watch sources, project.yml, Package.swift, the Watch scheme and accessibility allowlist remain unchanged. Only the Phone typography exception was removed. Root independently reviewed exact source, target mapping, raw read/write identity guards, publication races, expiry, receipt ownership and all six actual captures; no findings remain.

## Passed gates

- Fresh full host gate: **4,173 tests / 493 suites**, including the four pure presenter cases and source scans; 36.135 seconds test time, 355.235 seconds end to end. Inputs unchanged. Later attachment-only native test code is outside SwiftPM compilation; relevant native coverage was rebuilt below.
- Signed Phone build-for-testing, including the baseline embedded Watch: **PASS**. Final focused native run: **28 tests / 32 parameterised runs, zero failures or skips**. Coverage includes bag/equipment/wiring, refusal/no-op/stale/raw-key/publication races, actual 280/342 pt presenters and actual Home/expiry with retained worn item.
- All six required actual PNGs exported through supported xcresult attachments; exact device/test identifiers, PNG headers, dimensions and hashes verified. Root independently confirmed all seven complete casket names/quantities at both widths, full actions/frame, readable toast and rail separation, then disappearance on Home. [Capture manifest](2026-10-16-phone-toast-casket-captures/manifest.json).
- Pinned XcodeGen 2.46.0 repeated generation is identical; project lint, art validator, generated roadmap freshness and Git whitespace checks pass.

## Resource and evidence receipts

Owning evidence: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/nt-phone-toast-casket/`. See source-freeze-v2.json, root-source-review.json, root-final-visual-review.json, project-generation-checks.json, phone-child-full-host-20261016.json and phone-final-20261016-04 lifecycle/result receipts.

Final native run `6b89987f-8f74-4267-82f4-e15b8fb34161` used a separately owned iPhone simulator and private external build/cache/results paths. Shared finalisation completed **CLEANED, exit0, zero cleanup/evidence errors**: all 17 owned process groups stopped, eight private paths deleted and exact owned simulator deleted/absent. Stable predelete profile allocation: 1,914,703,872 bytes. Borrowed package cache was preserved and its writer lease released. Fresh capacity/UUID checks and aggregate reservations passed; no foreign process/device/data was modified.

Earlier infrastructure-only attempts are retained as bounded diagnostics: a PS/kernel enumeration race, transient du file churn, and post-test app-container export failure. Each was diagnosed before a distinct correction; none is a product test pass. The final run above passes every applicable Phone gate.

No Watch plate/runtime, physical-device, TestFlight upload, deployment or production activation is claimed. Welcome artwork, physical Watch acceptance and links/QR remain deferred; owner selections remain pending.
