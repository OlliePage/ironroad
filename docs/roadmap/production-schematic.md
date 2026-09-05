# Ironroad production schematic

**Date:** 2026-09-05 · **Status:** proposed by Fable, for Ollie to amend ·
**Companion:** `docs/roadmap/tech-tree.json` (the graph), https://olliepage.github.io/ironroad/roadmap/
(the page, served by GitHub Pages from `docs/roadmap/index.html` on `master`),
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

The goal is reached through seven gates, in two tiers. Tier 1 is the operational core
and is close. Tier 2 is the whole game and is where most of the remaining work lives.

| Tier | Gate | Reads true when |
|---|---|---|
| 1 | **Production runs master** | The Fly server runs the current `master`; Energy, outcomes and push routes are live; alerting exists. |
| 1 | **Proven on Ollie's devices** | Signed iPhone and Watch builds; one real closed-app workout lands as a push on both. |
| 1 | **Master is the only truth** | Every long-lived branch is merged; CI is green; the Python suites run in CI. |
| 2 | **Every XP source live** | Lifting, cardio, flexibility, prayer and decay all move levels. |
| 2 | **The game loop on the phone** | Walk the road as your character, arrive at nodes, fight at a den, carry a bag, die and walk back. |
| 2 | **The collections** | Bag, collection log, pets, quests and diaries exist, with drops to fill them. |
| 2 | **Companion surfaces** | Onboarding, the Watch complication and the iPhone widget. |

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

The twelfth lane on the tree, **GO Production ready**, holds only the seven gates and the
goal node. Nothing is filed there.

## 3. Status vocabulary

A node carries exactly one status. The page colours by status but never by status
alone: every mark carries its glyph and word.

| Status | Means | Counts toward completion |
|---|---|---|
| `live` | On `master` and, for server code, deployed to Fly; for app code, buildable from `master` onto the phone. | 100 % |
| `merged` | On `master` with tests, but not yet deployed or not yet proven on a device. | 85 % |
| `branch` | Built and verified on a branch that is not `master`. | 60 % |
| `active` | Being worked in a session now; partial. The node names the session. | 40 % |
| `designed` | An approved design or plan exists; no code. | 15 % |
| `open` | A known gap with no design. | 0 % |
| `blocked` | Waiting on a named decision or external action. The node names the blocker. | 0 % |
| `out` | Deliberately out of scope for production-ready. | excluded |

Completion for an area is the weighted mean of its nodes' percentages, with sizes
S = 1, M = 2, L = 3 as weights and `out` nodes excluded. It is a reading aid, not a
promise: an area at 60 % with three `blocked` nodes is further from done than one at 50 %
with none.

## 4. Filing rules for every session

1. **Start by naming the node.** Before building, find the node in `tech-tree.json`
   that the work moves, or add one. A session that cannot name its node is either doing
   two things or doing something that is not on the road to the goal; both are worth
   knowing.
2. **A node is one deliverable with one test.** If it needs more than a sentence to say
   what "done" looks like, split it.
3. **Depends means "cannot be built until".** Not "related to". The page lays the tree
   out from these edges, so a false edge misplaces a node.
4. **Move the status when the evidence moves.** `branch` when the tests pass on the
   branch; `merged` when it is on `master`; `live` when it is deployed or proven. Never
   before. The `evidence` field names the file, test or run that proves it.
5. **Blocked nodes name the blocker.** "Ollie: choose the anchor" is a blocker.
   "Waiting on art" is not.
6. **Session notes go on `active` nodes.** The `session` field says which branch and
   which plan task is being worked, so a second session can see it and not collide.
7. **Rebuild and commit after every edit.** `python3 tools/roadmap/build_tech_tree.py`
   validates the graph (unknown ids, cycles, bad statuses, missing evidence on shipped
   nodes) and writes `docs/roadmap/index.html` and `tech-tree.html`. Commit the JSON and
   both pages to `master`; GitHub Pages serves `docs/` from `master`, so the page at
   https://olliepage.github.io/ironroad/roadmap/ updates on merge. A CI check
   (`.github/workflows/roadmap.yml`) fails a commit whose built pages are stale. Cloud
   agents follow the same three steps; nothing else is needed.

## 5. Decisions that gate work, as of 2026-09-05

These are Ollie's, and each one unblocks a named node. They are listed here so that no
session picks one by default.

| Decision | Unblocks |
|---|---|
| Multiplier stacking: additive or multiplicative | PR bonus events |
| Lamp stacking: three lamps or one merged lamp | IT lamps |
| Character style anchor: A painted pixel, B realistic on the map, C painterly | CH body script and everything downstream of it |
| Where the bake runs: Mac and bundle, a Python sidecar, or a Swift renderer | CH bake location, then the server side of the avatar |
| Onboarding shape, and where fitness level and aerobic efficiency live | SH onboarding |
| Authorise the Energy, outcomes and push deployment window | PL deploy, then NT closed-app proof |
| Apple developer setup: push on both App IDs, the APNs key, signed devices | NT Apple setup, PL physical devices |
| GitHub billing: payments failed or spending limit reached | QA CI, and therefore the "master is the only truth" gate |
| GitHub plan: Pages needs Pro on a private repo, or the repo made public | QA tech tree hosted on Pages (the page at the URL above) |

## 6. What the tree says today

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
session, and a billing fix.
