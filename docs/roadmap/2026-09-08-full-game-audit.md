# Full-game roadmap audit and push safeguards

2026-09-08 · `qa-full-game-roadmap` · branch `codex/v-rising-art-concepts`.

## Verdict

The eleven work areas and nine release gates are a good structure. They cover
the specified game, including the later decision to let a friend install it.
Keep that structure and the existing private/TestFlight scope; this audit does
not add an App Store launch, paid CI, multiplayer combat or new game mechanics.

The gap was chiefly **integration and evidence**, not a missing feature lane.
Individual engines and screens can be merged while the full game is still
unplayable or visually unfinished. The existing weighted completion percentage
is a planning aid, not a fraction of a releasable game or a launch forecast.
Adding honest unbuilt work lowers that percentage; it does not undo delivered work.

Review covered the whole graph, production schematic, root handover/spec,
pitch coverage appendix, grill decisions, privacy audit, visual/mesh/world
contracts, existing fight presentation/engine, roadmap builder/claim/publish
scripts, Claude hooks and manual workflow. Existing live deployment/device
claims were **not** re-proved by this document review.

## Changes to full-game coverage

| Gap | Deliverable now attached to release |
|---|---|
| Approved visuals had no canonical reference files; older handovers still said “not chosen” | `ch-visual-standard`, pinned references and validator; `ch-style-anchor` becomes branch evidence, not a finished character. |
| Rig correctness did not prove growth + skinning on a phone | `ch-runtime-proof`, before full RealityKit integration. Preserve schema 1.0.0. |
| MP economy existed without clear spendable route stops or recovery behaviour | `wd-movement-markers`: actual leg prices, affordable/pending states, exactly-once accepted movement. |
| New intent-only decision contradicted exact-damage telegraphs | Update `fi-telegraph`; add `fi-bestiary-max-hit` and `fi-stage-motion`. Max Hit is real damage including crits, not a scaling stat. |
| “Live world” did not explicitly close asset lifecycle or sustained performance | `wd-scene-motion` and `qa-live-render-budget`: streamed scenes, occlusion, thermal/memory/frame-pacing evidence. |
| Earlier fight E2E did not prove the new full reward loop | `qa-workout-to-world`: real workout → MP → travel → fight → loot → equip → visible avatar change, plus death/pile/Flee. |
| Component idempotency was not interrupted-session acceptance | `qa-session-recovery`: timeouts after commit, retries, offline/background kill and reinstall; no duplicate rewards/spends or rerolls. |
| Five-year scoring and a changed MP economy need one balance pass | `qa-economy-balance`: versioned full-career simulations and actual playtests; unresolved tuning stays visible. |
| A catalogue is not a complete, redistributable set of game assets | `qa-content-complete`: inventory, missing/placeholder detection, provenance and rights for all shipped content, including font/audio. |
| Known workout-history owner defaults were outside the notification fix | `pl-workout-history-scoping`, then `qa-two-user-isolation` across every user-owned system. |
| Personal-device credentials/setup are not friend onboarding | `pl-friend-build`: fresh signed install without owner keys; own Hevy, permission denial/revocation, Watch pairing and upgrade. |
| “All components done” did not require one version-pinned release rehearsal | `qa-release-rehearsal`: full evidence bundle, migrations, upgrade, restore, alerts and operator-approved rollback. |

Fourteen new deliverables supplement the audit node itself. Existing nodes
were reused where possible: animation, garments, accessibility, compendium,
content production, accounts, privacy, backups and alerting were already there.
The living-world gate no longer depends on retired reforging. The production
gate now includes existing dev-route hardening: an exposed development surface
needs its security work closed, even if it is not a player-facing feature.

The builder checks release reachability. Product work must lead to
`go-prod-ready` or carry an explicit `releaseExemption`; new full-game QA
deliverables carry `releaseRequired: true` and cannot silently become orphaned.
Optional developer conveniences and completed historical iterations are named
exemptions, not falsely labelled production blockers. Process-only QA history
may remain outside the release path.

## What remains a real decision or proof

Keep the schematic's open tuning list: flexibility rate, terrain prices,
drop-quality cap, cardio/lifting tolerance and the other named assumptions.
Do not convert them into guessed implementations. World prop routing is still
`wd-props-2d`; approving Closer map framing does not approve every asset class.
The canonical mesh/body freeze, live runtime, full creature set and sustained
device proof are all outstanding. APNs setup and the authorised deploy window
remain operator actions. No status was promoted to merged/live merely because
we agreed on a picture or pushed a commit.

## Push and publication audit

1. **Claude hooks were not Git hooks.** Shell/GUI pushes outside Claude had no
   repository gate. `git_hooks.py` now validates each outgoing branch snapshot:
   graph schema, fresh generated pages and a graph change with work in that
   push. It does not inspect a dirty HEAD instead of the object being pushed.
2. **Whole-graph copying could lose parallel work.** The roadmap-only publisher
   now three-way merges nodes by id/field against the last successfully
   published branch snapshot (the merge base on first publication) and current
   master, rebuilds pages, and rejects conflicting edits. A source-commit
   receipt makes repeated claim/release publication safe. It never
   silently replaces a newer remote node with a stale local copy.
3. **Failed fetch could publish stale/unmerged content.** Pages publication now
   requires a successful fetch, pins an immutable source commit, reads the
   destination from that commit, and fails if master advances during rendering.
   The mirror includes `source.json` with the source SHA for freshness checks.
4. **A pre-push callback is not a successful push.** The Git-native hook starts
   a bounded local worker for `origin/master` only. It checks that the remote
   contains the pushed commit (or a descendant) before publishing latest master.
   Rejected/dry-run pushes time out without publication. Workers serialize;
   a failed publication is logged with the explicit retry command.

Git documents a local `pre-push` hook and server-side `post-receive`, but no
local `post-push`; that is why remote confirmation is necessary here.
[Official Git hook reference](https://git-scm.com/docs/githooks#_pre_push).

## Install, operate and recover

```sh
python3 tools/roadmap/git_hooks.py install
# Only if an existing dispatcher has been inspected and delegates to .git/hooks:
python3 tools/roadmap/git_hooks.py install --delegated
python3 tools/roadmap/build_tech_tree.py --check
python3 -m unittest discover -s tools/roadmap/tests -v
bash tools/roadmap/publish_pages.sh  # retry or publish a remotely merged PR
```

Installation preserves existing user hooks and never changes global Git config.
On Ollie's Mac, the existing global dispatcher delegates to the common
repository's `hooks/pre-push`; installation uses that seam. The installed hook
is a symlink to this worktree's checked-in script. When retiring/moving this
worktree after merge, replace that **owned** symlink with the master script and
rerun install; do not delete or overwrite somebody else's hook.

The worker writes `.git/roadmap/publish.log` in the common Git directory; it
stops waiting after approximately 45 seconds plus a bounded network call. If
a slow push succeeds after that, retry publication. Check the public mirror's
`source.json` against `git ls-remote origin refs/heads/master`; Pages deployment
may take longer than the mirror push. A public page is not private merely
because its URL is obscure; publish roadmap data only, never secrets.

**Limits:** local hooks require installation in each clone and can be bypassed
with `--no-verify` or the documented session override. GitHub-web merges, pushes
from another machine, URL-form pushes instead of named `origin`, a sleeping
Mac, missing credentials or failed network need an explicit publish/retry.
Existing Claude merge publishing remains a convenience. Universal unattended
publication would require an authorised server-side service/workflow; paid
automatic GitHub Actions remains off. Hooks rebuild/check/publish evidence;
they do not guess feature completion from commit messages.

Only the graph and its two generated pages publish directly to master. Code,
contracts, anchors and this report remain branch work until merged normally.
The Claude Artifact preview requires an Artifact-capable session separately;
that tool is unavailable here, so only the GitHub Pages mirror can be refreshed
by this session. Do not claim the artifact was updated.

## Verification recorded on this branch

- `uv run --no-project --with-requirements tools/character/requirements.txt python -m pytest tools/art/tests tools/roadmap/tests -q`: **43 passed**, including the headless Blender rig fixture and disposable-repository push/publication tests.
- `python3 tools/art/validate_art.py`: all rows pass, including approved-reference hashes and current contract pointers.
- `python3 tools/roadmap/build_tech_tree.py --check`: valid graph and fresh generated pages.
- `git diff --check`, shell syntax checks and byte-for-byte `AGENTS.md`/`CLAUDE.md` comparison pass.
- Git-native hook installed through the existing dispatcher; global config and other hooks preserved.

No Swift/runtime behaviour changed. This is not a new on-device game acceptance
run, a production deploy, a merged PR or proof of the future motion renderer.
