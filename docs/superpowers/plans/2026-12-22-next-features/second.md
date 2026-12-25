# Lane `second`: the game is right for a second player (sign-in steps 18, 19 and 20)

Node: `pl-auth`. No migration expected. Design, adopted today and binding: `docs/superpowers/specs/2026-12-22-sign-in-design.md`. Where the design and this brief differ, the design wins; where the source has moved since the design was written, follow the source and report it. Read section 6 in full and steps 18 to 20 in section 12. The `account` table exists.

**Step 18, safe data.** Only `owner` falls back to `BODY_MASS_KG`; custom exercises of one player never show in another's lists; only `owner` may refresh the forecast's routine library until each player has their own Hevy key; the same Health sample sent under two accounts answers 409 from both routes and never moves anything. Nothing changes for `owner`: prove it with tests that fail if it does.
**Step 19, background work.** Decay and the weekly digest, bonus weekend notices, forecast nudges and activity settlement each read the open accounts and do them in turn; one player's failure is logged and does not stop the next; the Energy sweep pages past rows that keep failing.
**Step 20, reports and commands.** The health report measures every player and reports the worst, and still answers for `owner` alone exactly as today when there is one player. `rescore`, `reattribute`, `energy-reprice` and `activity-correction` gain `--user`, default `owner`.

Line numbers in the design are from an older commit. Search for any place it missed: anything that assumes one player and is not in its list goes in your report. Three commits, one per step.
