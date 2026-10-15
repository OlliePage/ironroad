# Skill history source checkpoint — 15 October 2026

Node `sh-skill-page-history`, branch `claude/sh-skill-page-history`; initial clean claim e5f9d08c, based on96cc53ce. Root owns graph, current-main integration, PR/readiness/push/merge. No deployment, TestFlight or physical-device proof.

## Behaviour and accounting

- Three standing boxes follow the existing canonical peak and cumulative decay, plus a read-only canonical grace end. Peak is level(earned + granted), excluding decay and memory; the schema has no achievement date. Proposed factual `At peak` / `N levels below` captions retain the review-build wording gate.
- Memory uses permanent level below known peak, with `Double XP to peak`; temporary fight boosts/drains do not change this standing. Only the detail hero's permanent below-peak number receives the decay colour; existing fight colours remain authoritative for temporary changes.
- `/skills` forwards an optional grace map from the existing coherent forecast read. Modern replay observes its actual last-fed scoring version and calls `SkillDecay.graceEndInstant`; legacy uses its existing earned-event MAX anchor. Both reuse effective Settings pause intervals and the annual cap. This adds no schema, writes or progression rules.
- Missing peak/decay/date fields on old-server payloads stay unknown through cache encode/decode. Explicit null grace date is distinct: the current server knows the skill has never been fed. The unconfigured seed stays unknown; synthetic preview peak/zero-decay values are explicit and have no invented last-fed clock.
- Twelve server buckets follow the diaries' ISO Monday weeks in Europe/London, including DST. Current incomplete week plus eleven preceding weeks, oldest first, zero-filled. Query spans all earned rows independently of ledger award limit/cursor/exercise rows.
- The chart reports **current canonical earned training XP**, including stamped Bonus once and canonical Energy projection. Grants, decay and the separate muscle-memory bonus are excluded. Frozen receipt rows/correction dates are not repurposed as the weekly aggregate, and no receipt is changed.
- SwiftUI Path draws the line, square markers, faint fill, dashed midline and latest-point highlight. A tap selects that week's formatted XP/date. No chart framework, recommendations, new art or accessibility features.

## Current verification

External run root: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-skill-page-history`.

- `verification/standing-payload-red.log`: expected missing knowledge/date APIs, exit1.
- `weekly-server/red.log`: expected missing weekly APIs; also explicitly missing standing presentation. Date metadata RED appears in `weekly-server/green.log` lines8597 onward. These are compilation RED evidence, not passing tests.
- `verification/standing-date-red.log` / `standing-date-red-2.log`: mixed intermediate source builds failed on absent weekly APIs/compiler graph. Standalone date typechecks also lacked imported C shim maps. Retained as failed attempts; no success claim.
- `verification/standing-green.log`: exit0,71 test definitions/11 suites across4 test runs. Includes seven scoring versions, canonical pause/date/account/no-write checks, old-server cache knowledge, route metadata, payload and projection regression coverage.
- `verification/standing-copy-green.log`: exit0,6 definitions/2 suites after the Memory cap caption refinement.
- `verification/app-parse.log` and `native-test-parse.log`: syntax parse exit0 only; these are not native compilation or runtime proof.
- `weekly-server/green-canonical.log`: exit0,17 definitions/3 suites. `weekly-server/final-regression.log`: exit0,45 definitions/7 suites after requiring nonnil frozen originals. Covers thirteen weeks/>100 exercise rows, zero-limit/zero history, London DST/scoping/exclusions, protected cursor independence and real Bonus/Energy modifiers beside unchanged frozen original JSON. The earlier `green-stable.log` fixture error is retained: modern provisional neutral and actual rowing skill attribution differed from the test assumption; production code was unchanged to fix it.
- `verification/art-validation.log`: exit0, approved-art provenance checks passed; no art assets changed.

## Remaining gates

1. Root normal current-main integration after this clean source checkpoint.
2. Final host and arm64 native compile on that integrated source, including the new files in the generated project.
3. Explicit task-owned simulator allocation; no retired or foreign simulator may be booted. Four state captures go under `design/reviews/2026-10-03-app-audit/after/skill-history/`.
4. New native tests cover accepted grid/cache metadata and real production standing/chart components with injected models at323/350pt. They are authored and unrun at this checkpoint. Injected component evidence must stay distinct from full-shell/live/physical proof. Weekly tap interaction remains a native UI gate.
5. Peak caption review on actual native captures; independent final review coordinated by root.

## Storage and preservation

Verified correct writable SSD UUID74D12A56-7E2E-3D69-8DC7-16D8FA0AA851 before writes. External Swift outputs/module/index data under this node and `weekly-server/swift`, shared dependency cache `Development/Cache/swift`, task-scoped external TMPDIR. Jobs2; compilation caching disabled. Latest measured free space35GiB internal/888GiB SSD; concurrent task writes may change capacity.

All failed/raw logs and test outputs remain in external scratch under root acceptance hold. No temporary diagnostic source copies, simulator data or native xcresults have been created for this task yet. No foreign data removed. Node resources remain active, owned by root/source worker until qualification and acceptance; age is not deletion authority. Small source/check receipts retained at least90days, unresolved failures remain held.
