# Ironroad Watch review

Open [the interactive gallery](index.html) for the shared iPhone tabs on Watch:
Home, Skills, Adventure Log, Quests, Inventory, Worn Equipment and Settings.
Results and read-only Energy add two vertically slotted cells to the original
honeycomb. The fixed Centre control returns the panned launcher to Home.
Quests reflects the iPhone's current locked state. Inventory and Worn Equipment
share the real `/equipment` read; equipment changes remain on iPhone.

Connection setup belongs to iPhone. The paired Watch receives the saved
connection automatically and performs its own workout reads. Settings provides
read-only connection status, sync retry and the platform's notification controls.
The gallery no longer presents manual Watch setup or Journey.

The source checkpoint is `56ddab9`, with the Watch code qualified by the signed
72-test / 6-suite GREEN run on 9 September 2026
(`/tmp/ironroad-watch-phone-parity-watch-green.log`, 17.039 seconds). All native
images in this gallery were replaced with captures of that parity build.
There are no retained historical workout/result images presented as current.

Native proof used the paired 40 mm Watch Simulator and an isolated local HTTPS
QA server. Saving the connection through the actual iPhone Settings automatically
updated the Watch without Watch entry. The companion was then shut down: a real
Adventure Log Refresh and app relaunch advanced the saved read timestamps and
retained total level 151. `dashboard-relaunch.png` records that 19:22 checkpoint;
the remaining native captures follow at 19:23–19:33 with the phone still shut
down. These are not live Fly data or physical-device/APNs evidence.

Every shared tab and both secondary destinations opened through the honeycomb
and returned using native Back. Initial centring, diagonal pan and the fixed
Centre control are captured. First Inventory and Worn Equipment entry each
loaded the real zero-item server state without pressing Refresh; the accepted
empty equipment cache was persisted. Home's latest workout opened its detail
and actual View result action, which displayed the canonical Chest level 16 and
Back level 29 messages. The server then reported that event as read, with zero
unread results and total level 151.

All PNGs are unmodified. `components-*.png` render real workout components at
162/198 pt and accessibility text size. `dashboard-large-text.png` shows all nine
current destinations. `equipment-components-*.png` renders the actual owned-item
detail, including known catalog artwork and effects, using synthetic ownership
and dates. Those are component renders, not native 46 mm or larger-text traversal
proof. The standalone inventory ImageRenderer output is omitted because a link
outside its native navigation context appears disabled; actual native gear
screens provide navigation evidence. Compact native-scroll ImageRenderer
outputs and old manual connection-form exports are also omitted.

Source and verification records:
[phone parity work order](../../../docs/superpowers/plans/2026-09-09-watch-phone-parity.md),
[dashboard work order](../../../docs/superpowers/plans/2026-09-09-watch-workout-dashboard.md),
[material work order](../../../docs/superpowers/plans/2026-09-09-watch-workout-style.md),
[release record](../../../docs/operations/2026-09-09-workout-slice-release.md).
The [concept images](../../concepts/watch-native/README.md) guide the charcoal
materials and bundled pixel art; the established slotted geometry remains shared.
