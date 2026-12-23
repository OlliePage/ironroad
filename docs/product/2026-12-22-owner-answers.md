# Ollie's answers of 22 December 2026

**Date:** 2026-12-22. **Status:** decision record, not a design document.

Ollie was shown six numbered suggestions, taken from
[the open questions](2026-12-22-questions-for-ollie.md), and asked whether to record them as his decisions
and build on them. His reply, in full: **"All as suggested"**. The quoted lines below are the exact words he
approved. Anything listed as still open was not part of what he saw, so it is not decided.

1. **"Friends sign in with Apple, not with an invite code."**
   Settles the sign-in method for `pl-auth`. It still needs its own technical design.
   *Still open:* who may register, how Ollie's existing record becomes his account, how long a sign-in lasts and
   how it is revoked (questions 16 to 24).

2. **"A beaten boss stays dead, and one kill reveals everything about it."**
   Confirms that a boss cannot be fought again (`2026-09-03-fights-monsters-and-loot.md`, "Bosses") and changes
   how bosses are revealed: what its warning moves mean and its full drop table now show after one kill, not five.
   Other creatures keep the existing steps. Built under `fi-bosses`.
   *Since settled by Claude (D14):* the Lowlands campfire stays where it is, two stops from the boss
   (question 39).

3. **"Whey Shake and Lump of Whey each drop 1 in 15, and Creatine Salts 1 in 40."**
   The missing odds for `it-mixing`. They come from the "Workouts (full-size)" column of the concept table, so they
   are the odds for a full-size session.
   *Since settled by Claude (S3 on the [decisions page](2026-12-22-decisions-made-for-ollie.md)):* mixing goes on with
   the release after December's, whose app build has the Drink button.

4. **"Junk sells for 0.25, 0.5 or 1 Kinetics by rarity, and gear for 2, 4 or 8. The shop charges four times that."**
   The numbers of Assumption A8, now confirmed in Kinetics for `wd-move-point-economy`. Stored in thousandths: 250,
   500 and 1,000 for junk, and 2,000, 4,000 and 8,000 for gear.
   *Still open:* which rarity or tier each item has where the catalogue does not say, whether walking is paid in
   Kinetics, and whether the wallet may go below zero (questions 34 and 35).

5. **"For the comeback bonus, gym sessions and recorded activities count as training; mindful minutes don't."**
   Settles what breaks the seven-day gap for `pr-comeback-neglect`.

6. **"The Preservation Potion stops dropping."**
   Follows the 3 October ruling that nothing pauses decay. Built under `it-potions`.
   Claude has since settled that the Bonus XP potion's "next session" means only a gym session (question 33,
   D12 on the [decisions page](2026-12-22-decisions-made-for-ollie.md)). Potions already in a bag were not
   mentioned, so they are left alone.
