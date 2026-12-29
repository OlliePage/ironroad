# Equipment-led progression and genuinely random loot

**Later accepted Kinetics decision:** [4,000 eligible workout XP per Kinetic](2026-09-10-kinetics-forging.md),
fixed over progression, skill XP retained and remainder carried forward.
Calibration must report forging at this rate and flag conflicts with the
5–10 coins per typical starting hour-long workout target. The rate is settled;
this does not select the remaining XP/gear parameters or ship runtime changes.


**Date:** 2026-09-10. **Status:** accepted product direction; numerical balance
and the new runtime implementation are not yet approved or shipped.
**Roadmap:** `pr-equipment-xp-plan`; calibration: `pr-xp-pacing-calibration`.

Ironroad should start with modest workout XP. Equipment found through play
should substantially improve the XP earned from later real training. Ten
push-ups with early gear should usually be worth much less than the same ten
with a developed loadout. Finding an upgrade is part of progression, with real
luck, useful surprises and dry spells.

This is an incremental change to the existing iPhone/Watch app. The first
delivery is workout → XP and a loot opportunity → open/equip on either device
→ improved XP on later workouts. Fighting and bosses are additional loot
sources in the full game; they do not gate that delivery.

Read the [programme and punch cards](../superpowers/plans/2026-09-10-equipment-led-progression.md)
and [first calibration work order](../superpowers/plans/2026-09-10-progression-calibration.md).
The [September 9 physical proof](../operations/2026-09-09-real-workout-push-proof.md)
is the live baseline. This document changes the design contract, not that
deployed formula or any historical award.

## Decisions recorded from Ollie

| ID | Binding direction | Observable consequence for the implementation |
|---|---|---|
| EP1 | Reduce early workout XP; acquired equipment supplies meaningful career growth in the exercise-to-XP rate. | Calibration shows starting, intermediate and advanced loadouts on identical exercise inputs. Do not just add strong equipment to the current high starting rate and full automatic multiplier. |
| EP2 | Random outcomes stay random. No pity, guaranteed upgrade, guaranteed pet, useful-item replacement, catch-up distribution or forced convergence of careers. | A valid sequence can remain dry; another can obtain a rare item early. Reaching level 99 does not force a pet. Simulations report that spread rather than eliminating it. |
| EP3 | Each completed workout offers a loot opportunity. Greater eligible effort/earned session XP improves odds and/or access to better tables. Runs belong in this rule too. | At a fixed loadout and comparable inputs, stronger eligible effort cannot receive worse loot opportunity. Empty/unsupported/zero-XP eligibility and cross-modality normalisation must be explicitly selected before release. |
| EP4 | Gear may improve future loot through higher workout XP; beneficial feedback is intentional. | Controlled tests with identical future training and different equipped boosts demonstrate the selected odds/table difference. Do not restore the old pre-equipment-only restriction. |
| EP5 | Equipment has skill/level requirements. Early tables should mostly yield usable gear, while rare above-level drops remain possible. | Below-requirement items can be owned and shown with their requirements. No forced reroll into an equipable item. The chosen requirement policy is checked server-side on equip and when effects are applied. |
| EP6 | Workouts, regular fights and bosses can drop loot. | Reward provenance can represent all three. Workout rewards ship first. Combat sources: [28 December 2026](../superpowers/specs/2026-12-28-fight-gear-design.md). |
| EP7 | Luck can save substantial time. | Balance reports include rare fast careers and long dry tails. A five-year regular-training reference is a population comparison, not a promise to an individual. |
| EP8 | This is the same Ironroad app, including a useful native Watch experience. | Existing Inventory, Worn Equipment, log/results and Skills share one server state and the established art/navigation. Configure on iPhone once; supported Watch reward actions subsequently work directly with the server. |
| EP9 | Reward a new personal best with an XP bump, preferably using Hevy's own record signal. | The [personal-record investigation](2026-09-10-personal-record-xp-bonus.md) records the public API limitation, inexpensive local fallback and required history/calibration work. No bonus amount has been selected. |
| EP10 | Gear is the engine that bridges the long late-curve gaps, where the XP to the next level would otherwise take months (Ollie, 2026-09-15; decision 40). | Calibration must show late levels closing under mid- and end-game loadouts; gear is not modelled as a small bonus. |
| EP11 | Four grades of gear, for early-, mid-, late- and end-game content; the strongest unlocks late and early drops are never best in slot. End-game gear may be strong enough that a hardcore trainee (five to seven solid hour-plus workouts a week) reaches 99 in about a year, which is roughly 260 to 365 hard workouts' worth of effort; no training cadence is assumed anywhere in calibration, because cadence is a play style. | The catalogue and drop tables carry a grade per item. Calibration reports outcomes against workouts logged and per-workout effort, with the spread across play styles, never against a single schedule or calendar time. |
| EP12 | Pacing is counted in workouts logged, never in calendar days: every completed workout is a roll. A first wearable, cosmetic or minor, arrives within the first few workouts; strong gear takes many. | Every calibration figure, report table and promise is stated in workouts (rolls), with the schedule that converted it from days made explicit. The E0 report's day counts are to be re-expressed in workouts before E1 selects constants. |
| EP13 | Wearing gear follows best-ever (peak) level, so atrophy never strips equipment and gear helps the rebuild alongside muscle memory. | `ItemCatalog.canEquip` moves from current to peak level; server checks use the same rule; decay and corrections cannot unequip. |
| EP14 | No fixed starting-Kinetics target. What a first workout banks depends on the work done, at the unchanged 4,000 eligible XP per Kinetic. | The "five to ten starting Kinetics" comparison in the E0 report is withdrawn as a target; starting-reward rows compare formula variants on identical workouts only. |
| EP15 | Levels and gear share the climb: option B of the [measured gear options](../analysis/2026-12-22-gear-grade-options.md) (Ollie, 2026-12-22). | The same sets pay a quarter of today's XP, the automatic bonus grows to ×5 at level 99 instead of ×10, and a full outfit gives ×1.5, ×2.5, ×4.5 or ×7 by grade. Each workout rolls once for a piece at the Ironbound Barbell's odds. Measured for lifting only. |
| EP16 | The gear engine is on by default, and existing players start with nothing on (Ollie, 2026-12-22). | No starting outfit is granted. New work of this kind ships switched on, not behind an off switch. How the outfits, cardio and lost fights work is in the [gear engine note](../superpowers/specs/2026-12-22-gear-engine-design.md). |

No concrete starting rate, item tier, rarity weight, drop formula or new release
target was agreed in this conversation. On 15 September Ollie settled EP10 to
EP14 above; grade magnitudes, the workout cadence behind "twelve months" and the
loot basis remained for E1. On 22 December EP15 settled the magnitudes and the
drop odds for lifting. The first calibration card measures
candidate choices. Its experimental inputs must never be presented as approved
game constants.

## Explicit precedence over older decisions

This amendment wins over the named conflicting passages. Everything else in
the existing spec and grill record retains its status.

| Earlier contract | Amendment |
|---|---|
| `ironroad-app-spec.md`, **Permanent boosts stay small** | EP1 replaces the requirement that permanent XP equipment remain minor, small and single-skill. Exact item effects still need calibration. |
| Grill decision 27 and **Lifting XP**: working-set scale 250 and `P = 1 + 9 × (level/99)^2` | Remain the registered/live v2 rules. The next version must investigate a lower base and reduced or removed automatic P alongside equipment. This is not permission to edit v2 constants. |
| **Drops / Ironbound Barbell** and the shipped `2026-09-06-session-drop-table.md` decisions 1–2 | EP4 supersedes the prohibition on equipment improving loot odds. Existing 1,250-XP saturation and provisional table numbers are historical baseline, not new balance constraints. |
| Grill decision 32, which retired equip requirements | EP5 explicitly reinstates skill/level equip requirements. Do not describe them as merely adopting an already binding combat proposal. |
| **Skill pet**, which guarantees a pet at 99; proposed Whetstone cumulative probability reaching certainty; the fights proposal's protected effort-route guarantee | EP2 supersedes all guaranteed-drop constructions. Already owned pets remain owned. New pet/Whetstone odds need their own versioned rules. This does not otherwise implement the deferred Whetstone proposal. |
| The older fights proposal's reward sources | EP6 confirms regular-fight and boss loot. It does not approve the entire combat proposal or settle which XP-affecting items those sources may drop. |

Retain multiplicative, **uncapped** stacking (grill decision 2). Do not add a
hidden aggregate cap, anti-luck clamp or career equalisation while balancing.
Finite catalogue sizes and level requirements are ordinary content constraints;
invalid/non-finite arithmetic is an error, never silently clipped XP.

The Whetstone's separate earned-only effect and half-level charge decisions are
not revised here. Its implementation remains deferred. Calibration must disclose
whether lamps, potions, Whetstones or event boosts are included in a scenario,
since they materially change a career.

## XP, loot and timing contract

Use distinct named quantities instead of an ambiguous `workoutXP` everywhere:

| Quantity | Meaning / authority |
|---|---|
| Unmodified effort XP | Scoring-version output from valid source exercise data before equipment; retained as an audit and cross-modality comparison value. |
| Equipment-adjusted earned XP | Eligible earned training after the frozen worn effects and the selected progression rules. This contributes to the future workout's loot opportunity; it cannot be discarded in favour of the old gear-exclusion rule. |
| Final awarded XP | The canonical per-session award. Preserve the existing earned/granted/bonus/Energy ledgers and immutable set trace. Stats uses current effective totals; historical receipt before/after levels stay frozen and are not a substitute for today's progression. |
| Loot input | A versioned, stored breakdown of the selected XP basis, effort/table factors and any explicit luck effect. Exact treatment of residual P, Energy and consumables is a calibration decision. Opening a lamp or equipping an item alone creates no workout roll. |

All production arithmetic belongs in shared `IronroadCore` rules, called by
server ingestion and projection. Both apps display the same validated DTO
values; they must not maintain independent item effects, requirements or odds.

For the first implementation, preserve the existing **first successful ingest**
equipment cutoff: capture the worn state before calculating that workout, then
freeze its effective modifiers. A drop from that workout cannot improve its own
XP or loot chance. Later equip/unequip affects subsequent newly ingested
workouts, never an existing snapshot. Delayed imports therefore use ingest-time
gear, as today; moving to workout-time gear needs a separate historical-loadout
contract, not an undocumented approximation.

Scoring versions, equipment-effect definitions and loot-table/draw identities
must all be durable. Today the scoring version and frozen numeric equipment
boosts are preserved; effect-definition identities are not versioned separately.
Session loot replay reads the current default table and
fixed indexed draws. Adding entries must not reinterpret an old draw as a new
item or change old unopened rewards merely by deploying a catalogue update.

Actual source edits/deletions retain the existing explicit projection policy:
recalculate affected XP under its stamped rules; reconsider unopened rewards
using that reward's original rules/draw identities; retain already committed
ownership and spent/opened world actions. New source revisions must not create
fresh random opportunities. Calibration deployment alone is not a source edit.
Any requested historical rescore is a separately named, reviewed operation.

## Reward sources and the full-game boundary

| Source/action | Direct training XP | Loot | Delivery scope |
|---|---|---|---|
| Eligible Hevy workout | Yes | Workout table, including progression equipment | First implementation |
| Eligible recorded Health workout, including runs | Existing derived-award policy | Same design, with modality-specific evidence/normalisation | Include in calibration; wire its own award path before claiming all workouts are supported |
| Regular fight victory | No | Fight table, and a chance of a lifting outfit piece | `fi-progression-loot-sources`; fights are closed |
| Boss victory | No | Boss table, and a better chance of one | `fi-progression-loot-sources`; fights are closed |
| Open an already won bundle | No fresh earned XP | Credit that fixed result once | First implementation |
| Equip/unequip | No | No new roll | First implementation |
| Retry, app relaunch, second device, formula deployment | No new award | No new random opportunity | Required invariants |

The existing no-direct-combat-XP rule remains. **Fight → gear → improved XP from
a later real workout** was a different policy question, and Ollie answered it on
24 September 2026: *"monsters & bosses as well as from workouts."* The lifting
outfits may come from both; Prayer and Endurance gear only from its own kind of
workout; lamps and anything else that pays XP by itself never from a fight. The
[fight gear page](../superpowers/specs/2026-12-28-fight-gear-design.md) has the
rules, and odds that still wait for Ollie. Gathering, shops and clue rewards retain their existing scope.

## State and action requirements

These cells are acceptance obligations for the later implementation cards;
they are not a claim that the current clients already implement them.

| State / trigger | Required result | Proof obligation |
|---|---|---|
| New eligible workout, award commits | XP, loot input, versioned draw result and source identity commit atomically | Failpoint rollback then retry produces one award and one durable result |
| Pending workout outcome | Preserve existing terminal visibility boundary; no claim of final reward | API omits hidden items; phone/Watch do not reveal them |
| Terminal unsuccessful roll | Stable empty outcome; no pity or retry roll | Reopen/relaunch/duplicate import returns the same result |
| Won, unopened | Same source/items on both devices | Lost-response and concurrent-open tests credit once |
| Opened/owned | Ownership survives ordinary replay per current policy | Source deletion cannot unspend or duplicate an opened reward |
| Below equip requirement | Ownable; show required skill/level and actual shortfall; refuse equip | Server rejects stale/forged client eligibility without changing worn state |
| Eligible equipped item | Apply its recorded effect only to subsequent newly ingested eligible training | Previous award remains identical; next matching workout improves |
| Equipped item after level loss | Use the selected current/peak and continued-wear policy consistently | Decay/correction tests exercise this cell; policy must be settled before runtime dispatch |
| Offline or unknown mutation result | Keep truthful cached ownership; show pending/retry state without claiming success | Same operation identity survives relaunch; server remains authoritative |
| Switch connection/profile during a request | Old result cannot publish or retry against the new profile | Existing generation/cancellation and connection-scoped-cache patterns remain tested |
| Level increase | Existing per-skill congratulations, maximum new level only | Separate sequential skill notices, correct skill icon, native notification dismissal |

Watch controls need write authority as well as UI. Current Watch setup transfers
read/notification credentials and deliberately excludes `APP_WRITE`; current
open/equip routes require `APP_WRITE`. The contract card must define a narrow
item-management capability, automatically provisioned through iPhone, with
revocation and route tests. Do not reuse a read or notification key for item
mutations or silently transfer the broad server write key.

## Decisions that calibration and contracts must resolve

| Decision | Evidence / owner | Blocks |
|---|---|---|
| Starting scales; automatic P removal or residual curve; gear magnitudes and tier requirements | Offline seeded comparison, pinned real-workout cases, Ollie's review | New runtime rules |
| Exact loot XP basis, effort normalisation, table access and finite probabilities below certainty | Same-workout gear comparisons, trivial/split/long-session sensitivity, gear/loot feedback tails | Workout loot rules |
| Zero-XP and unsupported workout treatment, duplicates/unique items, pet chances at and after 99 | Explicit examples and new rule tests; never retry into a usable prize | New reward rules |
| Current versus peak requirement; behavior after decay/correction | Existing `ItemCatalog.canEquip` uses current levels; compare any departure explicitly | Equipment rules |
| Unified catalogue/ownership identity, legacy Barbell mapping, source-neutral DTO and stale-write guard | Inventory/migration contract; preserve old owned items and exact historical effects | Server/client implementation |
| Narrow Watch mutation credential and version compatibility | Auth/connection contract with route and offline tests | Watch open/equip |
| Personal-record categories, complete-history baseline, bonus size/scope and its loot treatment | Public API investigation plus offline comparison; all-time records are separate from decaying intensity references | Personal-record bonus activation |
| How often a fight or boss leaves an outfit piece | [Proposed 28 December 2026](../superpowers/specs/2026-12-28-fight-gear-design.md); which pieces and when is settled there | Fights opening to players |

No additional artwork programme, battle implementation, loot guarantee, new
app mode, new Journey tab or live XP reset is authorised by this amendment.
