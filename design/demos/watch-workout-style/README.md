# Ironroad Watch review

Open [the interactive gallery](index.html) for the restored native honeycomb,
connection, history, result cards and sizing examples.

The compact launcher reuses the seven-cell slotted geometry from `320a2e5`.
Implementation source: `a1bbd36`; the isolated native Watch build is `cb088b6`.
The Test/Save screenshot is retained from the earlier, unchanged connection
form at `4b04815` (17:35); it is labelled as that checkpoint in the gallery. All PNGs are unaltered
screenshots or production-component exports. Native
captures use the 40 mm Watch Simulator with its iPhone companion shut down,
ordinary Watch-owned setup and real HTTPS reads against an isolated local QA
server. Recorded total level 151 and the workout’s per-skill final levels come
from that server. This is not live Fly data or physical-device/APNs evidence.

`dashboard.png`, `dashboard-panned.png`, `dashboard-recentred.png` and
`dashboard-relaunch.png` show launch, native pan, return and app relaunch.
Home, Stats and Journey captures are also retained. Connection screenshots keep
keys masked and the transient setup code cleared. The screenshot gallery omits
unsupported native-field and compact ScrollView ImageRenderer outputs.

`components-*.png` render real card components at 162/198 pt and large text;
`dashboard-large-text.png` shows all seven native launcher actions in the
larger-text layout. Those are component renders, not native accessibility-size
or 46 mm traversal proof.

Source review and exact test/build evidence:
[dashboard work order](../../../docs/superpowers/plans/2026-09-09-watch-workout-dashboard.md),
[material work order](../../../docs/superpowers/plans/2026-09-09-watch-workout-style.md),
[release record](../../../docs/operations/2026-09-09-workout-slice-release.md).
The newer [concept images](../../concepts/watch-native/README.md) refine materials;
they do not replace the established honeycomb geometry.
