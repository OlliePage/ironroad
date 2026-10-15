# Celebration foundations, 15 October 2026

This slice separates the approved logic from PR #313's unfinished visual work.
The roadmap child is `nt-celebration-foundations`; `nt-celebrations` remains open.
Welcome artwork, character scenes, the real-game gate and new visual presenters
remain deferred. Nothing here deploys a server or releases a phone/Watch build.

## What changes

Settings calls the existing switch **Sound**. Its shipped
`diaryCelebrationSoundsEnabled` key and both saved choices survive. Fresh installs
remain silent. Existing phone celebration players read that one key; haptics keep
their existing patterns. Watch Settings reports the phone-owned choice.

Sound travels additively in the complete WatchConnectivity context, beside the
existing committed connection, Energy and inventory values. A phone installation
has a UUID and monotonically increasing Sound revision. Duplicate or older
same-source deliveries do nothing. A different installation can become Sound
authority only through the reply for the currently outstanding Watch sync request;
unsolicited, cached and retired-request deliveries cannot change authority. The
existing request-ID guard also rejects a late response after timeout/replacement.
This permits a fresh paired-phone handoff after reinstall or re-pair without
letting its reset counter compete with an old installation's counter.

The choice is app-wide and contains no account data. It is independent of account
credential adoption; a fresh paired-phone reply can update Sound while a locked
Keychain or older account generation leaves the Watch connection untouched. Sound
changes never rewrite credentials, change connection generations, register alerts
or reprice Energy. Legacy contexts without the optional record preserve the
existing choice; malformed optional records cannot change it or break the rest of
the transfer. An older phone build can still write the shipped Boolean: the next
launch preserves that owner choice and publishes a higher revision.

Watch currently has system haptics and no custom app audio player. This change
does not add a cue or promise independent control of WatchKit/system notification
tones. Any future app audio must read this same preference; operating-system alert
and silent-mode settings retain their existing behaviour. Physical delivery and
audibility are not claimed by source or simulator evidence.

`CelebrationEvent` gives each causal reward a typed intensity and collision-free
identity. It reuses `CelebrationSize` and the existing lamp mapping. It grants
nothing, acknowledges nothing and starts no feedback or screen. Repeated candidate
identity is not proof of once-only presentation.

`ReturnCelebrationEligibility` is dormant. It requires an explicit open-game input
and authoritative predecessor evidence, then compares the current start against
the latest earlier end at the exact seven-day elapsed boundary. Missing start,
invalid dates, empty/duplicate/overlapping/future rows and non-authoritative history
produce no candidate. There is no live caller, game-opening switch, recent-list
inference or new presentation queue. Future activation still needs complete
history, approved art, account-scoped once-only presentation storage and safe-moment
qualification. The existing `PetCollection.active` already rejects an unowned pet;
future level-99 scenes must use that current equipped selection, never a concept
placeholder or the first owned pet.

Terminal workout outcomes add optional `petWins` evidence, decoded as empty for
legacy payloads and omitted when empty. Values are known, unique skills in
canonical order. The evidence reads permanent accepted `skill_pet` rows for the
exact account and source workout. No new draw, reward write, push or celebration
is introduced. Both Hevy ingestion and Health reward settlement write those rows
before opening/finishing the outcome. The terminal reader excludes pending
shells. v16 restricts source-workout deletion/update, never mutates pet rows and
allows one permanent pet per account/skill; ordinary workout removal is a soft
delete. Thus replay, later ownership and source deletion do not fabricate or erase
this win evidence, and no database migration is needed.

The in-memory outcome acknowledgement copy now retains pet wins **and the existing
Bonus weekend evidence**. A focused failing test exposed that the old copy dropped
the latter. Progression and Kinetics remain preserved.

## Decisions and remaining visual work

The existing decision-log bytes and approved-visuals manifest are preserved.
Historical PR #313 traveller/celebration decisions are recorded as current
AD-042/AD-043, with their original source commit and IDs identified as provenance.
Current AD-040 fragment and AD-041 potion approvals keep their meanings.

The 02b banner choice, wordless return, equipped pet and one Sound preference are
settled. Character-dependent 04/05/06b/07b scenes still require actual-level and
equipped-kit character work. Individual 01/03/08 image verdicts remain pending;
accepted current casket masters are not replaced. No visual approval, character
runtime qualification or welcome artwork is inferred from this foundation slice.

## Qualification checkpoint

The external run receipt is
`MacOffload/Development/Scratch/ironroad/nt-celebration-foundations/ledger.md`.
Observed TDD includes missing model/API failures, actual empty Hevy/Health pet-win
evidence, an acknowledgement that dropped both pet wins and Bonus weekend evidence,
and an older-build preference write that initially lost its choice on relaunch.
Each production path was implemented after its relevant failing check.

The focused host gate passes 81 test definitions across ten suites, including
existing immediate-outcome, pet ownership, pending visibility, transaction rollback,
account isolation, haptic and pet-selection guards. After normal main integration
at `826c3b964dd82c9f5ec78c7f748fda2e5fabd03b`, the full host gate passes **4,134 tests
across 486 suites**. Generic Phone build-for-testing (including the embedded Watch
app) and the separate Watch unit-test-target build both pass. No source changed
between those final gates and the checkpoint below.

Actual isolated simulator execution passes **32 Phone tests**, with zero failures or
skips: Sound complete-context compatibility, feedback sound/haptic behaviour, Watch
connection ownership and inventory compatibility. The first Watch execution passes
**four existing master-contract tests**, including current-request companion sync.
These execute injected local transports, not a real radio connection or physical
audibility check.

The first Watch selection did not execute the two new Sound/stale-reply methods
because Swift Testing's method filter requires a `()` suffix. Result-tree inspection
caught the omission. The corrected two-method run was stopped before tests started
by the 40.75 GiB proactive capacity guard; its receipt records termination and no
result bundle was created. After capacity recovered, a separately recorded fresh
owned pair ran **both targeted Watch methods successfully**, with zero failures or
skips. The result tree confirms `WatchIndependentReadTests/soundAuthorityAndStaleReply()`
and `WatchIndependentReadTests/backgroundReplyIsScopedAndStaleCompletionCannotReplaceIt()`
individually. Xcode booted only the Watch; the paired Phone remained shut down.
Together the two Watch executions cover six distinct tests. The earlier four
contract tests were never substituted for the two Sound/current-request cases.

The controller reports independent source review approved at tested source
`826c3b964dd82c9f5ec78c7f748fda2e5fabd03b`. Subsequent changes are qualification
notes only; source hashes remain unchanged. Publication, merge and any release
remain controller actions, separate from these passing local gates.

The owned simulated 26.5 Phone/Watch pair used explicit names and a recorded pair
identity. Both real raw `.xcresult` bundles were copied externally, every file was
SHA-256 compared, and only then was this run's internal result staging removed.
The pair was shut down, checked against exact recorded identities and process
state, unpaired and deleted through `simctl`; both canonical device directories
are confirmed absent. The shared controller Phone was kept shut down and untouched.
No physical device, face editor, real permissions sheet or production endpoint was
used. Watch's raw log retains framework file/surface warnings alongside its passing
result; they are not silently reclassified as an error-free console.

All relocatable output uses the assigned external node Scratch directory; its
DerivedData, package checkout, Swift build and lightweight-harness build paths have
Time Machine exclusions. Unique source, plan and receipts remain included. The
volume UUID matched the authorised SSD. Boot began with 45.5 GiB internally free;
Phone boot left 44.6 GiB, Watch boot 42.8 GiB. The final test was capacity-stopped
at 40.7 GiB and the devices shut down. Free space subsequently measured 39.97 GiB
after pair deletion while other work was running, so no further native/runtime
operation was started. Only external receipt work continued until measured capacity recovered. The final
retry used a new manifest, started above 45 GiB, kept the 40.75 GiB proactive guard,
and booted only its owned Watch. Its sampled minimum free space was 44.23 GiB.
The new pair was also removed after raw-evidence
verification; the prior ownership receipt remains preserved. Exact measurements,
owned-device cleanup proofs, commands, runtime IDs and native result manifests are
in `owned-simulators.json`, `owned-simulators-retry.json` and the execution receipts
below the node Scratch path.

Phone result: `native-results/ironroad-celebration-phone-20261015T131158Z.xcresult`
(91 files, 49,714 bytes, all verified). Watch result:
`native-results/ironroad-celebration-watch-20261015T131330Z.xcresult` (see its receipt
for file/byte counts). Cancelled targeted attempt: `watch-execution-20261015T131442Z-receipt.json`.
Source hashes and the compact status receipt are recorded beside this note.

Resolved targeted Watch result: `native-results/ironroad-celebration-watch-20261015T132108Z.xcresult`
(31 files, 20,297 bytes, all verified). The two requested methods passed on watchOS
26.5 using the already-tested binaries; no Phone tests or generic builds were
repeated and no physical devices were used.

## Controller integration and review

Fresh-context independent source review approved `826c3b96`. All 21 tested-source hashes still match after the two final Watch methods passed. Normal main integration `beed3d4a` adds only the accepted sculpt archive, documentation and roadmap changes; executable, test and project source is unchanged. No repeat full/native suite is needed for these metadata-only changes.

The completed child is `nt-celebration-foundations`. Parent `nt-celebrations` retains approved scene integration, character-dependent artwork, unruled image verdicts, full visual/physical delivery and game activation. App-wide Sound preference propagation is implemented; existing Watch system haptics are retained and no custom Watch audio player or physical end-to-end delivery is claimed.

## Energy and immutable-evidence integration

Normal Energy integration plus the merged historical-report branding fix was qualified at `e2fdc3518fe7cdc5e59265931fe30d7017f1c4fd`:159 affected host tests/20 suites and the combined arm64 native test build passed. All21 owned source hashes still match the independently reviewed and runtime-tested foundation. The first post-Energy attempt stopped at the newly preserved historical XML branding preflight before compilation; that failure is retained and resolved by PR #402, without rewriting the evidence.

The latest main integration adds only held lift source preservation, receipts and roadmap state; no executable, test or project dependency changed. The original full4134/486 host and32 Phone+six distinct Watch execution results remain labelled by their qualified source; they were not repeated or relabelled as new runtime results. The integration guard stayed active and retained at least42.41GiB internal free. No simulator or physical device was used by this integration check.
