# Rook after a workout

This change builds on the workout match. Review the [sequence](../specs/2026-12-30-rook-finish.md) separately from funded stakes.

- [x] Freeze the score over the original schedule and test edits, omission, draft recovery and result decoding.
- [x] Save a local summary alongside the pending workout and keep it in the same account after acceptance.
- [x] Put XP and the forge before Rook. Keep the chest after the result.
- [x] Use a previous result and the player’s reply to inform a later line. Test suppression and repeated calls.
- [x] Check the iOS and Watch screen types and artwork pipeline.
- [x] Verify the phone journey, including a reply and the next encounter, and the Watch route with controlled practice inputs.
- [ ] Check interruption, replay and late arrival on the same account, plus a different account and identical workout key.
- [ ] Check narrow phone, landscape iPad and Watch layouts before rollout.

### Phone evidence

The native iPhone journey and the claimed-result tests passed at `6eaead141` in an isolated Debug export. The practice history produced 13,118 XP, three forged Kinetics, 1,118 carried XP and a 195 XP win. Choosing Hum it back changed the next invitation. The second week ended in a loss. The notification tests included interruption and reopening. No transfers or live accounts were involved. The Watch receipt work at `217b3fff0` passed a separate SDK check.

The Watch practice route also passed at `6eaead141`. Its workout fixture exercised the comparison result. The later Watch receipt still needs a captured funded result. After device review, the phone gained denser XP rows, a final forge frame with wallet and carry, and a taller conversation with its location. The updated phone passed the SDK and artwork checks. Visual comparison of these revisions is pending.
