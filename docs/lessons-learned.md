# Ironroad — lessons learned

A living record of what this project got wrong once, so it does not get it wrong
twice. **Read this before you start work.**

Every entry earned its place by costing real time or nearly losing real work.
None of it is general advice; all of it is specific to this repository, its
toolchain, and the way several agents work in it at the same time.

## How to use this file

- **Add** entries when something bites you. Do not wait to be asked.
- **Also add** a practice that demonstrably saved you, and say what it
  caught. A record of only failures teaches what to avoid and nothing
  about what to do instead.
- **Never delete** an entry because it looks obvious. It was not obvious to the
  person who had just been burned by it.
- **Amend** an entry when you learn more, and say what changed.
- Keep the shape: what happened, why it matters, what to do. A lesson you
  cannot act on is a story.
- Date entries. A lesson about a tool version expires; a lesson about how
  people work does not.

## Superseded fight references remained easy to mistake for current art

*2026-09-24*

Old fight frames and numeric-intent candidates stayed linked from galleries,
specs and plans after AD-027/028 replaced them. A new Moor Bandit board also
used the approved image but flattened its diagonal staging. Ollie rejected
that composition and requested removal of the obsolete scenes. Keep retired
images in Git history, point current documents at `design/style/fight.png`,
and compare the finished composition with the anchor before presenting it.
Supplying the right reference to imagegen is not proof that its output follows it.

## If you read only five things

1. `git checkout --ours` / `--theirs` on a **document** is almost always wrong.
2. A merge with **no conflicts** can still produce broken code. Run the gates.
3. The test suite **cannot** catch container-only failures. It never runs on
   Linux SQLite and never builds the production image.
4. **Never `git stash`** here. The stash is shared across every worktree.
5. Reconcile a diverged branch **early**. The cost grows with every commit.

---

## Rendering and device verification

### A loadable animated model is not yet a correct live character
*2026-09-08*

**What happened.** The first USDZ lab passed import and control tests but showed a
floating spear and magenta equipment. The spear's source positions were already
in character bind space, so a second socket transform displaced them. RealityKit
combined each file's parts into one ModelEntity; replacing its multi-slot material
table with one material left other submeshes unmapped. Independently resumed
equipment clips then drifted from the body, caught by a real-phone component check.

**Why it matters.** A mesh count, five named shapes and a successful build do not
prove correct attachment, rendering or simultaneous deformation. Screenshots and
sampled runtime poses caught problems the initial tests could not.

**What to do.** Preserve canonical coordinates, each imported material slot and
its source name. Sample all derived instances on one presentation clock. Check
the actual imported growth weights and joint transforms while motion runs, then
inspect signed-phone captures. Keep that engineering proof separate from art
approval. `tools/character/runtime/README.md` records the tested path. For the
existing Keychain persistence tests, see *Keychain tests need a signed simulator
host* under Simulator qualification.

## Xcode 27 migration rehearsal module maps

*2026-09-19*

The deployment rehearsal's 22 database tests and REPL library built, but its
standalone import failed with missing `CNIOAtomics`. SwiftPM's Xcode build layout
puts generated maps under `.build/out/Intermediates.noindex/GeneratedModuleMaps`
as `<Module>.modulemap`; the helper only finds files named `module.modulemap`.
Pass those generated files explicitly with `-Xcc -fmodule-map-file=<path>` when
running the migration-only Swift helper. Do not mistake a successful library
build for a successful migration. The September 19 release separately booted
the exact amd64 production image twice against the fresh snapshot copy and
verified the migration ledger, integrity and protected table contents.

## Formula approval is not approval to redesign a screen

*2026-09-19*

Ollie approved primary/ancillary roles and 70/30 Power weighting, but not a
redesigned Skills tab. Group headings, reordered tiles and extra scrolling were
rejected before PR #110 merged. Restore the existing grid and retain the weighted
calculation. Treat changes to a formula's inputs separately from changes to the
screen that displays them; do not turn internal roles into visible sections
without an explicit presentation request.

## Independent companion payload revisions

### An unchanged energy snapshot can still carry a new bag
*2026-09-19*

The full Watch suite caught two existing inventory sync failures: the adapter
only processed inventory after accepting a newer energy snapshot. A bag-only
phone change and an idempotent redelivery therefore failed. Keep inventory's
revision independent, but permit it only in the exact persisted phone scope and
snapshot with no newer connection adoption pending. Test old/foreign contexts,
secure-storage recovery and failed connection switches as well as duplicate
bags; loosening the ownership replay guard itself would break those barriers.

## Swift 6.4 native test macros

### Expand nested requirements into local values
*2026-09-19*

Xcode 27 rejected two existing Inventory connection tests with recursive
expansion of `#require`: both parsed a value with another `#require` inside
its argument. Unwrap the context, then parse and unwrap the transfer on separate
lines. Keep the assertion intact. This was caught by the native compile gate;
the portable package does not build app-only test sources.

## Remote sessions without a toolchain

### A Claude Code web container can edit Swift but cannot compile it
*2026-09-14*

**What happened.** The level-up feedback change (`nt-level-up-feedback`) was
written in a claude.ai/code remote container that had neither a Swift
toolchain nor a running Docker daemon. Every Swift change across Core,
Persistence, APNs, the phone, the Watch and both extensions, including a
notice-table rebuild migration, left that session uncompiled and untested.

**Why it matters.** The roadmap contract releases a node to `branch` only when
the tests pass on the branch. A session that cannot run them must leave the
node `active`, say so in the PR and the handover, and never describe the work
as verified. A migration in that state is the exact shape that once
crash-looped production.

**What to do.** Check `swift --version` and `docker info` at the start of a
remote session. If both are missing, keep changes mechanical, grep every call
site of a renamed member by hand, write the tests anyway, and hand the branch
to a session with Xcode or the Linux image for the gates before merge.

**Amended 2026-09-14, by the session that ran the gates.** The hand grep
missed one caller inside a `#if DEBUG` proof screen, one test still read the
old member, one ledger expectation lacked the new migration, three receipt
tests still expected the removed dialog and card, and one fixture now raised
Fitness and crashed the whole package run. Each is written up below; the
useful summary is that "grep by hand" needs to include DEBUG-only code and the
arithmetic of every fixture the change touches.

## Watch complication art

### Design the alpha channel and inspect the actual slot
*2026-09-13*

**What happened.** Build 1341 rendered all three complication values, but the physical tinted face turned the Kinetics icon into a white disc. Three stacked rows also wasted the tiny circular slot. A successful install and a colourful contact sheet had not established good face artwork.

**What to do.** Treat the complete circular slot as the design surface. The revised coin carries its number inside the token; weapon and boot use only a symbol and value. Preserve tinted detail in alpha, bound the actual source pixels, and check zero, unavailable and large balances at 34–44 points. Export against the intended dark background: a transparent white image viewed against white hides the very engraving being checked. Keep simulator exports distinct from physical face acceptance, and retain picker/accessibility names when visual labels are removed.

## Verifying a branch that was written without a compiler

### A stale call in a big SwiftUI body reads as a type-checker timeout, not a missing argument
*2026-09-14*

**What happened.** The level-up feedback branch renamed `WatchLevelUpGain.skill`
to `subject`. One caller survived inside a `#if DEBUG` proof screen in
`IronroadWatchApp.swift`, and the compiler reported it as "unable to type-check
this expression in reasonable time" at a *different* line of the same `body`,
first line 191 and, after an unrelated extraction, line 61. A refactor of the
reported expression moved the error; fixing the stale `.init(skill:)` removed it.

**Why it matters.** The solver gives up on the whole body when one implicit
member expression cannot resolve, so the location it names is noise. Splitting
the named expression looks like progress and is not.

**What to do.** When a body that compiled on master times out on a branch, grep
the branch for the members it renamed, including `#if DEBUG` and proof code,
before touching the reported line. Compile gates catch it; a grep is faster.

### `#expect(try …)` inside a database closure does not compile
*2026-09-14*

**What happened.** A rebuild test asserted three `#expect(try Row.fetchAll(...))`
lines inside `database.writer.read { db in … }`. Swift infers whether that
closure throws from the `try` keywords it can see, and the macro's `try` is not
among them, so the build failed with "errors thrown from here are not handled".

**What to do.** Fetch inside the closure into a Sendable snapshot, return it,
and assert outside, as `SQLiteTestRowSnapshot` was made for. The same shape
also survives the pinned Linux compiler (see the 2026-09-09 entry above).

### A derived notice changes the arithmetic of every fixture
*2026-09-14*

**What happened.** Fitness became a notice subject computed from the fifteen
skill levels. An outbox-ordering test chosen for two skills (chest 30, back 17)
now produced a third notice, its two-item delivery ID generator called
`removeFirst()` on an empty array, and the whole parallel test process died
with `Fatal error: Can't remove first element from an empty collection`: no
summary line, 1,656 tests reported, the rest never ran.

**Why it matters.** A crash in one test hides every other result, and a run
without the `Test run with N tests` line is not a run. Any fixture that raises
skills can now raise Fitness too; the expected notice count is a formula, not
a count of the skills you typed.

**What to do.** When a run ends without a summary, search the log for `Fatal
error` before reading anything else. When adding a derived subject, compute
`HeadlineNumbers.fitnessLevel` for every fixture that raises levels and extend
the expectation rather than dodging it: the ordering test now pins Fitness
last with its own reversed delivery ID.

### The migration rehearsal copy may already be on the Mac
*2026-09-14*

**What happened.** The runbook's snapshot drill creates billable Fly resources,
and downloading the live `/data` triplet was refused by the session's tool
policy. A checksum-verified stable copy of the serving Machine's database from
the previous release session was already at
`/private/tmp/ironroad-production-readiness-*/database-*/verified.sqlite`,
mode 0600, with a `receipt.json` naming the Machine, the time and every hash.

**What to do.** Look there first, check the receipt, and say in the record
which day's copy was used; the v38 rehearsal ran on the 13 September copy. For
a container run, seed a Docker volume (`docker cp` into a created container,
then `chown 10001`) rather than bind-mounting the scratch folder, which the
image's unprivileged user cannot open. After a clean shutdown the copy is a
WAL database with no `-shm`, and `sqlite3 -readonly` refuses it with "unable
to open database file"; open it read-write once, then verify.

### The phone acceptance runner rots whenever Settings moves
*2026-09-14*

**What happened.** `tools/qa/check_workout_phone.py` had not been run since
PR #88 regrouped Settings on 13 September. Its test still looked for the keys
disclosure on the overview, a `phone.settings.close` button and a
`TOTAL LEVEL 15` label; three runs in a row failed before any workout was
sent, each one screen further along. The loop UI test on master already used
the new identifiers, so the drift was visible in the repository all along.

**What to do.** Treat the acceptance runner as part of any Settings or Skills
screen change: run it, or at least grep its identifiers against the app, in
the same PR. When it fails at setup, read which control it could not find
and compare with `IronroadNativeReviewTests`, which walks every Settings page.
Do not run `tools/scripts/qa-teardown.sh` while the runner is up: it killed the
runner's own server and the run with it.

**23 December update.** It rotted again, and so had the notification, lost-fight and
new-best checks, because nothing runs any of them between releases. After December's
release each stopped on a change made to the app between 13 September and 15 October;
none had found a fault in it. What they had missed:

- Notifications has a page of its own in Settings (13 September).
- A workout's finished diary tasks are celebrated on a page that covers the app
  (28 September). XCTest only said "Not hittable" of a tile behind it.
- A result whose workout won something leads to its chest with Continue, so the
  stored action has no button there (4 October).
- An identifier on a group reaches each of its parts, since the combined labels went
  with the accessibility code (4 October). Ask for the part that says the sentence.
- The comma in a figure is a picture, so a label reads "+36684" (5 October).
- The Total level after the captured workout was typed into the test, and new exercise
  shares moved it from 168 to 176 (12 October). The outfits have since moved it to 84.
- A level-up banner's rays belong to its button but take no touch (15 October). XCTest
  aimed at them; touch the middle of the banner.
- The connection page builds its rows as they come into view, and on 15 October a status
  row and Developer settings pushed "Access details" out of sight: a test must scroll to
  it. The shell keeps a closed page in the element tree: wait for `phone.shell.overlay`
  to go.
- Delete clears only what stands before the cursor, and a tap puts the cursor where it
  lands. Part of the old address stayed, so Save refused the new one, and looked dead
  because its reason was out of sight. Tap behind the text, and read the field back.

**25 December update.** Two more:

- A result opened again after its chest was opened no longer says Continue (24 December).
  It shows its stored button, or View inventory if the result leads with its loot. The
  check had passed the evening before, and that change was then made on the same branch:
  run it again after the last change to a result's page.
- The pill lay over the server's address: see "A touch by place" below.

After a stopping failure an `async` tear-down hangs the runner, whatever it does: see "A
screen test's clean-up must not be `async`" below. If a run hangs all the same, interrupt your own
`xcodebuild` with `kill -INT`, export the bundle's attachments and read "App UI
hierarchy", which shows what was in front.

### A Simulator push shows nothing until the app has asked for permission
*2026-09-14*

**What happened.** `xcrun simctl push` of a Fitness level-up to a fresh QA
simulator drew the in-app fallback banner while the app was in front and
nothing at all once it was closed: the app had never requested notification
authorisation, so the system dropped the alert silently.

**What to do.** Run the XCUITest acceptance flow first, which connects the app
and answers the permission prompt, then push. And keep exactly one simulator
booted around `ironroad-qa reset`: run during the native UI tests, it removed
the test simulator's Ironroad Energy documents, exactly as `qa-rig.md` warns.

## Simulator qualification

### Keychain tests need a signed simulator host
*2026-09-15*

**What happened.** PR #100's iPhone tests were first run with
`CODE_SIGNING_ALLOWED=NO`, copied from a compile-only gate. Connection saves
and Keychain reads failed across otherwise unrelated body-mass, notification
and workout tests; the compiled app had no entitlements. Rebuilding the same
sources with simulator ad-hoc signing (`CODE_SIGN_IDENTITY=-`,
`CODE_SIGNING_ALLOWED=YES`) made all 83 XCTest and 321 Swift tests pass.

**What to do.** Use unsigned builds for compile checks only. Execute native
Keychain tests with a signed simulator host and inspect its entitlements when
several save/scope tests fail together. Do not weaken account-isolation tests
to accommodate an unsigned host. This does not require physical-device
provisioning or production credentials.

## Merging and concurrent agents

### A GitHub environment token can hide valid saved access
*2026-09-09*

**What happened.** Git SSH could push this private repository, but the connector
and ordinary `gh` calls reported 404 or “Could not resolve to a Repository”. The
Watch PR was successfully created using the already authenticated local `gh`
session after omitting `GH_TOKEN` and `GITHUB_TOKEN` for that command.

**Why it matters.** An inaccessible repository under one credential does not
establish that its name is wrong or the local saved session lacks access.

**What to do.** Verify with
`env -u GH_TOKEN -u GITHUB_TOKEN gh repo view OlliePage/ironroad --json nameWithOwner`.
If that existing session has the required access, use the same scoped invocation
for the authorised PR operation. Do not print token values, modify global auth or
search unrelated credential stores. Use `--body-file` for multiline PR text.

### `--ours` / `--theirs` is for generated files, not documents
*2026-09-03*

**What happened.** Two merges were resolved by taking one side of a conflicted
file wholesale. `README.md` lost the row documenting a newly required secret.
`docs/operations/production-runbook.md` reverted to a version stating that
production had not been deployed — hours after it had been. Both were found only
by diffing the merged result against both parents afterwards.

**Why it matters.** A code conflict usually means *one of these is right*. A
document conflict usually means *both sides added something true*. Taking a side
silently discards half the truth, and unlike code it will not fail to compile.

**What to do.** For any `.md`, merge by hand, or take one side as a base and
re-apply the other's additions. Reserve `--ours`/`--theirs` for `.pbxproj` and
other generated artefacts — and for those, prefer deleting and regenerating.

### A clean merge can produce broken code
*2026-09-03*

**What happened.** `app/sources/iOS/PhoneRootScreen.swift` merged with **no conflict
markers**. One branch had replaced the `destination` property with a shell state
machine; the other had added navigation assigning to `destination`. Git
interleaved both into code referencing a property that no longer existed. Only
the iOS compile gate caught it.

**Why it matters.** A conflict announces itself. This does not. Two branches
editing *different lines* of one file can still be semantically incompatible —
exactly what happens when one removes something the other starts using.

**What to do.** After every merge run `swift test` **and both compile gates**,
even when git reported no conflicts. "It merged cleanly" is not evidence.

### Commit ancestry is not content verification
*2026-09-03*

**What happened.** An agent's final commit was confirmed as an ancestor of
master and every source file it named was present — and content was still
missing, dropped by a conflict resolution several commits earlier.

**Why it matters.** `git merge-base --is-ancestor` proves a commit is in the
history. It proves nothing about whether something later undid it.

**What to do.** Verify integration by checking for the **content** you expect:
grep for specific symbols, table rows and headings. Diff the merged file against
both parents wherever a conflict was resolved by hand.

### Two branches from one base both add "the next" migration
*2026-09-03*

**What happened.** Two agents branched from the same commit and each added a
migration named `v9`. GRDB identifies applied migrations by name, and production
had already applied one, so the resulting schema depended on registration order
rather than intent. The second was renumbered to `v10` during the merge.

**Why it matters.** Migration identifiers are a shared namespace with no
locking. Nothing warns you; the collision surfaces only as a database that is
subtly the wrong shape.

**What to do.** Before adding a migration, check **master** for the highest
identifier, not your own branch. Expect to renumber at merge time, and keep the
migration's content independent of its number.

### Divergence is cheap early and expensive late
*2026-09-03*

**What happened.** A branch cut before a repository-wide rename was reconciled
at two commits in about ten minutes. A second branch left to reach eleven
commits — one of which rewrote the exact file that already conflicted — took
over an hour.

**Why it matters.** The conflict surface grows monotonically. The worst case is
a branch that rewrites a file the base has also rewritten.

**What to do.** Reconcile a structurally diverged branch at its next clean
commit boundary, not at the end. If a mechanical transformation caused the
divergence, keep it replayable as a script. The original rename helper
(preserved at commit `d590171`) turned a 119-file rename into three commands.
It was retired from the current tree on 2026-09-13 after the rename was
complete; recover that historical version only for an explicitly scoped replay.

### Never `git stash` in this repository
*2026-09-02*

**What happened.** Recorded in `CLAUDE.md` before this file existed, and worth
repeating: `refs/stash` is one stack shared by every worktree. A pop takes
whatever is on top, which may be another agent's work.

**What to do.** Commit instead. A WIP commit is cheap, per-branch and
recoverable. To undo one file, name it: `git checkout -- path/to/file`.

### Never revert by path while another agent is working
*2026-09-02*

**What happened.** `git checkout -- docs/superpowers/plans/` was used to undo
one agent's own changes. Three files in that directory held another agent's
uncommitted edits. They were never staged, so they were destroyed permanently —
confirmed unrecoverable via the stash and `git fsck`.

**Why it matters.** A path-scoped revert cannot tell your changes from anyone
else's under that path, and gives no warning.

**What to do.** Name explicit files. Never a directory, never `.`, whenever
another agent might be live.

---

## The toolchain lies to you locally

### A valid signature does not prove a Watch extension can be installed
*2026-09-13*

Build 1318 passed signature and entitlement audits, then the Watch rejected the
new complication extension with `0xe8008012`. Its automatic signing reused a
September 2 wildcard profile that omitted the Watch; the parent app's September 6
profile included it. A generic iOS destination did not force the Watch's inclusion.

Use the actual selected hardware destination for signing. Before any install,
decode the embedded profile for each selected app and every extension, checking
expiration and that device's hardware UDID. The phone and Watch need their own
allowlists. Keep complete profiles out of logs. Build-only without devices cannot
prove eligibility and must say so. Connection resets cannot repair a missing UDID.

**Amended later on September 13.** Requiring the physical Watch as an Xcode
build destination introduced another failure: it timed out waiting for debugger
preparation even while `devicectl` reported the Watch unlocked and its developer
disk image usable. Keep generic build destinations and enforce hardware membership
in all selected embedded profiles immediately before installation. For this Mac,
backing up just the identified stale wildcard profile let automatic signing create
a fresh profile containing the Watch. No certificate, pairing or app data was reset.

### Watch test frameworks need a device-relative runpath
*2026-09-09*

**What happened.** The normally signed Watch app launched, but physical unit
tests stopped before connecting. The device crash report named a missing
`IronroadCore_…_PackageProduct.framework`. Xcode had embedded it in the test
host; the executable searched its root and a Mac build-products path, omitting
its own `Frameworks` directory. Simulator tests had masked the omission.

**What to do.** Inspect the actual device crash report, embedded framework and
Mach-O runpaths before blaming test-runner support. Set the Watch application's
`LD_RUNPATH_SEARCH_PATHS` to `$(inherited) @executable_path/Frameworks` in
`project.yml`, then regenerate. Do not add a second framework embed phase:
Xcode already creates one for the test action and duplication fails the build.
After the runpath fix, all 77 Watch tests passed on the physical Ultra. Ordinary
app installation, real-data reads and manual interaction remain separate checks.

### The test suite cannot catch container-only failures
*2026-09-03*

**What happened.** Migration `v7` used `ALTER TABLE ADD COLUMN … CHECK (…)`.
macOS SQLite 3.51 accepts it; the older SQLite in the Ubuntu jammy container
rejects it with a bare `SQL logic error`. All 504 tests passed while the
deployed server crash-looped on boot.

**Why it matters.** Tests run against whatever SQLite the host has. Production
runs a different one. The suite is structurally blind to the difference.

**What to do.** Treat any migration change as unverified until it has run on
Linux. Prefer SQL that is uncontroversial across versions — plain `ADD COLUMN`,
or `NOT NULL DEFAULT`, or a full table rebuild with the constraint in
`CREATE TABLE`. Enforce value constraints in Swift, where they are tested.

> **Amended 2026-09-03, the same day.** This entry was not enough. Migration
> `v10` shipped the identical construct three migrations later and crash-looped
> production again. `MigrationPortabilityTests` now fails the build on it. See
> the entry below.

### Check the built app metadata as well as its push entitlement
*2026-09-09*

The signed physical iPhone and Watch carried `aps-environment=development`, but
both runtime registration helpers returned unavailable because
`IronroadAPSEnvironment` was missing from their built Info.plists. The custom
`INFOPLIST_KEY_IronroadAPSEnvironment` build setting had not emitted that arbitrary
key. Coordinator tests injected an environment, and signing audits checked only
the entitlement, so neither caught the packaged-app gap.

Use explicit XcodeGen `info.path`/`properties` inputs for the custom key while
retaining `GENERATE_INFOPLIST_FILE=YES` to merge platform-generated fields. Test
`Bundle.main` through the real production availability helper in both hosted
app suites. Run `tools/scripts/verify-push-build-metadata.py` against actual signed
products and compare metadata to the signature; the optional prior-plist baseline
proves system keys and values survived. The check failed on the old physical
products and passes on the corrected products, with only this key added.

### A comment on one migration does not protect the next
*2026-09-03*

**What happened.** The fix for `v7` above removed the `CHECK` and left a long
comment explaining why. `v10`, written the same day, added
`ADD COLUMN event_schema_version INTEGER CHECK (…)` and crash-looped the
server on boot: it rebooted every eight seconds and every route returned no
connection, minutes after the Hevy webhook had been pointed at it.

It was audited before that deploy and passed. The audit was
`grep 'ADD COLUMN' Database.swift | grep -i check` — which matches only when
both words are on one line. The `CHECK` sat on the next line. The grep returned
nothing and the migrations were reported clean.

**Why it matters.** Three separate defences failed in the same direction. The
test suite could not see it, because macOS SQLite accepts the statement and 795
tests passed against the broken migration. A comment could not see it, because
comments do not run. And a manual grep could not see it, because SQL here spans
lines and the grep did not.

**What to do.** When a defect recurs, the fix is not a better comment — it is a
test that fails. This one has to be source-level, since no runtime test on a Mac
can reach it: `MigrationPortabilityTests` reads `Database.swift`, scans the
contents of each `"""` SQL literal, and rejects any that contains both
`ADD COLUMN` and `CHECK`.

Two details of that test are load-bearing, and both were mistakes first. It
scans *inside* the literals, because the first version flagged the prose
comments — they contain the words "ADD COLUMN with a CHECK" precisely because
this keeps happening. And it scans the *whole literal*, not line by line,
because line-scoped matching is what missed `v10`.

### Deploy gates rot silently when you do not deploy
*2026-09-03*

**What happened.** The `Dockerfile` copied `game/tests/` *after* `swift build`, as a
deliberate cache optimisation. SwiftPM validates every declared target's source
directory while loading the manifest, even for `--product`, so the build failed
outright. It had been broken since the manifest gained a test target and went
unnoticed because nothing had been deployed in between.

**Why it matters.** A build path you do not exercise is not a build path you
have. Both defects above reached the same first deploy together.

**What to do.** Run the Linux image build in CI on every change to
`Package.swift`, the `Dockerfile`, or any migration. Deploy often enough that
the gap between "tests pass" and "it runs" stays small.

---

## Working through the harness

### A web session cannot run the Swift gates, and cannot fetch a toolchain either
*2026-09-14*

**What happened.** The remote Claude session that built `pr-cardio` had no
`swift` binary, no Docker daemon, and a network policy that blocked every
route to a toolchain that was tried: swift.org, Docker Hub's and AWS's image
blob CDNs, GitHub's package CDN, the Fedora and openSUSE mirrors. The code
went to the branch with `./tools/scripts/test.sh` and `xcodebuild test` both unrun,
and the roadmap node deliberately left `active` rather than released to
`branch`.

**Why it matters.** The roadmap contract's `branch` status means "tests pass
on your branch". A session that cannot run them must not claim it, however
carefully the code was read. Half an hour went on the toolchain hunt before
that was accepted.

**What to do.** In a web session, decide in the first minutes whether the
work needs a compiler. If it does, write the code and its tests, register any
new files in the checked-in project, say plainly in the handover and the pull
request that neither gate ran, keep the node `active`, and leave the release
to a Mac session. Do not spend the session trying to route around the network
policy.

### `read -p` is not zsh, and prompts do not work through `!` at all
*2026-09-03*

**What happened.** A command collecting secrets failed twice. In zsh, `read -p`
means *coprocess*, not *prompt*, and errors with `no coprocess`. Rewritten with
`printf` + `read`, it failed again: commands run through the `!` prefix have no
TTY, so `read` returns immediately with an empty value. Both attempts **staged
empty secrets** rather than failing.

**Why it matters.** The failure was silent and produced a plausible success
message.

**What to do.** Never use interactive prompts here. Pass values as arguments,
read them from a file, or run the command in a real terminal.

### A `swift test --filter` that matches nothing exits 0
*2026-09-03*

**What happened.** `swift test --filter "Migration portability"` printed
`Executed 0 tests, with 0 failures` and `Test run with 0 tests in 0 suites
passed`, and exited successfully. The filter takes the *type* name
(`MigrationPortabilityTests`), not the `@Suite` display name. The test being
verified had not run at all.

**Why it matters.** A green filtered run is the moment you are most inclined to
believe a test works. This is the second time in one day that a test reported
success without exercising anything — the other was
`#expect(throws: (any Error).self)` passing on Linux with and without the fix.

**What to do.** Read the test count, never just the exit status. If a filtered
run does not say how many tests ran, it did not tell you anything. And prove a
new guard by breaking the thing it guards: reintroduce the defect, watch the
test fail, then restore. A test that has never failed has never been tested.

### Two secrets with the same digest are two empty strings
*2026-09-03*

**What happened.** `fly secrets list` showed `BODY_MASS_KG` and `HEVY_API_KEY`
sharing digest `49bb8a67b557e235`. Identical digests for unrelated values are
only possible if the values are identical — here, both empty.

**What to do.** After setting secrets, list them and confirm every digest is
distinct. It is a free integrity check that catches silent input failures.

### Make required configuration fail at boot, not at first use
*2026-09-03*

**What worked.** `NOTIFICATION_WRITE_API_KEY` was added as a sixth required
secret. `ServerConfiguration` does three things with it, not one: `required(…)`
so a missing value throws; a floor of 32 characters with at least 8 distinct
ones; and a distinctness check rejecting any credential equal to any other.

That combination caught two separate failures that would otherwise have
shipped. A `-X theirs` merge dropped the variable from the README's secret
list. And two Fly secrets were staged as empty strings by a prompt that never
ran. Two empty strings fail all three checks, so the server would have refused
to boot rather than authenticating anyone who sent an empty header.

**Why it matters.** This is the file's first entry about something that went
*right*, and it is here because the practice is transferable. Outside the Swift
code the variable is named in nine more places — `README.md`, `HANDOVER.md`,
`app/README.md`, two operations documents, two plans,
`.github/workflows/ci.yml` and `tools/scripts/verify-notifications.sh`. No human
check reliably covers nine places.
The boot check is what makes the propagation *verifiable* rather than merely
documented: miss one, and the server says so at start-up instead of silently
accepting an empty credential on the first request.

A credential that defaults to `""` does not disable authentication. It converts
authentication into a check that passes for anyone who sends nothing.

**What to do.** When you add a required credential, add it to
`ServerConfiguration.swift` **first** — `required(…)`, a length floor, and the
distinctness check — before you add it to any document. Then propagate. Prove
the propagation with `grep -rl` rather than memory, and confirm on Fly that
every secret digest is distinct.

### A signal file can pause an agent but cannot re-instruct one
*2026-09-03*

**What happened.** A file-based channel held an agent successfully. On release
it read `STATUS: RESUME` once, exited its polling loop and finished its work. A
correction appended to that file afterwards could never reach it.

**Why it matters.** The channel is live only while the agent is polling. After
release it is a dead letterbox.

**What to do.** Put everything the agent needs — including how to report
completion — in the message that releases it. You get exactly one shot.

### Silence and success look identical
*2026-09-03*

**What happened.** A watcher was armed to report when agents finished. It could
only report success, so a stalled agent and a working agent produced the same
output: nothing. The completion signal was also never requested, so the watcher
waited for something that could not arrive.

**What to do.** A watcher must report **both** the outcome you want and its
absence after a threshold. Before arming one, ask: *if this died right now,
would I find out?* For session-length watches use `Monitor` with
`persistent: true` — a backgrounded bash loop was killed repeatedly.

---

## Assets

### A generated scheme can disagree with the actual product filename
*2026-09-08*

**What happened.** The Watch target is named `IronroadWatch`, but deliberately
builds `Ironroad.app`. XcodeGen 2.46.0 emitted `IronroadWatch.app` in the
shared scheme. Both app builds passed and regeneration initially matched
the repository, yet opening Xcode repaired the name and dirtied the scheme
again. A compile pass did not prove that the IDE and generator agreed.

**What to do.** Generate through `tools/scripts/regenerate-project.sh`, which now
normalises the Watch scheme's buildable name to the real product. Check
scheme references against the built product, and check regeneration again
after opening Xcode. Do not keep committing Xcode's incidental XML formatting
or hand-edit a generated scheme while leaving its generator wrong.


### A native font can silently fall back in a browser preview
*2026-09-08*

The directional-tab motion study embedded the app's `runescape_uf.ttf`. Its
icons loaded and its interactions passed, but Chromium rejected the font:
two format-4 cmap sentinel mappings sent U+FFFF to glyph 97, beyond the final
glyph index 96. The preview silently used a serif fallback. Inspecting the
screenshot and `document.fonts` caught it; page-error events alone did not.

The concept's embedded font copies map those sentinels to glyph zero and carry
recalculated checksums; the app's source TTF was left untouched. For browser
previews, explicitly verify custom fonts load as well as images, and inspect
text at the intended size before reporting a match to the app.

### Generated art arrives as a full-canvas export
*2026-09-03*

**What happened.** A map avatar shipped as a 1024×1536, 1.2 MB PNG — the same
dimensions as the map plate — of which the sprite occupied 621×1440 and the rest
was transparent padding. It rendered correctly inside a 44×52pt frame while
carrying a megabyte of nothing into the bundle. It was also in the **1x** slot,
so those pixels were treated as points and block-upscaled on every retina
screen.

**What to do.** Crop every generated sprite to its alpha bounding box, rescale
with interpolation disabled so the pixel grid survives, and put it in the scale
slot matching its render size — for a 44×52pt marker, 3x. The result here was
67×156 and 20 KB: a sixtyfold reduction with no visual change.

**Watch complication amendment, September 13.** A 17-point SwiftUI image frame
did not make its source bitmap small. Physical selector previews showed Fitness
(88-pixel source) while Energy (128 pixels) and Kinetics (1,254 pixels) remained
system placeholders. Rasterize the retained artwork to the actual maximum icon
size before passing it to WidgetKit, and test the resulting bitmap dimensions.
ImageRenderer component exports alone do not exercise watchOS's widget image
limits; require physical face acceptance as well.

---

## Design and specification

### Compute the numbers before writing the rule
*2026-09-03*

**What happened.** The spec banned permanent XP multipliers because they
compound, and set a calibration target of reaching level 70 in about a year.
Computing sessions-per-level from the shipped formulas showed the target was
already missed by 2.13×, and that a late level cost over two years — so the ban
had made the late game unplayable. A linear correction could not serve both ends
of an exponential curve; a quadratic could.

**Why it matters.** Both the rule and the target sounded reasonable and were each
wrong by more than a factor of two. Nothing but arithmetic would have shown it.

**What to do.** Before writing or defending a progression rule, compute what it
produces at the extremes. Put the numbers in the spec beside the rule so the
next person can check them.

### Measure XP per muscle group, not per session
*2026-09-03*

**What happened.** Session-count figures were quoted for hours using a
whole-session XP total to pay for a single skill's level. Every number was about
threefold optimistic.

**Why it matters.** A level belongs to one skill. A session's XP is split across
every muscle group it touched, and a given group is trained roughly twice a week.

**What to do.** The unit is **one muscle group on a day it is trained**: about
five working sets near 85%, `5 × 10 × 100 × 0.85^2.5 ≈ 3,330 XP`, about 104
times a year. Use it for every progression estimate.

### Record the designs you rejected, and why
*2026-09-03*

**What happened.** The world map design went through four rejected mechanics —
route affinity, boss weaknesses, a cardio bonus on Move Points, hard skill gates
— each failing the same test: it would have made the app pay differently for
different training, which is prescription. Recording only the survivors would
have invited someone to re-propose all four.

**What to do.** In a design document, record the rejected options beside the
chosen one, with the test that killed them. It is the cheapest defence against
relitigating a settled decision.

### The economy rule failed its own formula
*2026-09-06*

**What happened.** Four world-map designs were rejected for "paying
differently for different training" while `P = 1 + 4(L/99)²` paid an
identical set 2.8× more in a strong skill than a weak one.

**Why it matters.** A rule that the core formula cannot pass is not a rule;
it is a preference wearing one.

**What to do.** Compute the rule's own test against the existing numbers
before rejecting anything on it. The replacement, the speech rule, is
checkable by a scan, which is why it survived.

### Two calibrations, each right alone
*2026-09-06*

**What happened.** Round one set prayer at 136 XP a minute to honour the
spec's level-66 target. Round two cut cardio to about 20 XP a point so a
walk stopped beating a leg day per skill. Each was argued from its own
section and both were right there; together, sitting still paid 1.7× hard
intervals per minute — resolved by raising cardio to 50, not by lowering
prayer. And a third: the round-one time-to-level table modelled a specialist
and presented it as the arc, understating the timeline fivefold.

**Why it matters.** A calibration table must say whose training it models.

**What to do.** A rate is only ever set relative to the other rates, so a
calibration change must be checked against the per-minute table of every
source before it is decided, not after.

### Retained tab views and UI test snapshots
*2026-09-08*

**What happened.** Moving Settings into the retained tab host made its old
`waitForNonExistence` assertion fail after Cancel and Done. Simulator captures
showed the journey correctly; XCUITest still found the hidden UIKit form at a
zero-sized frame. A separate Map failure came from a parent accessibility
identifier overwriting the chart and location readout identifiers.

**What to do.** Give a screen with named accessibility children an explicit
`.accessibilityElement(children: .contain)` boundary. For retained trees, prove
that the active overlay retracts and its old controls are not hittable, instead
of assuming their objects are destroyed. Check the actual screen and hierarchy
before changing working navigation code to satisfy a stale lifetime assertion.

### Prove the visible destination and tap short-lived controls promptly
*2026-09-09*

**What happened.** W2's real QA acceptance found retained Settings after Done
and an outcome action reported as hittable below the viewport. The first
`waitForExistence` poll also missed Skip's under-two-second reveal window.
An explicit Stats overlay assertion then caught a real routing bug: the stored
View levels action toggled an already-open Stats panel closed, while its
retained screen still existed.

**Why it matters.** A retained accessibility object can conceal a closed panel.

**What to do.** Assert the concrete overlay and screen hittability together.
Scroll the owning Settings form or outcome detail, and check that the action's
centre lies inside the app frame. Tap transient Skip using an immediate
existence check before taking captures. Keep the already-open Stats regression
in the real QA test; existence alone would have passed the broken navigation.

### A touch by place needs that place on the screen
*2026-12-25*

**What happened.** Four screen tests failed after the release of 25 December 2026, and the app was
right each time.

- One touched the screen where a lamp's card was. The item collection had grown two days before, the
  card now lay below the bottom edge, and the touch reached nothing.
- One wanted a setup code to leave the whole page before it took a picture. The list ends below the
  page's title, so the code was already hidden, yet still inside the page.
- The fight test tapped a row that had just come into view at the foot of the page. The pill floats
  there, so it pressed the pill, and that opened the page afresh. The fade warning's test did the
  same with the switch that pauses decay, although `isHittable` said yes, and landed in the Inventory.
- The fade warning's test tapped the Skills tab under a page that covers the app: a single waiting
  result opens by itself when the app starts. XCTest wrote "Computed hit point {-1, -1}" in its log,
  touched nothing, and carried on.

**What to do.** Before touching something by its place, scroll it into view, and check that its frame
lies inside the window and clear of the pill (`phone.resources.island`) and of a keyboard, with a
message that says why. Leave the loop at the first yes: `for … where` asks again in every round that
is left, about a second each time, and that had doubled the time of three tests.

Close what covers the tabs before using them: a banner (`phone.outcome.banner.dismiss`), a result
(`phone.outcome.detail`) or a finished diary task (`phone.diary.celebration.close`). To prove that
something is out of a picture, compare it with the list that hides it, not with the page around it.

### After connecting with Return, start the app again
*2026-12-25*

**What happened.** Screen tests that connect by typing a setup code and Return sometimes took over
ten minutes. XCTest waited a minute at every step for an animation to end (iOS 27.2), although the
page stood still and the app was asleep. With a read-only code, where the page stays open, the wait
came every time. With a full code, which moves on to Home, it came in two of three runs of the tests
with a real workout, on a busy and on a quiet Mac, and lasted for the rest of the run.

**What to do.** When a test turns slow, look in its log for "App animations complete notification not
received". Use the page's own Connect button, or start the app again once it has connected, with
`--ironroad-home-first`: a new start does not take the wait along. Home opens without a connection
too, so ask as well that the pill offers none (`phone.resources.connect`), in a build without bundled
keys, which would connect by itself. Send a workout only after that start: one that arrives meanwhile
opens its result by itself, over the tabs. Do not start the app again with `--ironroad-demo-skills`:
it then opens on Skills, and a touch on that tab closes it.

### A screen test's clean-up must not be `async`
*2026-12-25*

**What happened.** The fade warning's test failed, and then stood still until it was stopped by hand.
A failure that ends a test runs the clean-up at once, on the main thread, inside the failed test. The
clean-up was `async` and its class is `@MainActor`, so it waited for the very thread that it was
holding up.

**What to do.** Write `override func tearDownWithError() throws` in a screen test, never
`tearDown() async`. It may close the app and take pictures as usual.

### Apple's own part of a screen changes with the system
*2026-12-25*

**What happened.** The Watch's notification test said that no notification had come. It was on the
screen, with the right picture and words. The test waited for Apple's Dismiss row at its foot, which
watchOS 26 had; watchOS 27 has a Close button and a second one there.

**What to do.** After a new system, read a failed test's own picture and its list of elements before
its message. Find Apple's parts by what they are for, and keep the old form as long as a simulator
with that system may still run the test.

### Read a drawn page once, and wait for the words you need
*2026-12-25*

**What happened.** Many tests inside the iPhone app draw a page and read its words back from the
picture. Each page was read at two sizes, with the small print taken from the larger one, because
one size had misread it in October. That was more than half of these tests' time, and they stand in
front of every release. Measured on 87 of their pages, the three sizes tried lose between one word in
35 and one in 70, and each loses different ones. The two readings together missed 45 of 1,664 words; a single one at
one and a half times the size missed 33.

**What to do.** Use `renderedText(test:name:until:)` and name in `until` every word that the test
looks for. It reads the page once, and again at another size only while one of them is missing.
`renderedPage` also gives the picture and the place of each line, so no page needs a second reading
for those. "80kg" for "80 kg" is a misreading: wait for the right words, never loosen the check. A
check that something is *absent* gets no second chance, because a word that is lost passes for one
that is not there. Draw the words once on purpose, and see that the test fails.

### A full Linux test run needs the source fixtures
*2026-09-09*

**What happened.** W1's isolated Linux export included the manifest, sources,
tests and scripts, but omitted `tools/qa/fixtures`. All migration and outcome tests
passed; the full run still failed because `DisplayCopyPolicyTests` reads
`tools/qa/fixtures/exercise-templates.json` relative to its source file. Adding the
tracked fixtures made all 1,838 tests pass on Swift 6.2.4/Jammy and SQLite 3.37.2.

**What to do.** Include `tools/qa/fixtures` in a source export. When running the full
suite in the production Docker build stage, mount both `scripts` and
`tools/qa/fixtures` read-only under `/build`; the Dockerfile copies neither directory.
Retain the real fixture assertion and rerun the complete gate after correcting
the test context.

**15 September update.** The full 2,279-test suite also needs `tools/qa/calibration`
and `app/sources/Fixtures` (including notification payloads). The real calibration CLI
requires a Git revision, so include a committed snapshot of the exported inputs
and `.gitignore`; the latter keeps build/dependency directories out of the brand
scan. Keep this test-only context outside the unchanged production Dockerfile.
Verify the container's tracked input bytes against that snapshot before running
the full gate; don't skip the CLI's provenance check.

**23 September update.** The manual Linux CI job still tested in the build
stage, so 44 tests failed there for want of a file. The Dockerfile now has a
`test` stage, built from `build` after the release compile, that copies
`app/sources/Fixtures/Notifications`, `design/assets/world`, `tools/qa/calibration`, `tools/qa/fixtures`
and `tools/qa/push` and commits a Git snapshot of what it holds for the calibration
CLI. The job builds and tests in that stage, and the production stage is
unchanged. On any Docker host, `docker build --target test -t ironroad-test .`
then `docker run --rm ironroad-test swift test` is the CI job's Linux run, with
nothing to mount. A test that reads another folder needs a `COPY` line in that
stage.

### Keep database snapshots real across Swift concurrency boundaries
*2026-09-09*

**What happened.** The pinned Swift 6.2 Linux compiler inferred `Void` for test
read closures returning non-Sendable `GRDB.Row` values across async boundaries.
Some later field reads failed compilation; several equality assertions instead
compared `Void` with `Void`, proving nothing about retained database state.

**What to do.** Copy each row's complete ordered column names and `DatabaseValue`
values inside the database closure into a checked Sendable snapshot. Preserve the
actual SQL and all row/field comparisons. Run the affected suites and the pinned
Linux build; a green macOS run alone did not expose this portability failure.

### Await test handshakes without blocking the task executor
*2026-09-09*

**What happened.** A cancellation regression held a real database write correctly
but blocked a Swift task on a semaphore while waiting for that writer to enter.
It passed alone and timed out during the full Linux suite. The failed timer could
hide the intended cancellation boundary behind task-executor starvation.

**What to do.** Await an asynchronous entry/completion signal from the test task.
Keep the deliberate blocking hold on the database writer where the test needs it,
cancel the child before releasing that hold during cleanup, and retain a bounded
outer test timeout. The repaired test passes under the same full-suite load.
