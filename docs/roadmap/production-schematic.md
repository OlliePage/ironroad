# Ironroad production schematic

**Date:** 2026-09-05, audited 2026-09-08 · **Status:** roadmap working contract ·
**Companion:** `docs/roadmap/tech-tree.json` (the graph), https://olliepage.github.io/p-b34bad6f3a43/
(the page, GitHub Pages on a public mirror repo built from the graph on `master`),
`tools/roadmap/build_tech_tree.py` (validates the graph and renders the page).

This document names the areas a production-ready Ironroad is made of, so that every
piece of work any session does can be filed under exactly one of them, and so that the
tech tree can show how the pieces build up to the one goal. It does not replace the
binding documents: `ironroad-app-spec.md` on mechanics, the product designs under
`docs/product/`, the two contracts, and `HANDOVER.md` on how to work. Where this
document and one of those disagree, that one wins and this one is corrected.

## 1. The goal

**Production-ready** means: one server on Fly running the current `master` with every
migration applied; signed builds on Ollie's own iPhone and Watch; a workout finished in
Hevy with the phone in a pocket moves levels and arrives as a push; and the game the
spec and the product designs describe exists on the phone end to end. It does not mean
the App Store. The README says so, and nothing here changes it.

The goal is reached through nine gates, in three tiers. Tier 1 is the operational core
and is close. Tier 2 is the whole game and is where most of the remaining work lives.

| Tier | Gate | Reads true when |
|---|---|---|
| 1 | **Production runs master** | The Fly server runs the current `master`; Energy, outcomes and push routes are live; alerting exists. |
| 1 | **Proven on Ollie's devices** | Signed iPhone and Watch builds; one real closed-app workout lands as a push on both. |
| 1 | **Master is the only truth** | Required work is merged; local Swift/Python/art/roadmap gates pass. Hosted Actions remains manual-only by decision. |
| 2 | **Every XP source live** | Lifting, cardio, flexibility, prayer and decay all move levels. |
| 2 | **The game loop on the phone** | Walk the road as your character, arrive at nodes, fight at a den, carry a bag, die and walk back. |
| 2 | **The collections** | Bag, collection log, pets, quests and diaries exist, with drops to fill them. |
| 2 | **Companion surfaces** | Onboarding, the Watch complication and the iPhone widget. |
| 2 | **The living world** | A region generated from the last ninety days of training: biomes, weather, light and music; the route map, forks and shortcuts; drawn props and creatures; bosses, the shop, the compendium and the equipment ladder; the character under two treatments; skillcapes, the halo and a pet on the road. Added 2026-09-06. |
| 3 | **A friend installs it** | An account, a Hevy key of their own, their grid on your phone and yours on theirs, ranked on total level; a privacy policy and a deletion path; TestFlight. Added 2026-09-06 (grill decision 26). |

## 2. The eleven areas

Each area has a mission, a fixed two-letter code, and a boundary. A node in the tech
tree belongs to the area whose gate it moves. When a piece of work seems to sit in two
areas, it is two nodes, or it is filed under the area that would be blocked without it.

| Code | Area | Mission | Boundary notes |
|---|---|---|---|
| IN | **Ingest & Scoring** | Hevy's webhook to append-only XP, and the read API over it. | Server only. Owns HevyKit, the XP engine, the ledger, idempotency, retries, the template cache, the read routes. |
| PR | **Progression** | The fifteen skills and everything that moves a level over months: the curve, decay, muscle memory, bonus events, HealthKit-sourced XP. | The formulas. Screens that show a level belong to SH. |
| EN | **Energy & Recovery** | The 0–100 Energy balance: workout cost, rest, sleep, and the XP finalisation tier. | Energy is recovery, not progression. The fight bar is Stamina and belongs to FI. |
| NT | **Outcomes & Notifications** | The immutable workout outcome and how it reaches a person: outbox, APNs, banner, inbox, Watch reveal. | Apple-side setup is here; the Fly deploy that carries it is PL. |
| IT | **Items, Bag & Collections** | Things you own and where they live: drops, equipment, the 28-slot bag, lamps, collection log, pets, quests, diaries. | The catalogue and worn slots are here even though the fight engine reads them. |
| WD | **World & Journey** | The world the character lives in: map shell, Move Points, nodes, regions, the generator, the composer, journey view, route map, the economy. | Coins and the shop are here (the merchant node). Death is FI. |
| CH | **Character & Art** | The character that grows with training: contract, pipeline, bake, app integration, and the art pipeline that makes it look like the game. | The art pipeline contract lives here until the world's props need it, then WD's props node consumes it. |
| FI | **Fights & Monsters** | Free recreation on rest days: engine, species, the hand, prayers, dens, wild encounters, death and the pile, fight screens, the compendium. | Never writes XP. Never reads today. |
| SH | **Shell & Companions** | The iPhone shell and its companions: navigation, skill grid and detail, workout log, settings, onboarding, Watch app, complication, widget. | Fight and world screens belong to FI and WD; the shell they sit in is here. |
| PL | **Platform & Operations** | Running it: Fly, secrets, migrations, backups, monitoring, physical-device proof, privacy, the multi-user seams. | Deploy windows and device signing are Ollie's; the nodes say so. |
| QA | **Quality & Tooling** | Knowing it works: the Swift suites, CI, the QA rig, the Python conformance suites, the art validator, the fleet's process, branch hygiene. | The QA rig is a tool; the mechanics it exercises belong to their own areas. |

The twelfth lane on the tree, **GO Production ready**, holds only the nine gates and the
goal node. Nothing is filed there.

## 3. Status vocabulary

A node carries exactly one status. The page colours by status but never by status
alone: every mark carries its glyph and word.

| Status | Means | Counts toward completion |
|---|---|---|
| `live` | In the released app or server, and players can use it today. `shipped.py` sets it after each release. It does not claim that anyone tried it by hand on a real device: a node whose test is a device check says so in its evidence. | 100 % |
| `dark` (Switched off) | Built and released, but hidden from players. `switchedOffBy` says what keeps it off. | 85 % |
| `merged` (Awaiting release) | On `master` with tests; players get it with the next release. | 85 % |
| `done` (Behind the scenes) | Finished work that no release carries to players: tests, tools, plans, records, art sources. | 100 % |
| `branch` | Built and verified on a branch that is not `master`. | 60 % |
| `active` | Being worked in a session now; partial. The node names the session. | 40 % |
| `paused` | Partial work is preserved on a named branch; no session currently owns it. The node records the checkpoint and next step. | 40 % |
| `designed` | An approved design or plan exists; no code. | 15 % |
| `open` | A known gap with no design. | 0 % |
| `blocked` | Waiting on a named decision or external action. The node names the blocker. | 0 % |
| `out` | Deliberately out of scope for production-ready. | excluded |

Completion for an area is the weighted mean of its nodes' percentages, with sizes
S = 1, M = 2, L = 3 as weights and `out` nodes excluded. It is a reading aid, not a
promise: an area at 60 % with three `blocked` nodes is further from done than one at 50 %
with none.

An active node counts a deliverable, not an agent. Several nodes may share a branch
or one coordinated workstream. A stopped session becomes `paused`, keeping its
partial-work credit and branch; it is neither complete nor an unstarted design.
Use `claim.py <node-id> --release paused --branch <name> --reason "checkpoint; next step"`.
Manual device/setup tasks are `blocked` until their named operator action resumes.

## 4. The contract, and what enforces it

This section binds every agent that works here, local or cloud, Claude or otherwise. It is
stated in `CLAUDE.md` and `AGENTS.md`, and it is enforced by machines, not by memory.

### The rules

1. **Claim before you build.** Before the first edit to a work file on a branch, mark the node
   the work moves `active` with the branch in its `session`:
   `python3 tools/roadmap/claim.py <node-id> "what you are doing"`. A session that cannot name
   its node is either doing two things or doing something that is not on the road to the goal.
   No node fits? Add one (`claim.py --new …`) under the area whose gate it moves.
2. **A node is one deliverable with one test.** If "done" needs more than a sentence, split it.
3. **Depends means "cannot be built until".** Not "related to". The page lays the tree out from
   these edges, so a false edge misplaces a node.
4. **Move the status when the evidence moves.** `claim.py <node-id> --release branch --evidence
   <test or file>` when the tests pass on the branch; after the actual merge,
   `--release merged` with evidence through the roadmap-only publishing path;
   `done` instead for work no player receives, `dark` for work that ships hidden.
   `shipped.py` moves `merged` to `live` after each release. A push cannot infer
   completion. Never before.
5. **Blocked nodes name the blocker.** "Ollie: choose the anchor" is a blocker. "Waiting on
   art" is not.
6. **The graph travels with the work.** Commit `docs/roadmap/tech-tree.json` in the
   same branch as the code it describes. The claim and release commands also build the two
   pages in your checkout; Git ignores them. Never hand-edit a built page.

### The gates

| Where | What refuses | Escape |
|---|---|---|
| Git-native `pre-push`, installed with `python3 tools/roadmap/git_hooks.py install` | Each outgoing branch snapshot with an invalid graph, work changed in that push without a graph change, or the two built pages put back into Git. Checks actual pushed objects, including non-HEAD refs. | `--no-verify` or the documented session override; record the reason. Every clone needs installation. |
| `.claude/settings.json` → `tools/roadmap/roadmap_guard.py` (every Claude Code session in this repo, local or cloud) | An edit to a work file on a branch with no claimed node. `git push` / `gh pr create` when work files changed but the graph did not, the graph is invalid, or the built pages are back in Git. `gh pr merge` or a push to master while a claim is still active. Ending a turn that left unclaimed changes to work files. | `export IRONROAD_ROADMAP_GUARD=off` for one session; say why in the PR. |
| `.github/workflows/roadmap.yml` (manual dispatch only; hosted Actions is off by decision because this hobby project pays GitHub nothing) | Reference for the same checks, run as `roadmap_guard.py ci`. Not a gate: nothing runs it on GitHub. | None. |
| Branch protection making a check required | A raw `git push origin HEAD:master` from a shell that bypasses the hooks. | Out by decision: it needs GitHub Pro on a private repo. A raw push around the hooks is a fleet-rule breach, not a hole worth paying to close. |

Paths under `docs/roadmap/`, `tools/roadmap/`, `.claude/`, `.github/`, plus `CLAUDE.md`,
`AGENTS.md` and `.gitignore`, are exempt: tending the roadmap never needs a claim.

### Publishing

The page is served by GitHub Pages from a public mirror repository that holds only the built
page (`meta.pagesRepo` in the graph). `tools/roadmap/publish_pages.sh` builds the page from
master's graph and pushes it there; installed hooks and the manually dispatched workflow can call it. A
successful publish updates the mirror immediately; Pages serves it after its
own deployment, not a promised deadline. The mirror was created with
`tools/roadmap/bootstrap_pages_mirror.sh`.

Roadmap-only changes do not wait for a pull request (Ollie, 2026-09-06): a claim or release
committed on a branch is pushed to master on its own by `tools/roadmap/push_roadmap_to_master.sh`,
which three-way merges the graph by node/field into `origin/master`, fails on
concurrent conflicts, pushes that one commit, and runs `publish_pages.sh`, which builds the
pages. Code still travels by pull request; the graph alone takes this road so the status page never lags the truth. From a cloud session, `publish_pages.sh` pushes
the mirror over HTTPS when `ROADMAP_PAGES_REMOTE` names it and the session has attached the
mirror repository; on a Mac it uses SSH as before.

Installed Git hooks also schedule a bounded, remote-confirmed publisher for
ordinary pushes to `origin/master`. Rejected pushes do not publish. Publication
requires a fresh fetch, pins a source SHA and exposes it at the mirror's
`source.json`. Failed/slow pushes, a sleeping Mac, another unconfigured clone
or a GitHub-web merge can require `bash tools/roadmap/publish_pages.sh`.
There is no claim of universal server-side automation: paid automatic Actions
stays off. Details, installation and tests are in
`docs/roadmap/2026-09-08-full-game-audit.md`.

Pages follows master, with branch claims/releases copied there promptly. The live preview
is the Claude artifact at `meta.artifactUrl`: after every `claim.py` write, the session
republishes the `docs/roadmap/tech-tree.html` that write built to that URL with the Artifact tool. This is the one
step no hook can perform, because only a Claude session holds the tool; `CLAUDE.md` rule 4 and
the SessionStart message both name it, and the 2026-09-05 session that forgot it is why they do.

## 5. Decisions that gate work, as of 2026-09-06 (after three grill rounds)

These are Ollie's, and each one unblocks a named node or settles a tuning. Every earlier
entry in this table was closed on 2026-09-06 by `docs/product/2026-09-06-grill-session-decisions.md`.
The plan that carries them is `docs/superpowers/plans/2026-09-06-grill-session-pivots.md`.

| Decision | Unblocks or settles | Default until taken |
|---|---|---|
| The flexibility rate | PR flexibility (the flexibility half of `pr-flex-prayer`) | none; prayer ships first |
| The endurance level at which Flee unlocks | FI flee | 20 |
| The bonus-weekend figure under the 2× ceiling | PR bonus events | 1.5× |
| Re-base the drop table's 1,250 XP cap, or accept flat odds | IT drop table tuning | flat odds |
| Re-price tiered terrain over the 10× Move Point span | WD region tiers | 1, 2, 4, 7, 10 per tier |
| Second Wind and Temper conversion rates | FI prayer effects | 1:1 |
| The cardio-versus-lifting arc tolerance | PR cardio attribution | 25 per cent in years-to-level |
| A1 the strength term inside base XP | IN strength term | inside |
| A2 bodyweight exercises under the strength term | IN strength term | no special case |
| A3 sleep-overlap exclusion when sleep recovery is off | PR flexibility and prayer | no exclusion |
| A4 walking and hiking in the modality map | PR cardio attribution | endurance 100; calves, quads, glutes 33 |
| A6 the naked hand's skills | FI damage skills | Punch chest and triceps; Kick quads and glutes |
| A7 the hit-point formula | FI hit points | 20 + 4 × mean(lifting) × (mass/80)^0.5 |
| A8 the rarity price table | WD Move Point economy | 0.25 / 0.5 / 1.0; gear 2 / 4 / 8 |
| A9 friends inside production-ready | GO friends | inside |
| Apple developer setup: push on both App IDs, the APNs key, signed devices | NT Apple setup, PL physical devices | starts now (decision 15) |
| Authorise the one deploy once the scoring architecture lands | PL deploy, then NT closed-app proof | after S1 to S5 (decision 15) |
| The accounts technical design | PL auth and everything under the friends gate | to be written |

## 6. What the tree says today

**Current audit: 2026-09-08.** `docs/roadmap/2026-09-08-full-game-audit.md`
supersedes the dated implementation snapshots below. It adds fourteen explicit
full-game deliverables and release evidence, connects them to the goal,
records scoped historical/development exemptions, and strengthens Git-native
publication. The graph is the current status; none of the older progress
paragraphs below is a reason to promote a node without fresh evidence.

The shipped core is broad and deep: ingest, scoring, the ledger, the read API, Energy,
outcomes and push are all code-complete, and the first six of those are live in
production. The QA rig is complete. The world-map shell is on `master`.

The two big lines of work are off `master`. The avatar line
(`avatar-p1-texcoords-wip`, 84 commits, 264 files) holds both contracts, the whole
character pipeline, the bake, the Swift port and the art pipeline contract; it is
blocked on the style anchor before any real body can be made. The fights line
(`worktree-fights-and-loot-wip`, 54 commits) holds the engine, persistence, routes and
the screen model; the screens are being built now.

The gaps with no design are few and specific: the derived-award route that lets HealthKit
XP reach the ledger, the Swift port of the world generator, the 2D props amendment, the
compendium's card layout, workout-edit reconciliation, and running the Python suites in
CI. Everything else that is not built has a design.

The three Tier 1 gates are each one operator action away: a deploy window, a signing
session, and merging the two long-lived branches.

**2026-09-06.** The pitch document's coverage check (`docs/product/2026-09-06-ironroad-pitch.md`,
Appendix D) found 47 nodes on no road to the goal and 20 ideas in the pitch with no node. This
revision added the eighth gate, the living world, filed 21 nodes from that appendix, and widened
every gate's dependencies until its closure matched its sentence, so the goal now reads "the game
the spec and the product designs describe" literally: 142 of 156 nodes sit upstream of it. Six
merged nodes whose summaries still said they were unbuilt were rewritten. The nodes that remain
off every road are the process ones under QA (the fleet docs, the roadmap tooling, the pitch's own
nodes) and the export-and-deletion path, which is outside production-ready by definition.

**2026-09-06, evening.** Three grill rounds produced thirty-seven decisions
(`docs/product/2026-09-06-grill-session-decisions.md`). The tree now carries thirty-one nodes
for the work they create, a third tier with the gate "A friend installs it", six blockers
closed, two nodes retired (`wd-reforge`, `nt-live-activities`), and the deploy sequenced
behind the scoring architecture; 177 of 192 nodes sit upstream of the goal, and the six that
remain blocked wait on Ollie's Apple setup, the deploy window, or a decision the rounds left
open. The plan is `docs/superpowers/plans/2026-09-06-grill-session-pivots.md`.
