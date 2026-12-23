# Celebration concepts, 3 October 2026

Concept art for one celebration system in three sizes and a welcome back after time away
(`nt-celebrations`; design in `docs/superpowers/specs/2026-10-03-celebrations-design.md`). Every
frame was generated with Codex's built-in image tool from the shipped pixel shell
(`design/reviews/2026-09-14-level-up-feedback/real-workout-banner-home.png`,
`design/reviews/2026-09-13-fitness-wiki-native/01-closed-world.png`), the approved traveller
(`design/style/character.png`) and, for the casket, the approved loot casket master. Each image's
exact prompt and references are in its `.prompt.txt`. They were proposals (AD-039). Ollie chose
between them on 3 and 4 October (AD-043) and again on 19 October (AD-046); the Verdict column holds
the latest word on each.

Start with the two review sheets: `sheet-celebration-sizes.png` and `sheet-welcome-back.png`.

| Frame | Size | What it shows | Verdict |
|---|---|---|---|
| `01-small-toast` | small | Two slim toasts under the top rail: "Chest +2,140 XP", "Equipped: Ironbound Barbell" | **Built** (PRs #417 and #419), in the app's own font |
| `02b-medium-level-up-banner` | medium | The existing parchment level-up banner with a filled gold ring and pixel rays | **Chosen and built** (PR #410): "Upgraded banner" |
| `02-medium-level-up` | medium | A framed parchment plate over a dimmed Home | **Rejected** on 4 October; it also has "a random golden ring" |
| `03-medium-casket` | medium | The approved painted casket inside the stone-and-bronze frame, items rising, TAKE ALL | **Built** (PR #417) with the approved casket |
| `04-large-ninety-nine` | large | Full-screen stage: the traveller with a gold cape, the pet, fireworks, "CHEST 99" | **Approved** on 19 October as the direction. Redraw first: the body at the account's real levels, equipped kit only, and whichever pet is equipped. Waits for the traveller's face |
| `05-welcome-back-away` | welcome back 1 | Night camp: embers, bedroll, traveller asleep, pet curled up | **Rejected** on 19 October: "we have iron door here for foreseeable future" |
| `06b-welcome-back-return-wordless` | welcome back 2 | The fire flares, the pet up first, the traveller reaching for the pack | **Rejected** on 19 October, for the same reason |
| `07b-welcome-back-road-wordless` | welcome back 3 | Fire kicked out, pack on, pet trotting ahead | **Rejected** on 19 October, for the same reason |
| `06-welcome-back-return` | welcome back 2 | As 06b with a "Welcome back" toast | **Rejected** on 4 October: wordless preferred |
| `07-welcome-back-road` | welcome back 3 | As 07b with a "WELCOME BACK / Quads 58 > 59" plate | **Rejected** on 4 October: wordless preferred |
| `08-watch-medium-level-up` | Watch medium | The level-up plate at Watch size | **Built** (PR #415) |

Known flaws to fix in final art: the traveller's face and build vary between frames; the pet is a
generic bulldog pup, not a designed skill pet; the shell's tab labels drift in case and spacing
from the real app; generated lettering must be replaced by the app's own font in any build.
