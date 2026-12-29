# Decay warnings switched on: Server v43, 27 December 2026

**On for players since 14:25:02 UTC.** Server v43 is the image of v42 (`rehearsed-aaac3c57e0ba`) with one setting added,
`DECAY_DIGEST_ENABLED = "true"`. No migration ran, and no app build was needed. Ollie asked for it on 27 December 2026:
"Switch them on".

## What a player gets

- A skill that will drop a level within 48 hours carries an arrow.
- At most one notice in seven days names those skills. The Decay warnings switch in Settings stops it.
- Levels are shown with decay worked out to the minute, and a lamp pays by the level shown. Before, both waited for the
  nightly run.

## Rehearsal (`decayon`)

Run on a copy of the live data (snapshot `vs_P2NZjagm5662UPyQkqN1`, 14:15:03 UTC), with push off:

- With the switch on, all 15 levels and all earned XP are the same as with it off.
- Of the daily decay rows that the live server had written, none for a finished day changed.
- One notice was written: "Back and Conditioning are fading". Both are due to drop by Tuesday.
- Switched off again on the same copy, the server starts, answers and stops cleanly.
- The exact v42 image, offline in Docker, starts with the switch on, writes the same notice and stops cleanly.

**A trap for the next person.** The boot check's settings hold a made-up `BODY_MASS_KG` of 80. The live view re-scores
lifts with it, so the first try showed ten skills with too much XP and eight a level too high. With the body mass that the
copy's own workouts recorded, the difference is nil. Do that before comparing XP on a copy. Since 29 December 2026 the
boot check does it itself: it takes the body mass from the copy.

The rehearsal began on v41. v42 went live at 14:14:39 while it ran; a check of the live version just before the deploy
caught that, and everything was run again on v42.

## Checks on the live server

- `/health` answers 200; `/skills`, `/equipment` and `/energy/reading` answer 401 without a key.
- The Machine has every setting of the rehearsed `fly.toml`, and the log shows no error from the server.
- Apple accepted one notice for the iPhone and one for the Watch at 14:25:06 UTC.

Not checked: the arrow and the notice on a real phone or Watch, and `/skills` on the live server with a key.

## Turning it off

Set `DECAY_DIGEST_ENABLED = "false"` in `fly.toml` and deploy the image that is live. Notices already in the inbox stay,
and no XP changes. The snapshot from just before the change is `vs_jJ2a1gQKpvvJUlV3y9VxY` (14:24:23 UTC).
