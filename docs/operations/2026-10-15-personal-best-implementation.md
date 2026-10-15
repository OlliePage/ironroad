# Personal-best evidence — 15 October 2026

Branch: `claude/pr-new-best-rosette`; prepared base `0e4cf52d`.
Owner: `resume_bonus`; roadmap and remote integration belong to root.

## Implemented

`LiftRecords` extends its existing canonical lift aggregation with the maximum valid weighted working-set e1RM per session. Evidence compares against the maximum from strictly earlier timestamps, at the existing lift page's 0.1 kg display precision. A first observation is a baseline; ties, warmups, unsupported bodyweight/assisted/timed metrics, and old efforts repeated after rest do not claim a best. The evidence names the lift, source exercise/set/template, logged weight/repetitions, previous/new estimates and rule/provenance.

The SQLite projection uses the existing scored/imported union, user predicates and deleted/scored suppression. It requires history enabled, importer completed, the current scan completed and no importer failure. Edits, deletions and late baseline observations rebuild the answer. There is no schema migration, scorer call, `rolling_best` read, XP bonus or database write. The list endpoint folds once for its requested rows; detail carries source evidence and counts carries per-lift optional evidence. Old payloads default to no best.

Log row/detail insertions and bounded, persisted account-scoped once-only sheen memory are wired. `PhoneNewBestPresentation.approvedArtworkAvailable` remains **false**. No release note is added for this inactive presentation. No approved rosette exists in the asset catalogue or approved manifest. An unrelated Armoury medal is not a substitute.

## Verification

- Initial RED: missing `LiftRecords.newBests` and sheen API, in `core-red.log`.
- Focused lift/history/core/persistence/server checks: 57 passed before the additional rolling-state/failure case; final exact-source result is in `focused-checkpoint.log`.
- Full host: **4,083 tests, 477 suites, passed in 52.289 seconds** (`full-host-final.log`). Includes first baseline/ties/rest, source ordering/de-dup, 0.1 kg precision, Epley calculation, invalid/unsupported metrics, incomplete/current rescan/failure gating, account isolation, edit/delete correction, immutable database snapshots, rolling-effort independence, wire defaults, bounded sheen persistence and one list fold.
- Generic iOS Simulator phone and embedded Watch Debug build: **BUILD SUCCEEDED** (`native-final.log`). `-jobs 2`, `COMPILATION_CACHE_ENABLE_CACHING=NO`, external derived/package/module/tmp paths and `-driver-batch-count 2`. Xcode's generated `-j18` still exists; batch partitions are explicitly two, not a claim that every driver thread is two.
- Art validator passed; no new asset was installed. Diff whitespace check passed.

Resolved qualification failures: the account test fixture initially reused globally unique XP award IDs; fixture IDs now differ by account. The route fixture initially left importer disabled; it now explicitly tests enabled forwarding. The full scan rejected grouped estimate text in a plain house-font `Text`; the line now uses `IronroadStyle.numberText`. These failures remain in external logs and are superseded by the passing results above.

## Candidate review and remaining gates

The unapproved blue/gold candidate and its original bytes/prompt/hash stay outside the app under the node Scratch `art-candidate/`. The DEBUG-only `--ironroad-new-best-candidate-proof` route accepts an externally injected image path and renders the actual component at 24/32 pt plus its actual old/new estimate line. Production presentation stays OFF. `tools/qa/capture_new_best_candidate.py` requires an already-booted controller-owned simulator, preserves prior output, verifies image/screenshot hashes and removes only its own temporary container injection/staging. It never boots, shuts down or deletes a device.

Runtime transfer/capture, owner art approval, art sizing/asset qualification, production activation, independent review and normal current-master integration remain separate gates. No simulator has been used by this lane for 328 at this checkpoint; no physical device, account, production, TestFlight or paid Actions operation occurred. Root owns remote push/PR/release/merge. On integrating 330, add its `bonusWeekend` to the summary's explicit CodingKeys and preserve all Energy/weekend Log receipt lines.

## Storage and evidence

All build outputs/logs: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/pr-personal-record-bonus/`.
Verified volume UUID: `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`. Latest measured free space: internal 58 GiB, external 879 GiB. Node outputs measured 3.2 GiB Swift build, 39 GiB DerivedData, 755 MiB SourcePackages; all three are Time Machine excluded. Shared SwiftPM cache is external. Necessary OS-managed Xcode control data remains internal under standing storage permission; no simulator data was created by this lane at this checkpoint. Candidate/screenshot staging during the queued render will have a separate capture receipt. Preserve small receipts at least 90 days; hold unresolved proof and existing controller-owned resources until root's release/teardown decision.

## Normal master integration checkpoint

Incoming master: `2543eb0ff5d232142f60b7aa7f4962f18ae08eb0`, merged normally into `75f0dee99bbb1db86c783e842cd0fb628d52aed6`; root restored/rebuilt/staged the generated graph. Both Bonus weekend and candidate DEBUG routes, the Root bonus notification task, weekend receipt context, summary/detail facts, and the new-best Log insertions survive the automatic source merges.

A new `summaryRoundTripRetainsWeekendAndPersonalBestTogether` regression was added before the source fix. RED (`integration-weekend-red.log`): the omitted `bonusWeekend` coding key prevents Decodable synthesis. GREEN after adding that key (`integration-weekend-green.log`): one round-trip test passes, retaining weekend, personal-best flag and unchanged XP. No broad host/native rerun on this intermediary base; root will integrate 331 before final integration qualification. Production rosette stays OFF; no candidate asset was installed.

## Final integrated source qualification

Root merged master `7a85039ef6844586a7062dce77b95963e7b44b3a` (including 331) normally at `05301e3ad0e12cfd730b0737e73e3db2acdedf0b`. The final route correction omits current personal-best evidence from an explicit original-history query or a detail already marked frozen, including stale supplied evidence. It leaves original XP, set trace and weekend stamp intact, and performs no personal-best fold for that receipt. RED is preserved in `frozen-original-red.log`; the expanded route regression covers both query and marker paths. Live list/detail tests carry a weekend and personal-best together through the in-place annotations; no copy drops the weekend.

Final focused verification: **73 tests / 10 suites passed in 0.325 seconds** (`integrated-focused.log`). Final full host: **4,107 tests / 482 suites passed in 35.514 seconds** (`integrated-full-host.log`). Final generic iOS Simulator phone + embedded Watch Debug native build: **BUILD SUCCEEDED** (`integrated-native.log`), with the same external paths, jobs/cache/batch settings above. Art validation again reports all rows pass (`integrated-art.log`); Python capture-helper syntax and Git whitespace checks pass. Latest measured free space is internal 57 GiB and external 912 GiB. No simulator/account/device/production operation was performed by this lane.

Source is ready for root's independent review. Production presentation remains OFF, candidate original/provenance remain external and unapproved, and 24/32 pt runtime review remains queued for a later explicit resume/transfer. This checkpoint deliberately returns the worker slot before that transfer. No further source changes, remote actions, release notes or graph release are performed by this worker.

Final node size measurement: Swift build 3.2 GiB, DerivedData 2.7 GiB, SourcePackages 755 MiB. The earlier 39 GiB DerivedData measurement was during compilation; native logs include Xcode explicit-module pruning. This worker performed no bulk build-output deletion.

## Root review and candidate preview

Independent review approved backend/read-time source `32f062ad`, with no blocking source findings. Root normally integrated first-run policy main at `2cce912c` without conflicts; personal-best production sources are unchanged, and the combined phone/Watch native build passed again. The actual `PhoneNewBestRosette` rendered the unchanged, external blue-and-gold candidate at 24 and 32 pt with its estimated-1RM line in the isolated DEBUG route. Root viewed the native capture; temporary injected bytes were hash-verified and removed, the app terminated and simulator shut down. This proves the candidate component sizes, not the full Log flow or sheen playback.

The candidate is still NOT APPROVED and production presentation remains OFF. Owner artwork approval has been requested with the native preview. No app asset, approved manifest or production flag was changed; welcome artwork remains deferred. Raw build/preview hashes are in external node Scratch (`post400-native-receipt.json` and `art-candidate/native-preview-20261015T1243/capture-manifest.json`).

## Visitors integration and merge boundary

Normal Visitors integration is `438e4e50`; it changes no personal-best backend code or Log presentation. Its only shared app-entry change repairs the isolated Visitors fixture. Root reviewed that merge, the combined phone/Watch build passed, and the affected personal-best/persistence/history-route host tests passed again. Exact raw results are `post329-native-receipt.json` and `post329-focused-host.json` in external node Scratch. The native candidate preview remains labelled with its actual earlier executable.

The mergeable completed scope is child `pr-personal-best-evidence`: strict account-scoped lifetime e1RM evidence and dormant presentation wiring, with no extra XP or activation. Parent `pr-personal-record-bonus` retains artwork approval, full Log/sheens runtime proof, presentation activation and release acceptance. The owner artwork question is pending; no elapsed-time approval is inferred.
