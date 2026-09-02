# Ironroad rename — outstanding steps

**Date opened:** 2026-09-02
**Status:** Open. The repository contents were renamed in `db8ea55`; everything
below is what that commit deliberately did not touch.

The code rename is complete and verified — 479 tests across 68 suites, and both
the iOS and watchOS simulator compile gates. What remains is everything outside
the working tree: the GitHub repository, the local directory, the deployed Fly
application, and one in-flight branch.

Work the sections in order. Sections 1 and 2 gate everything after them.

---

## 1. Resolve the in-flight shell branch first

**Blocking.** At the time of writing, a linked worktree exists at
`/Users/ollie/Developer/fitscape-world-map-shell` on branch
`codex/world-map-shell-20260902`, executing
`docs/superpowers/plans/2026-09-02-world-map-shell.md`. Its first commit,
`6c8c6be`, branched from `master` **before** the Ironroad rename.

Two consequences, both of which get worse the longer this waits:

- That branch still uses `FitnessXP*` module names, `FitnessXPStyle`, and
  `FitnessXP.xcodeproj`. It will not merge cleanly.
- `Apps/iOS/PhoneRootScreen.swift` is modified on both sides. The rename changed
  `FitnessXPStyle` to `IronroadStyle` throughout it; the shell branch replaced
  its private `PhoneDestination` enum with `ShellDestination`. Conflicts in that
  file are certain and are resolvable by hand, but only by someone who knows
  both changes were intentional.

Do one of these before continuing:

- **Let it finish, then rebase.** `git rebase master` on that branch, resolving
  `PhoneRootScreen.swift` by keeping the shell branch's structural change and
  the rename's identifier change. Re-run `swift test` and both compile gates
  afterwards; the plan's task list is the acceptance trail.
- **Stop it and restart from `master`.** Cheaper if the agent is only a task or
  two in. Task 1 is roughly twenty minutes of work.

Do not rename the local directory (section 4) while that worktree exists.
Moving the main checkout breaks every linked worktree's administrative path.

---

## 2. Rename the GitHub repository — DONE 2026-09-02

`OlliePage/fitscape` is now `OlliePage/ironroad`, still private.

Note for anyone repeating this: the `gh` CLI on this machine defaults to a
different account because a `GH_TOKEN` environment variable overrides the
keyring. `OlliePage` is present in the keyring and has `ADMIN` on the
repository, so prefix `gh` commands with `env -u GH_TOKEN` to use it.

GitHub keeps a permanent redirect from the old name, so any clone or link that
still says `fitscape` keeps working. That redirect is a safety net rather than
a reason to leave a stale remote — it breaks the moment a new repository called
`fitscape` is created under the same account.

---

## 3. Point the local remote at the new name — DONE 2026-09-02

`origin` is `git@github.com:OlliePage/ironroad.git` and fetches cleanly.

---

## 4. Rename the local directory

`/Users/ollie/Developer/fitscape` becomes `/Users/ollie/Developer/ironroad`.

**Run this yourself rather than through an agent.** Moving the directory pulls
the working directory out from under any process running inside it, including a
Claude Code session. Prefix it with `!` in the Claude Code prompt, or run it in
a terminal that is not sitting in the repository.

Prerequisites: section 1 is resolved, the working tree is clean, and Xcode is
closed.

```sh
cd ~/Developer
mv fitscape ironroad
cd ironroad
git status
git worktree repair
git worktree list
```

`git worktree repair` is not optional if any linked worktree still exists. Git
stores absolute paths in `.git/worktrees/<name>/gitdir`, so a move leaves every
linked worktree pointing at a directory that is gone. Run it, then confirm
`git worktree list` shows the new paths.

Then re-derive the Xcode project and confirm nothing depended on the old path:

```sh
xcodegen generate
swift test
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
    -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Two side effects worth expecting rather than discovering:

- **Claude Code's project directory changes.** Sessions are keyed on the
  absolute path, so `~/.claude/projects/-Users-ollie-Developer-fitscape/` becomes
  `-Users-ollie-Developer-ironroad/`. Earlier transcripts and any memory files
  stay under the old directory. Move them across if you want the history to
  follow, or leave them; nothing breaks either way.
- **Xcode's recent projects and any saved schemes point at the old path.**
  Reopen from the new location.

---

## 5. Migrate the Fly deployment

**This is the step with data at stake**, and it has its own procedure:
`docs/operations/production-runbook.md`, section 0.

The short version of why it cannot be a `fly deploy`: Fly cannot rename an
application, so this is a new app, a new volume, and a copied database. The
repository already says `app = "ironroad"` and `DATABASE_PATH=/data/ironroad.sqlite`
while production is still `fitness-xp` serving `/data/fitnessxp.sqlite`.
Deploying without migrating starts against a database that does not exist, runs
every migration from scratch, and serves level 1 in every skill — without
failing loudly.

Do not start it immediately before or after training. Hevy deliveries during
the cutover are the most likely thing to be lost.

The bundle identifier also changed to `uk.co.ollie.ironroad`, so iOS installs
Ironroad as a new application. The Keychain record holding the server origin
and both API keys is gone, along with the on-device Energy ledger and its
HealthKit anchor. Server-held XP, levels, workouts and equipment are unaffected.
Sections 10 and 11 of the runbook procedure cover re-pairing the phone and the
Watch.

Delete section 0 of the runbook once this is done and verified.

---

## 6. Clean up stale build artefacts

Cosmetic, and safe to leave. Xcode keeps derived data keyed on the old project
name, which will otherwise sit there indefinitely:

```sh
rm -rf ~/Library/Developer/Xcode/DerivedData/FitnessXP-*
```

There is no `FitnessXP.xcodeproj` left in the repository; it was removed and
regenerated as `Ironroad.xcodeproj` in `db8ea55`.

---

## 7. Verify the whole thing

From the renamed directory, with the renamed remote, after the Fly migration:

```sh
git remote -v                      # OlliePage/ironroad
git worktree list                  # every path under ~/Developer/ironroad
swift test                         # 479+ tests, 68+ suites
./scripts/rehearse-sqlite-migrations.sh
xcodegen generate
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
    -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
    -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build

curl -H "Authorization: $READ_API_KEY" https://ironroad.fly.dev/skills
```

The final check is the one that matters: those skill levels must match what
`fitness-xp.fly.dev` was serving before the cutover. If they do not, the old app
is still running and is still the source of truth.

Then delete this document and section 0 of the runbook.

---

## Checklist

- [ ] 1. In-flight shell branch rebased onto the rename, or restarted
- [x] 2. GitHub repository renamed to `ironroad` — done 2026-09-02
- [x] 3. Local remote URL updated and pushed — done 2026-09-02
- [ ] 4. Local directory renamed, `git worktree repair` run, builds pass
- [ ] 5. Fly migration completed per runbook section 0, levels verified equal
- [ ] 6. Stale derived data removed
- [ ] 7. Full verification passed
- [ ] 8. This document and runbook section 0 deleted
