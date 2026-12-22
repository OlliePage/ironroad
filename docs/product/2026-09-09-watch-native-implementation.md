# Native Watch master implementation

Ollie approved revision 02 of the HTML master and asked to build it. This branch
implements its current native screens on the merged independent-Watch and phone
parity baseline. Ollie accepted the updated native presentation as “good enough,
lets continue”; [AD-018 acceptance](../../design/reviews/2026-09-09-watch-native-master/acceptance.md)
records that decision. The designs, assets, native implementation and this tracker
are preserved on `master` through [PR #62](https://github.com/OlliePage/ironroad/pull/62).
The [physical acceptance record](../operations/2026-09-09-watch-visual-device-acceptance.md)
tracks subsequent installation and hardware checks separately from visual approval.

**September 13 follow-up:** the accepted worktree implementation is preserved in
current master. Ollie asked to reduce launcher text so the hexagon design is used
with larger system text settings. The launcher now caps Dynamic Type at `.xLarge`;
its navigation destinations keep the user's normal text size. The
[restoration record](../operations/2026-09-13-watch-design-restoration.md) documents
the integration audit and current verification. Later merged Kinetics and
inventory changes remain authoritative over the original sample screens.

- [Permanent design entry point](../../design/concepts/watch/README.md)
- [Native review: 58 unaltered captures](../../design/reviews/2026-09-09-watch-native-master/index.html)
- [Approved interactive master](../../design/concepts/watch/watch-master.html)
- [Binding visual contract](2026-09-09-watch-visual-contract.md)
- [Verification and remaining gates](../../design/reviews/2026-09-09-watch-native-master/README.md)

## Implemented surfaces

The native review follow-up reduces the Recovery moon from 79 to 40 pt and the
Move Points map from 62 to 32 pt. The recovery source title appears once in its
detail card. Resource cards place icon/value together and reserve an equal
two-line label area, so Combat level wrapping does not misalign the row. Both
Watch sizes are recaptured; the HTML master's moon/map sizes follow the same
correction. This changes layout only, preserving all resource and receipt facts.

| Contract | Native implementation and data | Evidence / remaining boundary |
|---|---|---|
| W0 materials/art | Black, cream, gold and inset bronze; existing navigation, skill, boot and moon art; Watch-local heart and two character exports | Source/export hashes and actual native usage in the asset manifest. Ollie's AD-018 accepts the current native presentation; future body variants remain separate work. |
| W1 resources | 30 pt face / 44 pt target on Launcher and Home; 46 mm four links, 40 mm grouped link; larger text labelled grid | `WatchResourceIsland`, scoped character/journey readers, existing Energy replica; native size captures and boundary tests. Physical touch/Crown acceptance remains. |
| W2 Home | Actual total level, existing Fitness projection labelled Combat, equipment-driven character, stable skill highlights, latest workout, result access | `WatchCharacterHomeScreen`. The portrait currently changes with worn equipment, not training-driven body growth. That part of W2 remains open. |
| W3 skills | All 15 skills, adaptive grid, real curve/progress, level-99 mastered state, earned/granted components, XP earned today, this week and in each of the last twelve weeks, and the three newest rows that earned XP | `WatchSkillDetailScreen`. Every total is the server's own for the London day or the London week from Monday (`sh-watch-skill-receipts`), never added up from recent rows. A figure the server does not send, or a saved one from another day or week, reads Unavailable. The rows are named and dated as on the iPhone's XP history. |
| W4 celebration | Skill illustration, one gold light reveal, cream/gold final-level text; shared lighting in native notification card | Canonical notice IDs, frozen notification content, exclusions, dedupe and acknowledgement ownership preserved; 76 Watch tests pass. |
| W5 equipment | Full-body portrait, eight inspectable rails, actual catalogue mace in hand and weapon slot, unarmed variant when nothing is worn | One validated equipment value drives both image selection and details. Unknown/missing state cannot select a stale weapon. Current catalogue has one owned-equipment item. |
| W6 quests | Current server clue condition, real progress and catalogue reward; completed and empty states | `GET /quests` via the existing scoped read owner; no expiry, streak prescription or invented XP. |
| W7 recovery | Golden boot balance/history and moon-led restoration receipt | Existing privacy-bounded Energy replica. No raw sleep duration/stages or new sleep XP. |
| W8 activity | Date-grouped real recent workouts and existing canonical detail/receipt; twelve complete weeks on each skill's page | Grouping uses local Calendar over the bounded recent list. The weeks are drawn only when the server sent all twelve and they end with the current one (`sh-watch-activity-trends`). One total across skills is question 48. |
| W9 unlock | "Next to wear" on the skill page: every catalogue item at the next level above the best-ever one, or a plain line when nothing is left | `NextWearable.lookup` in Core, using the catalogue built into the app and the server's own `ItemCatalog.canEquip` rule. It names only gear a workout can drop today (`NextWearable.obtainable`). Native Watch build and captures are still open. |
| W10 inventory | 28 visible spaces, 4/3/2 adaptive columns, owned-item inspection, worn marker and overflow continuation | Projects the existing Watch Inventory's `/equipment` ownership, sorted by stable item ID. It does not turn the separate phone fight Bag into the Watch Inventory. See below. |
| W11 Settings | Independent Hevy, backend and companion facts, registered Dev/Prod identity, last successful companion sync and supplemental sync button | Cached replay/failed reply/old world do not stamp success. A valid fresh unchanged reply does. Successful sync refreshes the existing hub. No Skills/Energy settings entries. |

## Read and identity contracts

`WatchWorkoutHub` remains the single foreground refresh owner. Character, journey
and quests use the existing `WatchScopedRead` request-generation rejection,
read-identity caches and last-success timestamps. Equipment stays demand driven.
No second timer, write client, Hevy import, travel, fight or reward mutation is
added. Existing canonical result acknowledgements continue unchanged.

New `GET /watch/character` requires the existing read credential and resolves
`UserID` through the established resolver. It returns `currentHitPoints` (nullable),
`maximumHitPoints`, `combatLevel`, and ISO-8601 `sampledAt`. Maximum HP uses
`CombatStatistics`; Combat uses the existing `HeadlineNumbers.fitnessLevel`.
Current HP equals maximum only when the scoped fight store confirms that no fight
is open. An open fight, unavailable fight store or unknown live turn state returns
null. An older deployed server produces the ordinary unavailable state, not an
invented full-health number. SQLite uses a scoped existence read; no migration.

`GET /journey` retains signed balance/spendable facts and region/position.
`GET /quests` retains server-written condition text, progress and rewards.
The Watch validates incoming structures before accepting or caching them.
Resource timestamps remain separate; the four island values are not presented
as one atomic cross-service snapshot.

Settings' server line describes an actual result from the configured backend's
existing source-status read. It is not a Fly control-plane Machine-health claim.
Hevy uses that response's own integration/check facts; a failed backend refresh
marks retained Hevy facts unverified. Companion reachability proves neither.
World names use exact registered endpoint matching, with Unknown for other URLs.

The companion last-success timestamp is stored under the active hashed read
scope. Only a freshly delivered, usable, committed configuration/snapshot for
that generation stamps it. The existing coalesced request/reply, timeout, retry
and storage-repair paths remain in charge. No app-write or provider credential
is transferred to Watch.

## Inventory and appearance reconciliation

The phone/Watch shared **Inventory** destination currently means recorded owned
equipment (`EquipmentStatePayload`), with stable unique catalogue IDs, quantity
one and an `isEquipped` marker. Worn items remain in that grid. Clue scrolls are
outside it. The separate `BagPayload` holds the phone battle's stacks, consumables,
coins and worn slots; the settled Watch destination contract leaves that battle
Bag on iPhone. This implementation preserves that distinction rather than joining
two unrelated ownership snapshots or pretending quantities exist in `/equipment`.

There are 28 spaces even for zero or one owned item. Empty cells have no action.
Overflow is rendered and labelled, never truncated or deleted. A future combined
inventory needs an authoritative stable stack/slot projection and corresponding
capacity tests; the current one-item catalogue cannot prove 28 distinct owned
equipment payloads. The capacity display does not impose a server-side limit.

The bundled illustration resolver accepts the exact current catalogue mace or
confirmed unarmed state from the same validated equipment value. Missing state
returns unavailable. Baseline clothes are illustration, not invented worn armour.
No asynchronous still from one loadout is retained over another loadout's facts.
The unarmed illustration has its exact generation prompt and deterministic native
exports and is part of the accepted current presentation. The broader level-driven
character-still contract remains separate art work.

## Acceptance and remaining work

Ollie accepted the revised native presentation and asked to continue. The archived
blind first critique remains partial and below its generic threshold; this is
user acceptance of the delivered increment, not an implementing agent rewriting
the score. The final captures incorporate contrast, value spacing, large-text
layout, glow and resource-density fixes. The older generic character rubric's
shaved head was not silently substituted for the selected Watch illustration.

Training-driven body variants remain programme work. Physical taps, Crown
navigation, VoiceOver, paired WatchConnectivity and APNs delivery remain device
acceptance. The repository's
16 pre-existing art-validator breaches are unchanged; new Watch assets add none.
Those remaining data and device gates are not claimed complete by visual acceptance.

The subsequent [physical acceptance record](../operations/2026-09-09-watch-visual-device-acceptance.md)
closes normal installation/launch on both devices, fresh direct Watch reads,
automatic companion exchange, and **77 tests / 7 suites on the real Watch Ultra**.
Its test-host framework search-path repair is independent of the accepted art.
Physical interaction/accessibility and the compatible server deployment remain
open; earlier Simulator evidence does not silently close them.
