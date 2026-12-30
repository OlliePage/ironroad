# The wardrobe on one device

The default release carries the full wardrobe and draws it offline. An opt-in build carries the base layers, the complete book and two resources at the bundle root. `wardrobe.json` identifies the exact book and layers, and `wardrobe-origin.txt` gives the trusted HTTPS artwork base. Both resources are required to enable downloads. Follow the [delivery guide](wardrobe-delivery.md) to verify the build and origin before use, and the [static hosting guide](wardrobe-host.md) to prepare the objects. No live origin is configured by this repository.

## Prepare a player's wardrobe

- `WardrobeSession` opens a cache off the main thread for the active signed-in player's account scope. It prepares the current outfit when the app is active and the player's body is known. Changes to the body, outfit or account replace the preparation. A superseded task cannot publish art for the new selection.
- The session shows complete cached poses before trying the origin, even when an earlier pose is missing. It prepares the seated rest poses first, followed by the other poses in the device book. Watch has only `RestRoadTallSitting` among the layered rest poses.
- Temporary network failures are retried after delays of 1, 5, 30 and 120 seconds while the app stays active. A later activation can try again.
- The transport requests only missing object hashes from the configured base. It uses a temporary network session with no player credentials, cookies or response cache and refuses redirects. The cache checks exact length and SHA-256 before writing an object. Changing the catalogue requires a new bundle.
- Signing out stops cache writes before the app clears the player's files and retires that cache. Accounts have separate cache files excluded from backups. The cache saves the names and a checksum of the last complete object set. If this record is missing or damaged, eviction waits for a complete outfit to be verified again.

## Draw a complete figure

Preparing and reading layers happen outside drawing. The renderer reads verified layers in the order given by `BodyArtBook.files` and checks their dimensions before assembling a pose. It displays a complete figure for the current account and outfit when available. Until then it draws the unequipped figure from the bundle or uses the bundled stand-in. The painted rest portraits remain separate.

Each account can keep up to 20 MiB of downloaded PNG data, with a 2 MiB limit per layer. Both the last prepared outfit and the incoming outfit must fit during a change. A shared object counts once. The cache may remove other objects, preferring to keep pieces used recently in the current session. A failed transfer can leave verified pieces for the next attempt.

Cache tests are in `game/tests/IronroadAppOrchestrationTests/WardrobeCacheTests.swift`.
