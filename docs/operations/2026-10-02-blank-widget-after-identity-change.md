# Blank Home Screen widget after the identity change — 2 October 2026

## What the owner saw

On 2 October the large Ironroad widget on the iPhone Home Screen showed as a
plain white card with no content, after installing the latest builds. The
widget's own empty state ("Open Ironroad to load your character") is dark, so a
white card means iOS drew nothing from the extension at all.

## Cause

Commit `ed0c32e` (30 September, "Fix initial TestFlight upload validation")
changed the skills widget extension's bundle identifier from
`uk.co.ollie.ironroad.widgets.skills` to `uk.co.ollie.ironroad.skillswidget`,
because Apple rejected build 3553's upload. iOS stores each placed widget
against the extension identifier and widget kind it was added from. Every widget
placed before that build still points at the old identifier, which no installed
extension now provides, so iOS keeps the slot and draws it blank. The app cannot
re-bind it; the widget's kind (`uk.co.ollie.ironroad.skills`) is unchanged, so a
newly added copy works.

No widget rendering code changed between the last confirmed-good observation
(30 September, source `b70bf976`, portrait visible across the hour boundary) and
the change of identifier. Assumption, not verified on the device in this
session: the blank card is the orphaned old widget rather than a new fault in
the extension. Re-adding the widget confirms or refutes this.

## Owner action

Long-press the blank widget, choose Remove Widget, then add "Character & skills"
again from the widget gallery (large size), and open Ironroad once so it
publishes a fresh snapshot. The 30 September release note already tells players
to do this.

## What changed so it cannot recur silently

- `scripts/tests/test_widget_identity.py` freezes the skills widget and Watch
  complication extension identifiers (in `project.yml` and the generated
  project) and their kind strings, and checks both install routes audit the same
  values. It runs in the TestFlight upload gate (`scripts/tests` discovery), so
  a build that would orphan placed widgets fails before it reaches Apple. A
  deliberate change must edit that file and add a player note.
- `scripts/update_apps.py` (the direct installer) previously did not check the
  skills widget at all. It now refuses to install a build whose widget is
  missing or carries a different identifier.

## Evidence

`python3 -B -m unittest discover -s scripts/tests`: 204 tests, all passed
(15 skipped, unchanged). The new guard was shown to fail when `project.yml`
was temporarily set back to the old identifier, then restored.
