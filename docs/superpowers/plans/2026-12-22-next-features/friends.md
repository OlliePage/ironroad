# Lane `friends`: friends see each other's levels, ranked on total level

> **Replaced on 28 December 2026.** Ollie decided that everybody with an account sees everybody else at once, with no
> codes, invitations or switch: [the decision](../../../product/2026-12-28-friends-everybody.md). Do not build from this.

Nodes: `sh-friends`, `sh-leaderboard`. Migration: the next free number, registered after `v86-accounts`. Off by default behind `IRONROAD_FRIENDS`, parsed like `DIARIES_ENABLED`; off answers 503 `friends_unavailable` and deletes nothing. Stop and report if your base lacks the `account` table (lane `accounts`) or `PlayerRoutes` (lane `who`).

Decisions: friends see total level and the skill grid, ranked on total level (`docs/product/2026-09-06-grill-session-decisions.md`, 26), "nothing else" (card `sh-friends`), in a small answer of their own, never `GET /skills` (`docs/superpowers/specs/2026-12-22-sign-in-design.md`, section 6). A drop stays silent (`ironroad-app-spec.md`, "On level-down").
Chosen here, each in one named place: always mutual; ranked on the current total; no Power level; each player types a private name for a friend; no directory or search.

1. **Storage.** `friendship`: `user_id` and `friend_id`, both referencing `account`; `link_id`, a random UUID the pair shares; `name`; `made_at`; `accepted_code`, on the accepter's row only. One row each way, written and deleted together. `friend_invitation`: `code`, `user_id`, `request_id` (unique per user), `name`, `made_at`, `expires_at`. Names are 1 to 40 Unicode scalars, as SQLite counts them. Both tables are `.account` in `AccountTableManifest`; exports hide both code columns.
2. **Reading.** One function alone returns another player's levels: one read transaction, open accounts only, the caller included. Take each player's levels as `GET /skills` shows them, with the `liveDecay` choice `SQLiteLampStore` makes. Send total level and skill-and-level pairs, skill as a string; no XP, progress, dates or account ids.
3. **Routes**, in a new `FriendRoutes.swift`, through `PlayerRoutes`. All answer with the whole `GET /friends` body: `you`, `friends`, `invitations`.
   - `POST /friends/invitations` `{requestID, name}`: a repeat returns the same one, a changed name is 409. The code is eight random characters of `BCDFGHJKMNPQRSTVWXYZ23456789`, lasts 14 days, 20 open at most. `DELETE /friends/invitations/{requestID}` cancels.
   - `POST /friends/accept` `{code, name}`: unknown, used, expired, cancelled and closed-account codes get one identical 404; your own is 409; already friends, or a repeat after a lost answer, is 200.
   - `PUT /friends/{linkID}` `{name}` renames; `DELETE` ends it and may be repeated.

   Never log a name, a code or two players' ids together.
4. **Ending.** Either side's removal ends it for both, keeps no record and tells nobody. A closed account leaves every list. An erase (immediate, D7) also takes the rows others hold about that player, names included: let `SQLiteAccountErasure` allow and count exactly those, as with `deliveriesOfOthers`. Clear expired invitations on any write and in `AccountUpkeepService`. A restored backup must not revive an ended friendship: make `account-sign-out --all --unlink` empty both tables, or return runbook text if it is missing.
5. **`Apps/Shared/Orchestration/FriendsPresentation.swift`**, so a Mac session only draws: ranked rows with "You", equal totals sharing a place (1, 2, 2, 4), you first, then A to Z; a friend's grid in `Skill.allCases` order; codes shown `K7QF-2MXD`, typed in any case or spacing; what each side will see, said before inviting or accepting; removal, empty and error words; a made-up preview. A lower level just shows lower.
6. **Return** wording for the privacy policy, audit and `HANDOVER.md` (the one read that crosses accounts).

Tests: a third player never appears; two people using one code at once; both inviting each other; the last second of day 14; exact JSON keys; totals equal to `GET /skills`, live decay on and off, before and after a drop; a real friendship in `AccountDataFixture`, whose filler would befriend an account with itself; an erase that changes nothing else of the friend's, and one forced to fail (`fileBytes` searches the file for "friend", now in your table names); an acceptance racing a closure; captured logs; an unknown sixteenth skill.

## Rulings (made for Ollie by Claude; they settle the open points, and Ollie may overrule any of them later)
- Every recommendation below is adopted. `IRONROAD_FRIENDS` is off by default because the privacy policy must change and every player must agree first.
- Is a friendship always mutual? (open question 20) **Yes. Both see each other, or neither does.** (The go-friends card says "their grid on your phone and yours on theirs", and the sign-in design says friends see each other's levels. Nobody can then watch someone who cannot see them back.)
- What name does a friend see? (open question 20) **None is handed out. Each player types their own name for a friend when inviting or accepting, and only they ever see it.** (The server holds no players' names, the design chose not to ask Apple for one, and the owner's label for an account is only for the commands. Nothing one player writes reaches another, so there is nothing to moderate. A name each player picks for themself can be added later as the starting value.)
- Do friends see Power level as well as total level? (open question 20) **No.** (The card says "nothing else", and two big numbers beside a ranking blur which one counts. The app can work Power out from the same fifteen levels later, with no server change.)
- Does the ranking use the current total level, which can fall, or the highest ever reached? (open question 21) **The current total level.** (It is the number the friend sees on their own Skills tab, and the sum of the fifteen levels shown beside it. Decision 12 says something that can only go up stops carrying information. Nothing is stored, so changing to the highest later loses nothing.)
- How does one player invite another? **With an eight-character code they send themselves. It works once, runs out after 14 days, and a player can have 20 open at most.** (There is no list of players to search, so nobody can find out who else plays. This is not the invite code the owner ruled out for signing in: it opens nothing, and only works for someone already let in. The 14 days and the 20 are borrowed from the sign-in design's waiting list. Eight characters is my number; it makes guessing hopeless even at the design's limit of 300 requests a minute.)
- How are equal totals shown? **They share a place: 1, 2, 2, 4. Inside a tie you come first, then names run A to Z.** (Nothing is on record. Breaking a tie on XP would give away more than the total level and grid.)
- Is anyone told when a friend accepts, overtakes them or drops? **No notices at first. The list shows it the next time it is opened.** (The owner ruled that a drop stays silent, and a new kind of notification would need its own switch.)
- Does a friend who has signed out or stopped playing stay on the list? **Yes, until someone removes them or their account is closed.** (The design keeps a signed-out player's progress and waits for them (its choice 6), and a friend who vanished would look as if they had removed you.)
- After a backup is restored, do friendships come back? **No. Both tables are emptied and friends invite each other again.** (A restored copy cannot know which friendships have ended since it was made. Showing someone's levels to a person they had removed is worse than a few minutes of inviting again, and the restore steps already make everyone sign in again.)
- Where does the phone open the friends page? **From the Total level line at the foot of the phone's Skills tab, shown only once the server has answered.** (That is the number friends are ranked on, and it needs no new tab.)
- Report each of these under `decisions_applied`, so they can go on the decisions page.

## Decisions already on record, with their sources
- A player sees a friend's total level and skill grid, and friends are ranked among themselves on total level. (docs/product/2026-09-06-grill-session-decisions.md:262, decision 26. Line 525 lists ranking on total level as an accepted risk.)
- The friend graph is invite, accept and remove. The read is total level and the fifteen-tile grid, nothing else. (docs/roadmap/tech-tree.json, card sh-friends)
- Friends sign in with Apple, not with an invite code, and only people the owner lets in can play. So a friend code must never let anyone in. (docs/product/2026-12-22-owner-answers.md, answer 1; docs/product/2026-12-22-decisions-made-for-ollie.md, D6)
- Friends get a small answer of their own, not GET /skills, which also carries the wallet and the decay forecast. (docs/superpowers/specs/2026-12-22-sign-in-design.md:582, section 6)
- A level drop sends no notice. The owner said this about a player's own levels; the brief applies it to friends too. (Since 29 December 2026 a player's own lost level has a page in the app; friends are still told nothing.) (ironroad-app-spec.md:344, the owner's answer (e) of 24 September 2026)
- An erase is immediate. The server's own snapshots go after 14 days and hand-made copies within 30. (docs/product/2026-12-22-decisions-made-for-ollie.md, D7)
- The privacy policy changes, and every player is told, before friends can see each other's levels. (docs/product/2026-12-22-privacy-policy.md:134, :135 and :161)
- The grid keeps its fixed order of fifteen tiles. (ironroad-app-spec.md:825)
- AI assistants never see friends' records, so building and testing use made-up players only. (docs/product/2026-12-22-decisions-made-for-ollie.md, D9)

## What already exists (from the scout, read only: check it)
Nothing for friends exists: searching Sources, Apps and Tests for "friend" finds only a test account's id and unrelated words. Paths here are relative to /home/user/ironroad.

What the piece builds on:
- Total level: Sources/IronroadCore/HeadlineNumbers.swift:11, used by Sources/IronroadServer/SkillsResponse.swift:39.
- The two ways GET /skills works out a player's levels (Sources/IronroadServer/WebhookRouter.swift:234): readTotals (Sources/IronroadPersistence/SQLiteStores.swift:1187) and readDecayedTotals (Sources/IronroadPersistence/SQLiteDecayDigestStore.swift:114). The lamp store already picks the one the phone was shown (Sources/IronroadPersistence/SQLiteLampStore.swift:73, switched at SQLiteStoreSet.swift:156).
- The table list, export and erase: Sources/IronroadPersistence/AccountTableManifest.swift:51 and SQLiteAccountErasure.swift. The erase refuses if another account's row counts change (line 153), with one exception today, deliveriesOfOthers (lines 31, 91 and 119).
- The skill tile a Mac session can reuse: Apps/iOS/PhoneSkillGridScreen.swift:81.

Built, and on master since: PlayerRoutes and Caller (Sources/IronroadServer/PlayerRoutes.swift), and the account table (v86).

## What a Mac still has to do afterwards (list it in your notes, corrected if you changed anything)
- Apps/Shared/FriendsClient.swift (new): calls the six routes, ignores fields it does not know, and keeps no copy on disk.
- Apps/iOS/PhoneFriendsScreen.swift (new): the ranked list, a friend's grid, invite (a share sheet with the code as plain text), accept, rename and remove, all drawn from FriendsPresentation. The grid can reuse PhoneSkillTile (Apps/iOS/PhoneSkillGridScreen.swift:81), with zeros for everything but the level.
- One link on the Total level line (Apps/iOS/PhoneSkillGridScreen.swift:57), shown only after GET /friends has answered 200, so an older server or a closed switch shows nothing.
- Clear the page when the player signs out or the account changes (sign-in design, step 14).
- Apps/iOS/PrivacyInfo.xcprivacy for the friends list, then scripts/regenerate-project.sh, because new shared files have to join the Xcode project.
- A look on a real iPhone with two made-up players on the test server, which needs lane qasignin.
