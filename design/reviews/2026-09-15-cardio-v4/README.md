# Cardio v4 — native Settings review

Captured on 15 September 2026 from the production `PhoneSettingsPage` and
`SettingsCardioSection`, hosted by `CardioSettingsPresentationTests` on an
iPhone 17 Pro simulator running iOS 26.5. These are native rendered views with
an isolated Health/store fixture; no personal Health data or live server is used.

The recorded fixture is a 30-minute ride at 136 bpm, maximum 190 and resting
50: median 61% of reserve, 90 points, 3,150 **base XP** to Conditioning.
Changing today's resting-rate source preserves that recorded workout's inputs.

| State | Native capture |
|---|---|
| Health's fortnight resting median, 50 bpm | [Health](cardio-health-resting.png) |
| Manual resting rate, 70 bpm | [Manual](cardio-manual-resting.png) |
| Manual override removed while Health is unreadable; labelled assumed 60 | [Assumed](cardio-assumed-resting.png) |
| Historical reserve calculation still records rest 50/max 190 | [Recorded working](cardio-recorded-reserve-working.png) |

Inspected all states: rate/source labels, override controls, base-XP amount and
the recorded calculation are readable, without clipping. The actual store
regressions also verify the next workout uses 60 after a failed Health read,
while a genuine cached Health observation survives a temporary read failure.

The [server smoke receipt](server-smoke.json) records a separate 1,050-base-XP
v4 request against the production Docker image with a fresh disposable database.
It credits 1,050.964187 XP using the starting level's multiplier; retrying the
same request preserves the total. The container used `--network none`.

See the [qualification record](../../../docs/operations/2026-09-15-pr100-qualification.md#laptop-continuation--15-september-2026)
for platform gates and raw evidence locations. No production deployment or
physical-device installation was performed.
