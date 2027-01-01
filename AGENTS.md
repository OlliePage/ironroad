# Ironroad, for every agent that works here

This is the only copy. Claude Code reads it through `.claude/CLAUDE.md`; other tools read it here.

> **Required for visual work (AD-075).** Follow `docs/art/field-guide.md` for
> avatars, equipment, icons and branding. Compare with the approved sources
> it names. Keep a picture for every active item on both phone and Watch.
> Read `docs/art/inventory-review.md` and rebuild both registers and the
> gallery after an inventory change. Check the silhouette at Watch and bag
> sizes. Use `docs/art/wardrobe.md` to check every supported posture for
> wearable motion art. For new items and changed fittings, follow
> `docs/art/item-intake.md` and keep the item or shared fitting review with the PR.
> Preserve earlier studies as history only.

> **Current visual authority (2026-09-08):** `docs/art/visual-standard.md`
> and `design/style/approved-visuals.json` record the approved character/fight
> look and Closer map framing. `docs/product/2026-09-08-intent-only-combat.md`
> makes intent-only binding. These supersede conflicting presentation guidance
> below, not mesh/generator schemas or combat balance. Read them before visual
> work; run `python3 tools/art/validate_art.py` before handing it off.
> **Fight reference cleanup (2026-09-24):** use only `design/style/fight.png`
> and manifest-approved sources: traveller bottom-left, opponent further away
> towards the upper-right. Superseded and rejected scenes are retired; do not
> restore them from old branches or use runtime proof captures as design targets.

> **No accessibility work in Ironroad (Ollie, 4 Oct 2026).** Players who need
> accessibility get a separate app built natively around VoiceOver, so Ironroad
> carries none. That means no VoiceOver labels, values, hints, grouping,
> actions, traits or focus; no layouts that change with larger text (Dynamic
> Type); and no Reduce Motion or Reduce Transparency variants. Keep
> `.accessibilityIdentifier`: UI tests use it and VoiceOver never reads it.
> Existing accessibility code is being moved into `docs/migrate-accessibility/` for
> the other app. Never add new accessibility work, never restore what was
> removed, and remove any you find on a branch you own. A scan test enforces
> this once the removal lands.

Read `docs/handover.md` first: how to work, what is settled, what is open. This file adds
the one rule that binds all of it together.

## The top folder

Ollie, 29 December 2026, once the repository was public: "I'm embarrassed to show anyone this." And after the
folders were sorted: "the parent directory is not 5 folders". So the top folder holds five folders and three files,
`README.md`, `LICENSE.md` and this one, beside `.github`, `.claude` and `.gitignore`, which GitHub, Claude and Git look
for there. **Never add anything to it, whatever a tool expects**: tell the tool where its file is. Notes, plans, records
and hand-overs go under `docs/`, in lower case with hyphens, and with the date in front if they belong to a day.
Everything else is in one of five lower-case folders, and there is never a sixth:

- `app`: the iPhone, iPad and Watch apps (`app/sources`) and their tests, screen tests included (`app/tests`).
- `game`: the rules and the server (`game/sources`), their tests (`game/tests`) and the content (`game/content`).
- `design`: approved art and reviews, with the finished files that the apps and server read in `design/assets`.
- `docs`: guides, decisions, plans and the roadmap.
- `tools`: `tools/scripts` and `tools/Makefile` (build, test, release), `tools/qa` (practice data) and the generators.

Notes from before that day use the old names. `Apps` is `app/sources`, `AppsTests` is `app/tests`, `Sources`,
`Tests` and `content` are in `game`, `assets` is in `design`, and `scripts` and `qa` are in `tools`.

Run everything from the top folder, and name the file that moved out of it:

- Swift: `swift test --package-path game`. Its build goes to `game/.build`.
- Xcode: `xcodebuild -project app/Ironroad.xcodeproj`. `app/project.yml` names its paths from `app`.
- Fly: `fly deploy --config game/deploy/fly.toml`. Without `--config`, Fly uses the settings that are live now.
- Docker: `docker build --file game/deploy/Dockerfile .`
- Make: `make -C tools update`.

`game/sources/IronroadAppOrchestration` is a link to `app/sources/Shared/Orchestration`, because a Swift package may not
name a folder outside its own. Edit the files in `app`.

## Workspace layout

`~/Developer` is reserved for existing project roots. Keep Ironroad's commands
and helper files inside its repository; do not create sibling checkouts or
updater shortcuts directly under `~/Developer`.

**Storage decision, 2026-09-15:** all new relocatable storage belongs on
`/Volumes/2TB_SSD_Storage/MacOffload`. This includes the primary Ironroad
checkout (target `Development/Projects/ironroad`) and every existing worktree,
not only new work. Active callers require a coordinated migration with content
verification, Git repair and rollback; temporary holds must name the owner and
next action. Old-path compatibility links may point to the external files.
New agent worktrees go under
`Development/Worktrees/ironroad/<topic>`; builds, dependencies, downloads,
recordings and disposable outputs use external scratch/cache/download paths
from the global storage policy. This replaces the earlier instruction to
create worktrees in the internal `.claude/worktrees/` directory. Existing
active worktrees stay in place until a verified Git worktree migration.

**Laptop exception, 2026-09-15:** Ollie confirmed that the external-SSD
requirement above applies to his other machine. On his laptop, continue using
local storage inside this existing repository and its worktrees; no SSD is
required. Keep explicit build/cache paths and check available space. Set
`IRONROAD_ROADMAP_SCRATCH_ROOT` to an absolute local task directory for roadmap
commands on the laptop. The SSD machine retains its original checks and no
silent internal fallback.

Before writes, verify mount UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`,
writability, free space and each tool's actual output/cache paths. Never fall
back internally when the SSD is unavailable. Configure Swift scratch and
Xcode build/dependency/download paths explicitly; an external worktree alone
does not relocate them. Report any unavoidable OS-managed internal storage
with its path, size and reason before a bulky install. Keep the 4 TB drive for
backups. No machine-wide temporary-directory changes or unsupported relocation
of macOS-managed data.

## The roadmap contract

Every piece of work in this repository moves one node on the tech tree
(`docs/roadmap/tech-tree.json`; the page is the URL in that file's `meta.pagesUrl`). The
full contract is §4 of `docs/roadmap/production-schematic.md`. In practice:

1. **Claim before you build.** `python3 tools/roadmap/claim.py <node-id> "what you are doing"`
   marks the node `active` with your branch. Find one with `claim.py --list ready` (or
   `--list <area code>`); if none fits, add one with `claim.py --new <id> --area <area> --title
   "..." --size M --depends a,b --summary "..." "what you are doing"`.
2. **Move it when the evidence moves.** `python3 tools/roadmap/claim.py <node-id> --release
   branch|merged|done|dark --evidence <path>`. `branch` when the tests pass on your branch.
   After the merge: `merged` for work players get with the next release, `done` for work no
   player ever receives (a test, tool, plan, record or art source), `dark` with
   `--switched-off-by "<what keeps it from players>"` for work that ships but is hidden.
   `live` means players can use it today; the release step below sets it. Never before.
2a. **Tear down before merged/live.** Build in
    `MacOffload/Development/Scratch/ironroad/<node-id>/` and, when a worktree is needed,
    `MacOffload/Development/Worktrees/ironroad/<node-id>`. Once the work is merged, run
    `python3 tools/roadmap/claim.py <node-id> --teardown` from another checkout to clear that
    build output and remove the worktree; `--release merged|live` refuses otherwise, naming what
    is left. In the worktree only a top-level `.build`/`DerivedData` that `git check-ignore`
    confirms is actually ignored is ever touched, never `build`/`cache` there, since a worktree
    can hold real tracked source by those names; the worktree itself is only removed when it has
    no uncommitted, untracked or non-regenerable ignored files (a stray `.env`, `tools/qa/data/`,
    `Secrets/`, a nested worktree, ...) and is merged. `--keep-resources "<reason>"` bypasses the
    gate only for a recorded reason on a merged/live release — an empty reason, or one on any
    other status, is refused. The nightly sweep is report-only: `sweep --dry-run` inventories old Scratch
    output and holds every candidate. Destructive sweeping is disabled until an existing
    owner/acceptance/hold/retention proof contract is integrated; age alone is insufficient.
    Worktree removal requires trusted process checks, a canonical path, and only top-level
    ignored `.build/` or `DerivedData/` directories; other ignored paths keep the worktree.
    Before deleting any worktree build output, the same preflight holds active/unverified,
    dirty, locked, unmerged, nested or otherwise protected worktrees and their node Scratch.
    **On the Mac's own disk,** where apps that run on simulators must be compiled, the name says
    whose they are: compile into `~/Library/Caches/ironroad-<node-id>` and call each simulator you
    make `<node-id> iPhone`, `<node-id> Watch` and so on, with the whole node id. The same teardown
    clears both, and `--release merged|live|done|dark` refuses while either remains. Save test results
    (`-resultBundlePath`) in the node's Scratch folder: teardown keeps anything in the build folder that
    Xcode or SwiftPM did not make. It keeps a running simulator too, so shut yours down first.
3. **Commit the graph with the work, and only the graph.** The claim and release commands also
   build `docs/roadmap/index.html` and `tech-tree.html` in your checkout. Git ignores both, because
   kept copies clashed on every join; a push that puts them back is refused. Never hand-edit them.
4. **Republish the live preview after every claim or release.** The page Ollie watches during a
   session is the Claude artifact at `meta.artifactUrl` in the graph, not GitHub Pages (which
   only follows master). After each `claim.py` write, publish `docs/roadmap/tech-tree.html` to
   that URL with the Artifact tool (`url` set to `meta.artifactUrl`), so the preview shows the
   branch's state while the work is in flight. No script can do this; the session must. A fresh
   checkout has no pages, and joining master leaves yours behind: to publish without a claim or
   release, run `python3 tools/roadmap/build_tech_tree.py` first.
5. **Roadmap-only changes go straight to master; they never wait for a pull request.** The
   status page must not lag the truth, so after committing a claim or release on the branch,
   run `tools/roadmap/push_roadmap_to_master.sh "<what moved>"`: it commits the graph
   on top of `origin/master`, pushes that one commit to master, then builds and publishes the
   page mirror (Ollie, 2026-09-06). Code and docs still travel by pull request; only
   `docs/roadmap/tech-tree.json` takes this road.

Install the Git-native gate with `python3 tools/roadmap/git_hooks.py install`.
If a global dispatcher is already configured, inspect that it delegates to the
repository's hooks, then use `install --delegated`; never overwrite user hooks
or global Git configuration. It checks outgoing commits and publishes after a
confirmed push to `origin/master`. Failures log in the common Git directory's
`roadmap/publish.log`; retry with `bash tools/roadmap/publish_pages.sh`.
Other clones and GitHub-web merges need their own installation/publish path.
Automatic paid Actions remains off. See the 2026-09-08 full-game audit.

The rule is enforced, not just written. Hooks in `.claude/settings.json` refuse an edit to a
work file while no node is claimed on the branch, refuse `git push` or `gh pr create` when work
changed but the graph did not or the graph is malformed, refuse `gh pr merge` while a claim is
still unreleased, and refuse to end a turn that left unclaimed changes behind.
`.github/workflows/roadmap.yml` holds the same checks for a manual run only: hosted GitHub Actions
is off by decision, because this is a hobby project on a private repo and Actions minutes cost
money; the hooks and `./tools/scripts/test.sh` are the gates, and they are free. If you must work
around the guard for one session, `export IRONROAD_ROADMAP_GUARD=off` and say why in the PR.

Everything under `docs/roadmap/`, `tools/roadmap/`, `.claude/`, `.github/`, and this
file is exempt, so tending the roadmap itself never needs a claim.

## Ship features enabled

Ollie, 31 December 2026. When a player feature is merged and deployed, it must
be on in production so Ollie can play-test it and give feedback. Check the
release app and server defaults together. Keep player choices, consent and
eligibility checks. Record how to find the feature in the release handover.
This standing instruction does not itself authorise a merge or deployment.

## Releases take 20 minutes at most

Ollie, 23 December 2026: "That needs reducing to no more than 20 minutes". From
the go-ahead to the phone, a release follows "A release in 20 minutes" in
`docs/operations/production-runbook.md`. Never put the full set of screen tests,
screenshots, slow Python suites or evidence pages in front of a release: they run
on the branch or afterwards. The rehearsal on a copy of the live data, the way
back and the live checks always stay.

## Tests: one short check, then release

Ollie, 28 December 2026: "We should not be waiting 6 hours to wait on tests." and,
asked whether to delete the old screen tests and the rule against it: "yes".

- While building, run only the tests for what changed. Before a release, one build and
  one short check, about 15 minutes, that uses the changed thing as a player would.
- Builds, tests and waiting stay under 30 minutes a day on a branch. Nobody runs a
  passed test again because of a join or a small edit elsewhere.
- Every screen test together runs at most once a day, in the background. No work waits
  for it; what it finds goes in the next release.
- A new screen test is a journey through several screens, or it joins one. Sizes, words
  and rare states belong in the fast tests; photographs are not tests.
- Delete a test that restates the code, repeats another, or costs more time than the
  fault it would find. Judge each one; never prune to a number. What protects Ollie's
  history (scoring, saving, migrations, two players kept apart) stays.

## One version number

Ollie, 29 December 2026: one number everywhere, and "just 60". The version is the release number that
Fly gives the server. TestFlight, Settings and What's new all show it.

- **Say "version 60" to Ollie and in every note.** Never "Server v60", "0.60" or "app 0.2.0". Give the
  build number only when somebody needs to find that exact build.
- **Set it in one place:** the `"label"` of the day's entry in `app/sources/Shared/releases.json`, as
  `"Version 60"`. Take the number from `fly releases -a ironroad`: the newest one, plus one. Fly also uses
  a number up on a settings change or a failed deploy, so numbers can be skipped.
- **Never type an app version.** `tools/scripts/release_version.py` takes it from that label. When TestFlight
  already has 60, an app sent with the same server is 60.1, then 60.2. It never goes down, so there is no 1.0.
- Release pages, notes and roadmap cards from before this rule keep the words they had.

## Release log (What's new)

`app/sources/Shared/releases.json` is what players read in Settings → What's new on iPhone and
Watch. **Every PR that changes something a player can see or feel adds one line to it in
the same PR:** add it to the entry dated today (London date), creating that entry at the
top if it does not exist yet; newest first. One plain-English sentence, UK English, 100
characters or fewer, saying what the player will notice — not the implementation. No PR
numbers, node ids or jargon. Skip chores, refactors, tests, docs, CI, tooling, roadmap
moves, and anything still behind an off flag (the PR that turns the flag on adds the
line). Never rewrite a past entry except to fix a mistake in it.

**After release** (the receipt step), move what it carried to live, so the public page is true:
`python3 tools/roadmap/shipped.py --app-commit <sha> --server-commit <sha> --label "Version N, TestFlight build N"`.
Give the commit each half runs now, even if only one was released. Look at `--dry-run` first:
name anything still hidden with `--switched-off ID "why"`, and anything players have that it
leaves out with `--also ID`.

**At release** (the receipt step, before `make -C tools update`): compare the PRs merged since the
previous release receipt against `releases.json` and add any lines that are missing. When
the release includes a Fly deploy, set that day's entry's `"label"` to `"Version N"` before the apps are built.

`./tools/scripts/test.sh` validates the file's shape and content (version, non-empty, dates
unique and newest-first, notes short and PR/node-reference-free). `make -C tools update` warns,
without failing, when app commits have landed since `releases.json` was last touched.
