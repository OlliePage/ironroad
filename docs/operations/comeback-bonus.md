# Switching on the comeback bonus

The first session back after seven days or more without one earns double XP. The rule is in
`ironroad-app-spec.md`, under "Bonus XP events". It is built and switched off:
`IRONROAD_COMEBACK_BONUS` is `"false"` in `fly.toml`.

A doubled session says "Comeback bonus" and "2× XP" wherever a bonus weekend is named: on the
result, in the Log, on the workout's page and on the receipt of a run, ride or swim, whose sum has a
line for it too. The Watch names it on the result, the workout's page and the receipt. A planned
session that would be doubled says "Includes a comeback bonus, 2× XP." The picker shows each
session's own XP, and the plan adds the double once. No line says how long the break was, no
notification is sent and Home shows nothing.

## Before you switch it on

1. The live server has these lines. The server puts the bonus in an activity's sum, the line on the
   plan and the figures in the picker.
2. Ollie's iPhone and Watch both run a build with these lines, and so does anyone else playing by
   then. An older build shows the doubled XP without a reason, and a doubled run, ride or swim
   without its sum.
3. Ollie has said whether it should pay at most once every four weeks. The economy check of
   23 December ([the note](../analysis/2026-12-23-economy-rehearsal.md)) found that it barely
   moves anyone who takes a break now and then, but pays someone who trains every eighth day
   double every time.

The extra XP counts as earned, as a bonus weekend's does, so pets and the neglect bonus count it.
Claude settled that for Ollie (D47 in the
[decisions record](../product/2026-12-22-decisions-made-for-ollie.md)). It can be changed until the
first double. After that, a change would move figures people have already seen.

To see it pay first, use the QA server: the `IRONROAD_COMEBACK_BONUS` row in [the QA rig](qa-rig.md)
has the steps.

## Switch it on

Give it a small server release of its own.

1. In one pull request, set `IRONROAD_COMEBACK_BONUS = "true"` in `fly.toml`, and add this line to
   that day's entry in `Apps/Shared/releases.json`:

   > Come back after a week or more away and your first session earns double XP.

   Add the last point of this page to section 7 of the [production runbook](production-runbook.md)
   as well, because whoever goes back to an older server reads that and not this.
2. Ask Ollie for the deploy, then follow the runbook as for any other. This one has no migration.
3. After the next return, look at the session (**READ-ONLY**):

   ```sh
   read -rsp 'READ_API_KEY: ' ops_read_key; printf '\n'
   printf 'Authorization: %s\n' "$ops_read_key" \
     | curl -fsS --header @- https://ironroad.fly.dev/workouts \
     | jq '.workouts[:5][] | {title, totalXP, comeback}'
   unset ops_read_key
   ```

   The first session after the break has a `comeback` with `"multiplier": 2`. For the next one it is
   `null`. Then look at the same session on the iPhone and the Watch.

## What to expect afterwards

- Only a session that ends after the server first started with the switch on can be doubled. The
  break before it can have begun earlier. Sessions already scored keep the XP they have.
- Switching it off keeps every double already paid, with its lines, and stops new ones. Setting it
  back to `"false"` and deploying is all that takes.
- Switching it on again does not move that first start. A session scored while it was off stays at
  its normal XP for good.
- **After the first double, never run a server from before the December 2026 release**
  (`v82-comeback-source`). It does not know that the session was doubled, so the next time it works
  XP out again it pays that session once, and the player's total goes down.
