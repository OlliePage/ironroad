# Rook workout wagers

**Off by default.** Production does not supply a wager store to `ServerComposition.build`.
The workout and rowing comparison pilot needs none of this. This branch adds no switch
in the app, no live funding and no release number.

## Contract

Use the owner's app write key for offers and decisions. A Watch key cannot authorise
a stake. Use the read key for recovery. Dates use `APIJSONCoding` in UTC.

1. Before logging a set, send `POST /train/rook/offer` with `RookOfferRequest`. Use
   the lowercase UUID of the draft and its saved routine ID. The server loads its
   own routine and freezes the figures and ordered working sets. A retry returns
   the existing offer. One outstanding offer or accepted match is allowed per owner.
2. Show both possible balance changes. Only explicit acceptance sends
   `POST /train/rook/decision` with the returned ID and `accept: true`.
   A decline ends the offer. Unanswered offers expire in five minutes. A missing
   or unavailable offer leaves ordinary training available.
3. Bind each accepted `sets` offset to the corresponding original row UUID in the
   draft. Keep this map through edits and recovery. Send `rookSlots` in
   `POST /train/workouts` parallel to the flattened submitted sets. Each entry
   is an original global offset or -1 for a warm-up, substitution or extra set.
   Omitted slots score zero. Duplicate and mismatched offsets are rejected.
   Reserve the key for accepted sessions on a compatible server.
4. Read `GET /train/rook/:workoutID` with the original unprefixed UUID. Display
   ordinary XP and forging first. Only a settled receipt shows the subsequent
   transfer. Positive means Rook paid the player. Stake and transfer amounts are
   whole Kinetics. The four balance snapshots are thousandths.

## Accounting and expiry

A stake is a reservation against the current balance. The shop and repairs check
the unreserved portion. Rook has no other spending path. His balance starts at zero.
Only the server can run a scored practice session, once per stable practice UUID.
Each finished match also banks his own XP at the standard rate with full carry.

An accepted session with no submission expires after 24 hours with no transfer.
A timely recorded workout keeps both reservations through delayed scoring.
The terminal XP writer forges the player's normal award, prices both scheduled
logs against the same frozen figures, forges Rook's XP and records one signed
movement shared by both wallets. The contest rounds total XP once on each side.
It excludes extras and later changes to the scoring context. A draw releases
both stakes. A missing personal forge or a balance correction that breaks funding
voids the wager. A settled transfer stands on XP replay or workout deletion.
Deletion clears workout detail and keeps the accounting key. A submitted match
awaiting a result cannot be deleted. Account erasure includes both tables.

## Before activation

- Validate the provisional 40/50/60 bands against held-out histories. They use
  recent decisive results. They have not been calibrated to individual players.
- Connect stable practice events to Rook's progression. No scheduler runs here.
- Agree the rule for abandoning a revealed match before submitting a workout.
  Expiry currently releases both stakes, so a player could wait out a poor draw.
- Confirm how clients recover and retry when a submitted workout cannot finalise.
  A pending accepted workout intentionally keeps its reservation until finalisation.
- Validate the app's binding of stable row IDs. The server checks the declared
  slot map against the frozen schedule. A self-reported log cannot prove which
  physical set was performed or when the first rep happened.
- Check the complete release on a copy of the real database, including account
  export, erasure, supported client versions and a rollback with open reservations.
