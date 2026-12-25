# Lane `signinroutes`: signing in, signing out, and letting people in (sign-in steps 6 and 7)

Node: `pl-auth`. No migration expected. Design, adopted today and binding: `docs/superpowers/specs/2026-12-22-sign-in-design.md`. Where the design and this brief differ, the design wins; where the source has moved since the design was written, follow the source and report it. Read sections 1, 3, 5, 9, 10, 11 and 12 (steps 6 and 7). The note checker (step 5) and the key tables (steps 3 and 4) already exist; use them as they are.

**Step 6.** `POST /auth/apple/challenge`, `POST /auth/apple/sign-in` and `POST /auth/sign-out`, behind `IRONROAD_SIGN_IN`, with `IRONROAD_PUBLIC_URL` in `[env]` of both `fly` files, exactly as `Apps/Shared/ServerWorld.swift` has it, and a test that keeps the three equal. The fetch of Apple's keys is passed in by the executable that already has an HTTP client. The waiting list, its limits and its two words. Every answer is `no-store`, and no caller can learn which check failed.

**Step 7.** The commands `account-admit`, `account-link`, `account-refuse`, `account-sign-out` (with `--all` and `--unlink`) and `account-close`; the guided script `scripts/player_accounts.py`, built and tested like `scripts/grant_item.py`; `docs/operations/player-accounts.md` for an owner who is not a server engineer; and the restore steps in the production runbook. `owner` can be linked exactly once, and never by default to whoever signs in first.

Test the whole exchange with a local key pair and with the log captured. Then attack it: a relayed note, a lost answer, two devices at once, a full waiting list, a closed account, a restored backup, and every value of the switch.
Commit step 6 before you start step 7.
