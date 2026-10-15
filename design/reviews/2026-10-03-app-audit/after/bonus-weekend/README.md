# Bonus weekend native fixture captures

15 October 2026; source integration commit `26c286237ec991cb4587bd20f24cb1bbf6fb1c36`.

- `live.png`: actual Home component with the live stone/bronze/blue banner.
- `live-mid-shine.png`: the same banner three seconds later, with the shine moved.
- `off.png`: actual Home component with no live server field, so no banner.
- `receipt.png`: actual stored-factor/Energy presentation components showing 1.5× XP beside Energy.

All four images were viewed at full frame; copy and hashes are recorded in
`capture-manifest.json`. The fixture supplies display data in memory and starts
no server/account/notification work. It proves native rendering of these states,
not production activation, natural-workout ingestion or physical-device behaviour.
Backend persistence/replay and authenticated live-only reads have separate tests.
The fixture's other Home cards retain their existing preview/loading labels.

CoreSimulator's direct external write was refused. Only this run's PNGs were
staged in `/tmp`, copied to the SSD, hash-verified and removed internally. The
controller-owned simulator was terminated and verified Shutdown before runtime
ownership returned to the shell lane. Original capture evidence remains in this
node's external Scratch receipt. No unrelated device or artefact was deleted.
