# The comeback bonus

The first session back after seven days or more without one earns double XP, at most once every
four weeks. The rule is in `ironroad-app-spec.md`, under "Bonus XP events". It goes live with the
[release after December's](2026-12-22-release-after-december.md): `IRONROAD_COMEBACK_BONUS` is
`"true"` in `game/deploy/fly.toml`.

A doubled session says "Comeback bonus" and "2× XP" wherever a bonus weekend is named: on the
result, in the Log, on the workout's page and on the receipt of a run, ride or swim, whose sum has a
line for it too. The Watch names it on the result, the workout's page and the receipt. A planned
session that would be doubled says "Includes a comeback bonus, 2× XP." The picker shows each
session's own XP, and the plan adds the double once. No line says how long the break was, no
notification is sent and Home shows nothing.

## Why at most once every four weeks

Without a limit, someone who trains every eighth day would be paid double every time, which is more
XP a month than training every seventh day. The
[economy check](../analysis/2026-12-23-economy-rehearsal.md) found it. The four weeks run from the
start of one doubled session to the start of the next. A workout that arrives late, from before a
double already paid, has to keep the same distance. A return inside the four weeks earns its normal
XP, and the plan doesn't promise more.

Claude set the limit, and settled that the extra XP counts as earned, as a bonus weekend's does, so
pets and the neglect bonus count it (S1 and D47 in the
[decisions record](../product/2026-12-22-decisions-made-for-ollie.md)). Ollie can change either
until the first double is paid. After that, a change would move figures people have already seen.

To see it pay first, use the QA server: the `IRONROAD_COMEBACK_BONUS` row in [the QA rig](qa-rig.md)
has the steps.

## After the first return

An iPhone or Watch that has not updated yet shows the doubled XP without a reason, and a doubled
run, ride or swim without its sum. So look once both have the new build (**READ-ONLY**):

```sh
read -rsp 'READ_API_KEY: ' ops_read_key; printf '\n'
printf 'Authorization: %s\n' "$ops_read_key" \
  | curl -fsS --header @- https://ironroad.fly.dev/workouts \
  | jq '.workouts[:5][] | {title, totalXP, comeback}'
unset ops_read_key
```

The first session after the break has a `comeback` with `"multiplier": 2`. For the next one it is
`null`. Then look at the same session on the iPhone and the Watch.

## What to expect

- Only a session that ends after the server first started with the switch on can be doubled. The
  break before it can have begun earlier. Sessions already scored keep the XP they have.
- Switching it off keeps every double already paid, with its lines, and stops new ones. Setting it
  back to `"false"` and deploying is all that takes.
- Switching it on again does not move that first start. A session scored while it was off stays at
  its normal XP for good.
- **After the first double, never run a server from before the December 2026 release**
  (`v82-comeback-source`). It does not know that the session was doubled, so the next time it works
  XP out again it pays that session once, and the player's total goes down.
