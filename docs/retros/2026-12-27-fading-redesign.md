# Retro: the fading redesign (27 December 2026)

## What was asked

Ollie wanted fading to start sooner, a setting for how fast it goes, and a clearer picture of it on every screen and in
the notices, so that it gives a reason to train. He approved the mock-ups and the one-week start the same day.

## Where it ended

Four parts, each merged and released on its own: the speeds (Server v45), the rust (build 3615), the Home panel and the
fall graph (Server v46, build 3617), and the results, notices, widgets and Watch (Server v47). The START buttons of the
drawings wait for the TRAIN tab, which another session is building.

## What went well

- A practice server with 20 days off and three real workouts showed faults that sample figures hid, such as the forge's
  title covering the first heading of the result.
- A new route in place of a new field kept every installed phone working.

## What went wrong, and what it cost

- **The project file.** It was made with plain `xcodegen`, which wrote the folder's name into it. Nothing failed until the
  release, which cost a second pull request. Use `scripts/regenerate-project.sh`, then `--check`, before merging.
- **A review recorded before it was done.** The last part's review was first marked clean without the diff being read. The real one
  found that the widget could call a past drop "today". Read the diff first, then record the result.
- **An empty view never starts its task.** The Watch's row stayed away until it was given a stack to live in. Only
  running it showed that.
- **A wait that matched something else.** It watched for a folder name that the practice server also used, and stood
  still for six minutes. Wait for a line in a log.
