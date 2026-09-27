# Equipment pilot gameplay implementation plan

> Execute with scoped parallel agents where file ownership is independent;
> root owns integration, verification and PR delivery. Ollie explicitly waived
> further approval pauses. Use test-first implementation for behavior changes.

**Goal:** complete the six-item workout discovery loop on phone and Watch.
**Spec:** `docs/superpowers/specs/2026-09-24-equipment-pilot-gameplay.md`.
**Architecture:** canonical generic item definitions, separately versioned
immutable workout rolls, terminal bag grants and saved discoveries. Existing
read/app-write authorization and paired-phone Watch relay preserve credentials.
**Tech stack:** Swift, GRDB/SQLite, Hummingbird, SwiftUI, WatchConnectivity.

## Tasks and ownership

- [x] Catalogue: add `EquipmentPilot.swift`, add only three new definitions in
  `ItemCatalog.swift`, link art IDs and test `EquipmentPilotTests`. Preserve
  original stats and old reward table. Exact interfaces are the spec and core
  types; malformed arrays return no valid draw, not an all-loss substitute.
- [x] Durable rewards: migration and `SQLiteEquipmentDiscoveryStore.swift`;
  first-commit draws in Hevy/Health stores; terminal grant in the outcome
  finalizer. Implement `EquipmentDiscoveryStore` and the typed action contract.
  Test first successful commit, rollback, retry, loss, late finalisation,
  duplicate copy, account isolation and current ownership after removal.
- [x] Routes and delivery: compose the store; authenticated list/detail/action
  routes; item-found notification presentation and outbox adapter. Test exact
  route auth, unknown IDs, malformed requests, limits, duplicate delivery and
  coexistence with level-ups. No environment secrets are printed or copied.
- [x] Native clients: shared API client, scoped discovery model and reveal;
  phone workout/Bag entry and notification route; compact Watch screen and
  paired-phone action relay. Test lost response, stale connection, refused
  mutation, unavailable phone, interrupted reveal and static Reduce Motion.
- [x] Integration: run core/server/persistence suite and native build/tests;
  exercise deterministic QA winners/losses, repeated opening and both actions
  in native screens. Independently review the complete change. Record evidence,
  release the roadmap only to the state actually proved and deliver a PR.

## Review focus

1. Historical workout replay must not mint new items or delete a saved find.
2. A stale action must not overwrite a newer choice from another device.
3. An old notification must not recreate a sold/lost item.
4. Watch reconnect or a changed server identity must retire stale requests.
5. Separate legacy and generic weapon stores must not permit two active weapons.

## Current evidence

Asset preparation: PR 171 merged; six selected icons pass native fixed-rubric
review. Gameplay qualification is recorded in
`docs/operations/2026-09-24-equipment-pilot-gameplay.md`; PR 173 carries the work.
