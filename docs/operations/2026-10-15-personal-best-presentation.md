# Owner-approved rosette presentation — 15 October 2026

## Where a best shows now (22 December 2026)

A tester saw the rosette on a Log row and could not find which lift had earned
it. The artwork, the sheen, the record rule and the XP are as approved in
October; what changed is where a best is named and when the row claims one. The
October captures below show the earlier layout.

- **The workout's page names it near the top**, under View result and before
  Energy and the XP tiles, outside any fold: the exercise, the set, the estimate
  before and after, and the gain ("+6.7 kg"). Each one opens its exercise. Past
  three bests each takes a single line, so the XP is not pushed far down.
- **The exact place is marked too:** the exercise's row and page, the set's row
  and page, the exercise's card on a skill's XP page, and the entry in the
  lift's own history.
- **One rule decides what a page may show:** `WorkoutDetailPayload.presentableNewBests`.
  The best must be eligible and must match an exercise, template, set, weight and
  repetitions on the page, on a set that is not a warm-up. A preserved original,
  a removed entry or a page without exercises shows none.
- **The set no longer has to be a scored one.** Custom exercises never score, yet
  their lifts are counted and can set a best. The row wore a rosette for them
  while the page said nothing.
- **The Log row wears the rosette only when its page would show a best.** `GET
  /workouts` leaves the flag off when the workout has no stored exercises, when
  no best is eligible, or when `WorkoutHistoryStore.frozenWorkoutIDs` says the
  page shows the preserved original. Both ask the same source classification.
- **A lift's history carries an optional `newBest` per entry**, only while the
  older history is fully counted, and never under an old link that covers several
  lifts. It is worked out from the sets that page lists, so a workout edited
  after it was scored can be marked there and still show no best on its own page.

No stored row, XP rule or schema changed. The row's stricter flag and the lift
history need the new server; with an older one they stay as they were.

`SQLiteRowAndPageAgreeOnNewBestsTests` reads the row and its page over the real
routes for an ordinary, a custom, an edited and an exercise-less workout.
`PhonePersonalBestPresentationTests` reads the pages as drawn. The UI walk is
`testAWorkoutWithARosetteNamesItsLiftAndOpensTheSetThatMadeIt`, which gives the
demo Log a best with `--ironroad-new-best-review`.

## Final verified outcome

The exact owner-approved rosette is enabled in the actual Log, with a finite,
persisted once-per-account/workout sheen and no extra XP. Independent review
cleared the final source and root visually accepted the real list, detail,
cold re-entry and hosted sweep captures. This is ready for root's integration
and merge; no deployment, physical-device or welcome-art acceptance is implied.

| Gate | Verified evidence |
| --- | --- |
| Final production source | `87470f32`; final UI-test-only source checkpoint `2eed0ff4` |
| Full host | 4,169 tests / 492 suites, exit 0 (`final-host002`) |
| Native regressions | 28 passed / 0 failed or skipped on `c448e8eb` (`green-visible001`) |
| Complete native reuse closure | All 1,676 tracked Apps/AppsTests/Core/project blobs identical; 566 actual source SHA256 pins in external `native28-complete-source-closure.json` |
| Final signed native build | `2eed0ff4`, generic simulator BFT exit 0 (`fullshell-bft002`) |
| Normal HTTPS full shell | 1 passed / 0 failed or skipped, 46.882 s (`fullshell002`) |
| Canonical readback | Before/after XP **436.40997035402467**; exactly one 80 → 90 kg best; explicit original remains frozen/no best with identical exercises, XP and Energy |

[Five exact runtime captures and their manifest](captures/2026-10-15-personal-best/manifest.json)
separate actual normal-shell list/detail/cold entry from the hosted actual-row
sheen midpoint/settled frames. They total 4,551,886 bytes under the declared
5 MiB capture budget. [Canonical readback](captures/2026-10-15-personal-best/canonical-readback.json)
contains no connection secrets. Raw inputs, failed attempts and receipts remain
in the owning external Scratch, including `best-canonical-before-ui.json`,
`best-canonical-after-ui.json`, `fullshell002-summary.json` and the complete
source-closure proof. All final host-source files match `87470f32`; the only
code delta for final UI qualification is the tested UI runner's normal
Settings navigation and bounded visible-control gestures.

The normal UI run entered its own HTTPS setup code through Settings → Connection,
then used a saved Keychain profile on two cold launches. It asserted the actual
row badge/XP and exact source-derived detail sentence. No app payload override,
direct database edit, hidden-control force tap or fake production route was used.
The first setup attempt stopped on a masked-panel XCTest `isHittable` false
negative before typing a code. Its real Home capture/hierarchy is preserved;
the replacement harness uses the previously proven history-test viewport checks
and verifies actual navigation after each visible-centre gesture.

Runtime was handed to root with the exact own server stopped (exit 0), all own
build/test/guard wrappers complete, and the leased phone verified Shutdown.
`final-phone-handoff.json` records 80.1 GiB internal free and the preserved device
path; no device wipe/delete occurred. Native outputs peaked around 39.5 GiB
under the revised 48 GiB budget. Xcode preallocated its own CAS despite effective
`COMPILATION_CACHE_ENABLE_CACHING=NO`; owned inactive cache was reused, and no
shared cache was deleted. The 30 GiB internal stop guard remained clear.

The following checkpoint sections are historical: their OFF, unrun and pending
statements describe those earlier boundaries, not the final verified state.

Owner decision: “Approve the rosette artwork”. AD-044 records the exact 721,283-byte RGBA 1254×1254 PNG, SHA256 `454cb85fdae5d802fb29c3cb365016a1aa324541f52e88a8ac66ad71225df904`, already shown at 24 and 32 points. The approved package and native asset preserve identical pixels, original prompt and historical candidate provenance. A separate approval record supersedes the original pending label. No image was generated or edited.

## Initial source checkpoint

The presentation eligibility guard rejects unknown rules/provenance, non-lifting metrics, invalid source indices, non-finite/non-positive observations and baseline/tied display estimates. Detail evidence must match the actual scored, non-warm-up source set (since 22 December 2026 it need not be scored; see the top of this page). No award, XP calculation, schema or server write changes.

Focused host RED after correcting one invalid test enum spelling failed on the missing eligibility API (`core-red2.log`). GREEN: 40 tests in 5 suites passed in 0.153 seconds (`host-green.log`), including canonical bests, baseline/ties/unsupported metrics, account isolation, read-only persistence and frozen-original route behavior. Art and branding checks and whitespace checks pass. The first art check correctly rejected the raw prompt lacking the contract field; a separate `prompt-record.txt` wrapper adds `prompt:` before the exact retained original bytes. Original prompt and pixels stay unchanged.

The branch presentation flag remains OFF at this intermediate checkpoint. Native test source covers actual Log view types, strict source evidence, persisted per-account sheen claims, cached-row evidence arrival and detail account changes. It has not yet compiled or run. The current source deliberately retains the existing modifier task ID and detail account behavior until their focused native RED is observed; these are pending qualification work, not accepted behavior. No release note is appropriate while OFF.

## Historical initial runtime hold

Native compilation is queued through root's single compilation lane. Simulator ownership is root-controlled; this worker has not compiled natively, booted, installed, launched or tested on a simulator or physical device. Required remaining proof includes actual Log list/detail rendering through normal model lifecycle, cached-to-best sheen playback, completion and no repeat after re-entry/cold store restart, and synchronous account clearing plus rejection of late old-account responses. Injected actual-view tests are labelled as hosted view proof, not full-shell acceptance. Root requested an isolated local HTTPS production-router fixture for normal read-path screenshots; only the small existing helper sources were read, no private fixture state, keys, database or build outputs were copied.

The existing external candidate preview proves component sizing only. Owner art approval does not imply full Log/sheens, device, deployment or release acceptance. Physical devices and welcome artwork remain deferred. Root owns graph, current-main integration, remote publication and merge.

## Storage

Worktree and scoped scratch are on verified SSD UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`. Swift scratch, module cache, TMPDIR and shared SwiftPM cache are explicitly external. Selected original/image/prompt/provenance preservation totals 1,444,729 bytes and is recorded in `art-preservation.json`; no whole-state copy. Logs and receipts remain in `Scratch/ironroad/pr-personal-best-presentation/`. Preserve small evidence at least 90 days; active outputs remain held for root's final qualification/teardown decision.

## Capacity hold and test preparation freeze

Root paused all native compilation, servers and simulator work at 29 GiB internal free space (865 GiB external). The own loopback QA server had started immediately before the hold; its recorded PID received SIGTERM and the supervising helper exited 0. No fixtures were seeded, no app or simulator activity occurred, and no server process remains. Own random private keys and empty disposable QA database remain outside Git in scoped Scratch. `verification/capacity-hold.json` and `verification/local-qa-server.json` record the stop. No further builds or servers were started after the hold.

The native test preparation now includes eight definitions: strict asset/source guards, persisted per-account claims, task identity, late old-account response rejection, cancellation/disconnect clearing, scoped cold cache/re-entry with normal screen mount refresh, hosted actual list/detail images and unchanged XP, and cached-row sheen arrival/finished/remount using a freshly reconstructed persistent store. Screenshot names explicitly say hosted where applicable. The Log render test uses its normal managed mount lifecycle; full-shell HTTPS Log UI acceptance remains pending and is not implied by this fixture. These tests have not compiled or run, so their RED/GREEN and visual assertions remain open. Known account and modifier task behavior is unchanged pending queued RED. Project regeneration was performed before this test-only refinement; the same already-enumerated test file requires no new project entry.

## Full-shell HTTPS source addendum

At root's reactivated source-only claim, added `Tests/iOSUITests/IronroadPersonalBestAcceptanceTests.swift` (176 lines). It accepts only its future private explicit-port HTTPS loopback setup code/URL and workout ID, validates canonical server evidence, configures through existing Home/Connection UI, normally relaunches to the real Log, asserts the selected row/badge and exact estimate sentence, and attaches list/detail/cold-re-entry screenshots. The test refuses redirects and never supplies app fixture payloads. Minimum seed prerequisites, the distinct counting-only importer gate and private/bundle/signing constraints are in `2026-10-15-personal-best-log-acceptance.md`. No fixture seed or runtime action was performed.

Added only test identifiers to the existing row link, rosette image branches and evidence text. Held-reader tests now disarm pending holds and resume all continuations in async teardown; hosted windows close via defer on thrown-error paths. Flag-positive assertions remain unchanged. The production gate, known detail account behavior and sheen task ID are unchanged. All nine native/UI test definitions remain uncompiled and unrun under the capacity hold; source parsing and supported project regeneration are separate limited evidence.

Addendum gates: Swift frontend parse exited 0 (syntax only), supported XcodeGen regeneration exited 0, art and branding validators exited 0, and diff whitespace check passed. No host tests were rerun because production behavior is unchanged; prior focused host result remains 40 tests / 5 suites. No native compilation or runtime claim is made.

## Retained-profile harness correction

Root's source review identified that the shared QA phone retains the history Keychain profile; smoke setup does not remove the normal replacement requirement. The full-shell test now waits up to three seconds for `phone.settings.setup-code.confirm-replacement`, reveals and taps that existing version-bound confirmation when present, then waits for Home. It never clears Keychain, uninstalls, bypasses confirmation or changes security behavior. This narrow source correction remains uncompiled/unrun; parser, supported project regeneration and whitespace checks passed. No server, build or runtime activity occurred.

## Resumed native RED and account guard checkpoint

Root normally integrated current master and reactivated this child at `f3b9f37a`. Signed generic iOS Simulator phone/embedded Watch build-for-testing passed on that clean source (`red-account-bft002`, exit 0, 203.244 seconds), including all eight native definitions and the full-shell test. Built app revision is f3b9f37a and its bundle contains no BundledWorlds.json. The preceding attempt stopped at the worker's 12 GiB external guard: Xcode preallocated about 37 GiB of CAS files despite effective compilation caching NO. Root agreed a measured 48 GiB external cap; the same inactive owned CAS was reused. Successful build peak was 42,291,421,184 bytes; Xcode automatically pruned it to 2,634,584,064 bytes at completion. No worker deletion or unsupported cache setting occurred. The internal 30 GiB stop remained in force; actual free space was about 92 GiB before runtime.

Root explicitly transferred existing simulator `5B73210B-302B-461D-BF20-9272971D4B76` after history's successful full-shell run and verified shutdown. The isolated unit host used only the existing smoke arguments and no bundled credentials. Initial artwork-OFF RED ran exactly the two account/cancellation selectors: 2 failed tests, 0 passed/skipped, 3 expected nil assertions, 0 unexpected failures. Cancelled reads published their result, disconnect retained detail, and account switching retained prior detail synchronously; the generation check already rejected the subsequently released old response after another refresh. `xcresulttool get test-results summary` independently confirms the 2-test result. Log, command/config hashes, raw xcresult and small summary remain in owned Scratch.

Xcode's post-test simctl diagnose child waited after assertions finished. Only the exact owned child (PID 26879, parent 26618, this result path and assigned UUID) received SIGTERM after its bounded wait; collected diagnostics remain preserved. xcodebuild then finalised naturally with exit 65 / TEST EXECUTE FAILED. This diagnostic limit did not bypass an assertion or change the RED result.

The checkpoint fix observes the same configuration identity/version used by the existing Log list. Scope changes synchronously clear detail/error/loading state and invalidate read/answer generations. Completed reads require current identity, generation and a non-cancelled task; token-scoped loading cleanup cannot clear a replacement request. Activity-answer callbacks snapshot their write key and cannot publish, refresh or notify the list for a retired identity. Normal same-account refresh/answer behavior remains for focused regression qualification. Artwork flag remains OFF, sheen code is unchanged, no release note yet. Swift parsing, art, branding and whitespace checks pass; this fix's native GREEN is deliberately pending root's #327 integration before the final build/run. Source edits pause at this checkpoint for that normal integration. No QA server, fixture seed, physical device, welcome artwork or deployment occurred.

## Live configuration scope follow-up

After root's normal #327 integration at `71b19a8c`, signed warm BFT passed (147.048 seconds). The same two native tests reran unchanged and still failed with two expected immediate-clear assertions; the cancelled-publication assertion passed. This partial result is preserved as `green-account001` (exit 65). Actual source shows configurationVersion changes only when a complete profile is saved, while configuration itself reads the live published URL/readKey fields. Direct live changes therefore bypassed the version-only observer. This is a remaining fail-closed gap, not a passing result or an assertion to relax.

The follow-up observes the combined incoming URL/readKey/version values and derives the existing scope digest from that tuple, respecting @Published's willSet ordering. It clears/invalidate state synchronously without starting a fetch; saved configuration version still controls view refresh. Same-scope changes preserve detail while retiring stale generations. Assertions and fixtures are unchanged. Parser/whitespace checks pass; the next signed BFT/native rerun will establish GREEN.

## Account GREEN and approved branch activation

Live-scope follow-up signed BFT passed on fef2729c (54.158 seconds). The exact two unchanged account/cancellation selectors then passed with zero failures/skips (`green-account002`, xcodebuild exit 0, 21.811 seconds; assertions 0.016 seconds). Incoming URL/key/version scope retirement covers both live changes and normal saved versions without fetching. Both earlier failed attempts remain preserved separately.

After the fresh art validator passed and both native/source PNG hashes again matched AD-044 exactly, the approved artwork flag is enabled on this branch and a visible 15 October release sentence is added. This authorises qualification, not merge/deployment. The old external DEBUG preview is labelled as an external preview so it cannot misrepresent arbitrary injected pixels as the bundled approved art. No artwork changed.

The existing cached-row sheen regression now captures actual window frames at the expected sweep midpoint, after completion, and after persistent-store reconstruction/remount. It requires an actual visible frame change and identical settled/re-entry frames, in addition to account-scoped persisted claims. This stronger transient proof is still pending RED/GREEN. The old task ID and animation implementation are deliberately unchanged for the upcoming artwork-ON RED. Full-shell HTTPS/host/native final gates remain open.

## Cached sheen RED and minimal correction

Signed BFT on artwork-ON be5dd9a9 passed (34.586 seconds). The selected sheen test then reproduced three actual failures: no claim when the existing cached row gained evidence, identical midpoint/settled PNG frames, and a different remounted frame because the first claim happened only on remount. This confirms both the task-identity bug and that the native capture can observe the actual sweep. `red-sheen001` raw result is preserved (exit 65).

The paired hosted cold-cache test timed out awaiting its managed mount API call before reaching account assertions. This is separately retained as an unproven hosted lifecycle precondition; the host now explicitly supplies active scenePhase for the actual managed screen. Full-shell HTTPS acceptance will still use the app's normal scene lifecycle. No assertion was removed or relaxed.

The minimal sheen correction uses the existing typed account/workout/hasNewBest task identity. A per-run token owns completion/cancellation cleanup, so a cancelled old task cannot clear a replacement account/evidence task; the actual overlay is removed after the existing 1.1-second animation. Existing account-scoped persistent claims, gradient/size/colour and XP remain unchanged. Subsequent native frames/claims must establish GREEN; no runtime pass is inferred from the patch.

## Sheen GREEN and cold-cache account RED

Signed BFT on 0bec0d53 passed (38.261 seconds). The actual cached-row sheen test passed all persisted-claim and midpoint/settled/remount PNG comparisons in 3.108 seconds (`green-sheen001`); this supplies transient hosted-row proof, not full-shell proof. Explicit active scenePhase fixed the managed hosted mount precondition, after which the unchanged cold-cache test reached a real failure: another live read key retained account A's cached row/best flag (one assertion; no unexpected error). That result is preserved separately from the previous lifecycle timeout.

The list now uses the same combined incoming URL/readKey/version scope observer as detail. It reuses its existing configurationDidChange retirement and scoped cache loader, keeps manual/version callers compatible, and starts no fetch from the observer. This synchronously clears or restores only the new scope's cache. Existing read-model regressions and all eight presentation tests are the next native qualification; no assertion was weakened.


## Mounted detail account retirement (independent review follow-up)

On `eda39f60`, all eight rosette presentation tests, 16 original read-model tests
and the original same-answer/refresh regression passed (25 total, no failures or
skips). Independent review then identified the mounted immutable summary as a
separate scope boundary. A new actual-view test (`dbd5c264`) reproduced six
assertion failures: A's title/date/987 XP and result action remained after a live
B switch, a finalisation-triggered B same-ID read borrowed A's Energy cost and
multiplier, and disconnect retained the summary. Original-account optional
Energy fallback and canonical result were visibly present before the transition.
Raw RED: `verification/red-visible001.log` and its result bundle in owned Scratch.

The follow-up captures the originating read scope in SwiftUI State, which survives
parent reconstruction, and retires the full content/result UI on scope mismatch
or disconnect. Refresh, retry, finalisation and activity-answer entry points
check that origin; the result action rechecks it at tap time before the inbox's
existing generation guard. Ordinary same-scope fallback remains unchanged.
Native GREEN and final full-shell qualification remain pending at this checkpoint.


## Normal protected detail source classification

The actual production-composition HTTPS fixture exposed a separate acceptance
conflict: the list's canonical best flag was true, but every normal protected
detail was marked original and therefore omitted evidence. The original XP
reader is intentional and remains in use. The narrow fix only classifies a
normal protected detail as current when its complete ordered displayed source
facts exactly match its scoped live workout: title/end, available debit start
anchor, exercise count/order/indices/title/template and every set's index/type,
weight/repetitions/distance/duration/RPE/scored status/message. Missing or
non-finite facts fail closed. There is no independent archived start in the
stored display; the start comparison uses the available debit anchor only.

The returned XP, attributions, exercises, original Energy tier and separate
checks/adjustments are unchanged. Source classification skips live XP SQL; an
unknown live skill cannot make a readable protected receipt fail. Explicit
`history=original`, ledger/list defaults, edited/removed/mismatched traces and
account isolation retain their existing protection. Router and phone frozen
guards are unchanged. (Since 22 December 2026 the list's rosette flag asks this
same question; the rest of the list read keeps the historical marker.) No historical database rows, XP rules or schema change.

RED `red-current-source001.log` contains 17 expected classification assertion
failures plus two separately identified fixture FK errors. Dependent fixture
edits were corrected. `red-source-xp001.log` then conclusively reproduced an
unknown-live-skill read failure. Final focused GREEN `green-current-source002.log`
passed 26 tests in three suites, including 17 source-edit variants, exact
original receipt preservation and unchanged scored XP after an Energy check.
The canonical detailed-round-trip test's numeric literals are unchanged; its
sole normal-read marker expectation now follows this classification (prior
marker-only RED is retained). Final full-host and actual HTTPS UI requalification
remain pending at this source checkpoint. Independent review found no source
issue in the final classifier diff.
