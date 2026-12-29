# Practice library

These routines and exercises are made up. They fill the practice server, so that
Train can be tried with nobody watching, and the XP Forecast's demo screens.
Real captures live in `tools/qa/fixtures/`; nothing here is an expected answer for scoring.

- `routines.json`: the body of `PUT /dev/hevy/routines`
- `short-rests.json` and `holds.json`: one routine each in place of those, for `--routines` of `tools/qa/check_train.py`;
  its `journeys` command sends each to the test that needs it
- `exercise-templates.json`: the body of `PUT /dev/hevy/exercise-templates`

`XPForecastDemoFixtureTests` computes the demo screens from both files, so a change
here means regenerating those (the command is at the top of that test).
