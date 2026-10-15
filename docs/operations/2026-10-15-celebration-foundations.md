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
account isolation, haptic and pet-selection guards. Native Phone build-for-testing
with the embedded Watch app passed before the final legacy-writer compatibility
adjustment. Its initial new-test macro error was corrected; raw failure and passing
logs are retained. That is compilation evidence, not executed native unit tests.

Final current-main integration, the full host gate, final Phone/Watch test builds,
executed companion tests and independent review remain controller gates. No
simulator was booted by this worker and no physical device was used. New source
hashes are recorded beside this note for the controller's integration comparison.

All relocatable output uses the assigned external node Scratch directory; its
DerivedData, package checkout, Swift build and lightweight-harness build paths have
Time Machine exclusions. Unique source, plan and receipts remain included. The
volume UUID matched the authorised SSD. At the final storage check, internal space
was 45 GiB and SSD space 934 GiB. No temporary internal result bundle was created;
small tool-managed preferences/control data remain internal under standing policy.
