# Everybody with an account sees everybody else

Decided 28 December 2026. Cards `sh-friends` and `sh-leaderboard`. It replaces the
[plan of 22 December](../superpowers/plans/2026-12-22-next-features/friends.md), with its codes and invitations.

## What Ollie said

At 23:35 on 28 December 2026, as passed on by the session that leads the work, after seeing a drawing with
invitations and codes:

> It should be turned on as a feature, and then it's just a question of when someone comes in, then they immediately
> show there. And in the beginning, it's only going to be my friends anyway, so everyone who has an account should
> immediately show up in that friends list or the leaderboard.

**29 December 2026:** Ollie has decided that signing in with Apple makes the account (`pl-open-sign-up`). Once that is
switched on, whoever can install the app is in this list, and sees Ollie's name and levels in it. Asked that
day whether everybody who joins may see everybody else's name and levels, Ollie said yes. TestFlight's invitations are
then the only gate. Before the app can be had without one, who sees whom has to be decided again.

## What follows from it

- **Everybody at once.** The moment Ollie lets somebody in, they and everybody else see each other. Nobody invites,
  accepts or removes anybody. Letting a person in is the only gate, and Ollie holds it.
- **No switch.** It is on from the release that carries it. The way back is the release before.
- **From 1 January 2027** everyone sees each player's chosen name, total level, fifteen skill levels and current
  equipment. The same rule applies to existing and new accounts. There is no sharing switch.
- **Only worn items appear.** Friends receives the slot and catalogue identifier for each equipped item.
  The rest of the bag, workouts, weight, place, dates, XP, progress, email address and account id stay private.
- **Only your rival appears in your list.** The app loads that rival separately for the signed-in player.
- **Who counts as everybody:** each account that is not closed. Somebody waiting to be let in has no account yet. Somebody
  signed out still shows. A closed or deleted account is gone from the next read.
- **Ranked on the total level now,** as Skills shows it, so it can fall. Equal totals share a place: 1, 2, 2, 4. In a tie
  the player comes first, then the names run A to Z.

- **Being passed is said,** also Ollie's wish that night, as passed on by the lead. The next time the list is opened it says
  "Morgan passed you". The iPhone or iPad works that out from the order it showed last, which it keeps by name. There is no
  notification.

## Decided by the builders, for Ollie to overrule

- **Each player chooses their own name.** The welcome asks for it. Whoever put that off, and Ollie, whose account is
  older than the welcome, are asked the first time they open the list. Settings, Your name, changes it.
- **Until then they show as "New player",** so that they are there at once.
- **Ollie's own label for an account,** typed when letting somebody in, is never shown to another player. The player it
  is about is offered it once, to accept or type over.
- **A name is one line of up to 40 letters.** An @ is refused, so nobody shows an email address by mistake. Two players
  may use the same name.
- **A list that cannot be read again stays on the page,** with a line that says it is the last one. It is kept only
  while the app is open.
- **"Passed you" is said once,** for as long as the list stays open, and by each device for itself. Somebody who joins with
  more levels has passed nobody. Somebody who changed their name in between is not mentioned.
- **A place lost is said too,** under that line, for as long: "3rd, was 2nd". It also counts somebody who joined with more
  levels, for the player stands lower either way. The last place is shown like any other
  ([No soft landings](2026-12-28-no-soft-landings.md), 29 December 2026).
- **Nothing else is said** when somebody joins, or drops, or is passed by the player.

## Where it is in the code

| What | Where |
|---|---|
| Who sees whom: the one rule | `SQLiteFriendStore.everybody(in:)` |
| What is told of a player | `FriendPayload` in `Sources/IronroadCore/Friends/Friends.swift` |
| `GET /friends`, `PUT /friends/name` | `game/sources/IronroadServer/FriendRoutes.swift` |
| The names (migration v103, table `player_name`) | `Sources/IronroadPersistence/Database.swift` |
| Order, places and words | `FriendsPresentation.swift` and `FriendsCopy.swift` in `Apps/Shared/Orchestration` |
| The pages | `Apps/iOS/Friends`, and `Apps/iOS/Pad/PadFriendsPage.swift` |
| The drawing | [`design/contract/friends`](../../design/contract/friends/README.md) |

If Ollie ever wants to choose who sees whom, `everybody(in:)` is the place to change.
