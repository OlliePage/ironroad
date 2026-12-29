# Letting people in, and out again

How you, Ollie, decide who plays on your server. Everything here is done from
your Mac with one script, which asks you a question at a time and changes nothing
until you type `yes`:

```sh
python3 scripts/player_accounts.py
```

It needs Fly's own tool, signed in to your account, as `scripts/grant_item.py`
does. It first asks whether you mean the live server or the test one, and names it
again before it changes anything. The test server is for
[made-up people](dev-server.md#playing-as-somebody-made-up), and has to be deployed
once more before it can do this.

**Only you can play so far.** The live server lets you sign in and nobody else
(`IRONROAD_SIGN_IN` is `owner`). Anybody else who tries waits on the list. Friends
come later, as the
[sign-in design](../superpowers/specs/2026-12-22-sign-in-design.md) (section 12)
sets out.

An iPhone, an iPad and a Watch each sign in by themselves and stay signed in
together. A second iPhone takes over from the first, and so on for each kind.

## Somebody new wants to play

1. They install the app ([how a friend gets it](a-friend-comes-in.md)) and tap Sign in
   with Apple. Their phone shows two words, such as "amber otter".
2. They tell you the words. Ask them by a route you trust, such as a call. The
   words open nothing by themselves, but they are how you know whose request it
   is.
3. Run the script and choose `let-in`. It shows who plays and who is waiting,
   and asks for the words.
4. It asks whether this person already plays. For somebody new say no, and give
   them a name for your list, such as Sam. The app suggests it to them, once, as
   the name others see. Nobody else sees it unless they keep it.
   From then on they and everybody else who plays see each other's levels.
5. They tap Sign in with Apple again and they are in, with a record of their own.

A request is forgotten after 14 days, and they can ask again. Twenty people can
wait at once. If strangers have filled the list, `refuse` turns one away.

## You, or somebody who already plays

Say yes when it asks whether the person already plays, and give the id from the
list. Do this:

- **for yourself, the first time you sign in.** Your id is `owner`. Nobody becomes
  the owner by signing in first, so until you do this you are waiting like anyone
  else;
- when somebody has a new Apple Account. The script asks whether one is linked to
  them already; say yes, and the old one stops working;
- when somebody you closed comes back.

If you let a returning player in as somebody new by mistake, they get an empty
record and the old one is untouched. Choose `close` for the empty one, have them
sign in again, and link them to the old one.

## A phone is lost, or somebody should stop playing

| What happened | Choose | What it does |
|---|---|---|
| A lost phone, iPad or Watch | `sign-out` | All their devices stop working at once. They sign in again on the ones they still have. |
| Somebody should not play any more | `close` | They are signed out and cannot sign in again. Their record is kept. |
| Somebody wants their data gone | Nothing: they tap Delete my account in Settings, Connection. If they cannot sign in, `close`, then [erase it](account-data.md#erase) | Nothing is left but backups, for up to 30 days. |

Your own account cannot be closed. Signing yourself out does not switch off the
three shared keys that your phone uses today; those go when you have moved over
([how](production-runbook.md#retiring-the-three-shared-keys)).

## Putting a player's record right

The four repair commands in the [runbook](production-runbook.md) work on your
record. Add `--user` and the id from the list to work on somebody else's:
`rescore`, `reattribute` and `activity-correction`. `energy-reprice` goes the other
way: it re-prices everybody, and `--user` keeps it to one. An id nobody has is
refused, and nothing is changed.

The server's health report covers everybody. When a friend's figure is the worst
one, the note beside it gives their id. An iPhone of theirs that has gone quiet is
only a warning, so a friend on holiday never makes the server look broken.

## What each player costs

Choose `costs`. It gives, for a month, how much each player made the server work,
how much was sent to them and how much they have stored. Type in what Fly charged
for the month and it shares the amount out.

Read the shares as a way to divide the bill. The server is one small machine that
costs the same whether one person plays or ten, until it is too small for them.
The line that warns you of that is the last but one: how much of the time the
processor was busy. The server's own work, such as checking that it is healthy,
is counted apart and belongs to nobody.

Counting starts on the day the server that has this is deployed. There is nothing
for the time before.

## After restoring a backup

A backup brings back people who had left. Before a restored server goes back into
service, everyone has to be signed out and unlinked, and then matched to their
record again, you first. The steps are in
[section 7 of the runbook](production-runbook.md#bad-data-or-sqlite-corruption-is-proven).
