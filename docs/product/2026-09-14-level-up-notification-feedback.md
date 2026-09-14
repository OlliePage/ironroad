# Level-up notification feedback — 14 September 2026

Ollie sent four pieces of feedback after the 14 September workout landed on the
installed phone (0.1.0 build 1382, with per-skill congratulations already live).
This amends the [level-up notification channels work order](../superpowers/plans/2026-09-09-level-up-notification-channels.md)
and the phone receipt described in the [phone feedback amendment](2026-09-13-phone-feedback.md).
The per-skill congratulations, their frozen delivery identities, the canonical
receipt, Kinetics forging and the XP formula are unchanged.

| Feedback | Result |
| --- | --- |
| 1. The "46 levels gained!" push is noise | The aggregate level-up push is never sent beside the per-skill congratulations. A forged Kinetics balance no longer reinstates it; the forge is still celebrated when the result opens. Summary pushes for no-level workouts and the preference fallbacks are unchanged. |
| 2. No notification when the Fitness (combat) level rises | Fitness joins the per-skill notice pipeline as its own subject: "Congratulations! Your Fitness level is now 14." It arrives after the skill notices as a separate push (iPhone and Watch, with the weapon art), a phone banner, a Watch card and a notification-tray row. |
| 3. The black paged in-app level-up screen is terrible | Removed. A raised-level result opens its complete receipt directly after the forge. In-app congratulations for anyone without push are the existing parchment banners (one subject at a time, dismiss to reveal the next) and the notification tray. |
| 4. The in-app "46 levels gained!" card, and only Fitness is missing | The receipt has no headline card for a raised-level result. Its totals row adds a FITNESS LEVEL tile beside TOTAL LEVEL, showing before → after. Tray rows for raised-level results name every recorded final level ("New levels: Chest 31 · Back 40 · … · Fitness 14.") and never count levels. |

## Fitness as a notice subject

Fitness is the combat-level analogue: a weighted reading of the fifteen skill
levels (`HeadlineNumbers.fitnessLevel`). It has no XP of its own, so its notice
is derived from the recorded current-Stats snapshot that every schema-2 receipt
already carries, before and after the update, with the same formula the grids
use. A schema-1 receipt has no snapshot and produces no Fitness notice. Nothing
in this amendment changes XP, levels or the stored receipt facts.

`LevelUpSubject` names what a congratulations is about: one of the fifteen
skills, or Fitness. Its wire token is the skill's raw value or `fitness`, so the
notice identity is `<event>.level.fitness` and the frozen icon token is
`fitness`. Older apps that do not know the token fall back to ordinary alert
text for that one notification, exactly as they do for any unknown metadata.

The notice table's subject column is widened by migration
`v38-fitness-level-notices`, a copy-drop-rename rebuild because SQLite cannot
alter a CHECK in place. Existing notices, deliveries and their history are
copied unchanged and the delivery table's foreign key follows the rename. The
unstarted F1 account range moves to v39+.

## What did not change

- Per-skill notices keep their copy, order (Stats order; Fitness last), stable
  delivery and collapse identities, retry and expiry rules.
- The stored aggregate presentation ("46 levels gained! … Forged 11 Kinetics.")
  is still written for the receipt's history; the phone simply no longer shows
  its title for raised-level results, and the server no longer pushes it beside
  the congratulations.
- The Watch already showed separate cards above the receipt; it gains the
  Fitness card and nothing else moves.

## Delivery boundary

Implemented on `claude/beautiful-babbage-uljkgn` under `nt-level-up-feedback`.
The session that wrote it had no Swift toolchain and no Docker daemon, so none
of the package, phone or Watch tests were run there: the Linux and macOS gates
must pass before this merges, and the v38 rebuild must be exercised in the
container gate against a copy of production before the server is deployed.
Installing the phone and Watch follows the normal `make update` route after
the server carries v38; an older app against the new server only loses the
Fitness artwork on that one push, never a receipt.
