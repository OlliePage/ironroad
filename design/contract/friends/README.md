# Everybody who plays: the drawing

`friends.jpg` shows the four screens as they are to be built, at twice the size of an iPhone 17 Pro's: Skills, the
ranked list, one player's levels, and the name asked for once. The players in it are made up.

**Who agreed it.** Ollie saw the first drawing on 28 December 2026, with invitations and codes, and decided that
"everyone who has an account should immediately show up in that friends list or the leaderboard" (as passed on by the session
that leads the work; the whole of it is in [the decision](../../../docs/product/2026-12-28-friends-everybody.md)). The
lead approved the first drawing on Ollie's "you can decide and ship". This one is that drawing without the
invitations and codes, and with the page for the name. **It was sent to Ollie at 00:08
on 29 December 2026; no answer to it yet.**

## What must be there

- **Skills:** the total level under the fifteen skills has a chevron, and opens the list.
- **The list:** Back; "Total level"; a row for each player with their place, name and total level. The player's own row
  says "You", is lit, and has no chevron. Equal totals share a place. Somebody with no name yet is "New player". Under the
  heading, only when it is so: "Morgan passed you" since the list was last opened.
- **A player's levels:** the same Back; their name; the fifteen skills, each with one number and no progress; their
  total level. Nothing else.
- **Your name:** what others will see, the name, SAVE and "Not now". It comes before the list, for whoever has no name.

On an iPad the list and the levels stand side by side, and a narrow window shows the iPhone's page. The name is also in
the welcome and in Settings, Your name. Neither those nor the iPad is drawn here.

To photograph the real screens, open a DEBUG app with `--ironroad-open=skills/friends`, and `/player`, `/name`, `/passed`,
`/alone` or `/failed` after it (`FriendsSamples.swift`).
