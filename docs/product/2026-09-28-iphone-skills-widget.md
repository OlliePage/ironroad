# iPhone skills widgets

Ollie approved the medium widget on 28 September 2026, then requested a large
widget with the character on the left and skills on the right. Roadmap: `sh-widget`.

The medium widget shows total level and the five lowest current skills, with
ties kept in the fixed skill order. The large widget places the illustrated
character on the left, total level above, and skills on the right.
[ASSUMPTION] The large layout shows all fifteen skills; an optional owner question
is pending. This is a layout default, not a new progression rule.

Use the existing skill icons, game font and stone/bronze colours. Levels come from the same validated server payload used by the phone; total
level uses the phone's existing sum of those fifteen current levels.
Missing data shows an empty state rather than sample levels. A saved reading
shows its update time and a stale state. Tapping either widget opens Skills.

The phone publishes an account-scoped snapshot through supported shared
storage. The extension receives display data only, without credentials or raw
Health information. Account changes and disconnects clear the prior snapshot;
a late response from the old account must not restore it. Failed refreshes may
retain the current account's last reading, labelled with its original date.

The large widget uses the existing illustrated character portraits shared with
Watch Home. No equipped weapon selects the unarmed portrait; exactly the
Ironbound Barbell selects its matching portrait. Missing or unsupported equipment
shows an unavailable state. These illustrations do not claim to represent live
body growth or every outfit; that renderer remains a separate roadmap item.
The portrait and skills must belong to the same active account.

As requested on 30 September, the last validated portrait remains visible while
the app is closed, including after the one-hour stale boundary. Age changes the
saved-reading label, not the appearance. A new accepted equipment reading replaces
the portrait; account changes and disconnects still revoke it.

Verification covers stable lowest-skill selection, malformed or missing data,
account switches and late responses, equipment matching, stale readings, deep
links, both widget sizes, narrow layouts and accessibility sizes. Native renders
and a build establish implementation evidence; signed installation and physical
Home Screen refresh remain separate device acceptance.
