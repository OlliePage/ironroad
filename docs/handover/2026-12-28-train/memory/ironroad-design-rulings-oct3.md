---
name: ironroad-design-rulings-oct3
description: "Ollie's design rulings from the 3 Oct 2026 audit/concepts canvas: what he rejected and why"
metadata:
  node_type: memory
  type: feedback
  originSessionId: 5138fa07-28cd-44c7-a092-c2e93b9c9ba3
  modified: 2026-10-03T21:23:39.348Z
---

Rulings from Ollie's comments on the "Ironroad app audit" canvas, 3 October 2026:

- **No Sunday chronicle** (a weekly written recap in the Log). He rejected it outright.
- **No fragment-unlocked grid styles** (cosmetic tile frames or palettes on the Skills grid). Rejected outright.
- **No tabs in the inventory.** Mixing is OSRS use-item-on-item (Use on one item, tap another), with recipes in the Wiki.
- **Nothing may pause atrophy except the existing Settings pause.** Real muscles decay, so shakes and potions must never freeze decay. The loose coupling to the real person training is the core idea.
- **Bonus weekends are truly random across the year, never on a cadence.**
- **OSRS conventions are intended.** Power level is combat level, Total level is the sum, and 88/88 is current over base. The skill page's "69 / 99" and the phone/Watch headline mismatch are bugs.
- **The bar of four numbers (Hitpoints, Power level, Energy, Kinetics) floats as a pill on every screen**, Skills and Equipment included (4 Oct, reversing the 13 Sep exclusions). He prefers consistency. It stays fixed while content scrolls beneath it, and the player can drag it anywhere inside the panel between the stone pillars and the two tab rows. The Total level line on Skills stays where it is, under the pill. Don't propose removing it.
- **Strength standards are not a separate feature.** They fold into the achievement diaries as ordinary tasks in the easy, medium, hard and elite tiers, never presented or named as separate (4 Oct).
- **Power level leads every headline surface** (phone Home, Watch Home, iPhone Skills widget, Watch complication), with Total level beneath. Every stat should also be choosable as its own Watch complication, Total level included (4 Oct).
- **Accessibility leaves Ironroad (4 Oct).** A separate VoiceOver-native app will serve that audience. Remove all accessibility from Ironroad: VoiceOver labels, hints, values, grouping, actions and traits; larger-text layout adaptations; Reduce Motion handling. Keep `accessibilityIdentifier`, because UI tests depend on it. Show VoiceOver users a one-time pointer to the new app. Put the extracted material in a repo folder named `migrate_accessibility` and never touch the other repo. PR #157 is closed. Never add new accessibility work here.
- **Icon discipline (4 Oct):** every skill, item and exercise icon is sized to equal drawn area inside the same box, enforced by a test. The new Flexibility icon (PR #292) is the reference and stays unchanged; the other fourteen are scaled to its drawn area at display time, never by editing the PNGs. One oversized picture "catches the eye in an unpleasing way".
- **Power level suggestions rank by least training (XP) needed**, not fewest levels (4 Oct).
- **Readable counts:** the phone inventory's Kinetics count stays at 17pt. Thousands are grouped in the four-number bar (4 Oct).
- **Skill icons are close-up body parts, never a whole person** (4 Oct). Ollie rejected a full-figure side bend: "an entire man fitting in a very small frame when every other icon is a part of the human body". Flexibility is a close-up of hands flat on the ground beside feet on the ground (toe touch). Never a symbol: Ollie rejected a spring and a bow on 4 Oct.
- **Rewards must look special.** A coloured border is not a design. He wants richer treatments, such as a sheen across a row and a personal-best rosette.

**Why:** these came from his direct comments on concepts. Re-proposing them wastes his review time.
**How to apply:** check this list before proposing Ironroad features or reward UI. Related: [[world-stays-closed-until-3d]], [[visual-parity-with-approved-prototype]].

- **Rejected 4 Oct 2026:** the trophy room concept, with all-time totals and a skillcape shelf on a new Challenges tab. Ollie: "I don't like the trophy room, so let's just scrap this idea entirely." Never propose it again. Skillcapes as items are not ruled out by this.

- **5 Oct 2026:** "The only thing that pauses decay is pressing the pause button in the settings menu, and that closes the curtains." No item, shake or bonus ever pauses decay.
- **5 Oct 2026:** the visitor notice board goes ahead, with a permanent Visitors tab on Challenges that stands bare between visits. This replaces the 30 Sep "absent visitor takes no permanent space" direction (Ollie: "We can change on that").

Later rulings:
- Energy is one shared pool: no heavy cross-day penalty without per-muscle tracking, so a split week is not punished. With Sleep recovery off assume an 8-hour night (14 Oct).
- Never hold back levels, XP or loot waiting for Energy; score from the cached reading and reconcile in the background without lowering a shown level (5 Oct).
- A setup code may travel by link or QR. The Map tab stays visible but locked (4 Oct). Feedback on round 2 of the welcome frames (#314) is still unknown; don't guess round 3.
- Kinetics pouch drawn large beside its count, never a dark box behind inventory numbers. Offer one recommendation, at most two choices (14 Oct).
