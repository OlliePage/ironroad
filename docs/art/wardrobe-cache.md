# The wardrobe on one device

`WardrobeCache` is the reader for the bundled `wardrobe.json` and `own-body/book.json`.
It has no live host and no screen calls it yet. Keep the current bundle intact until the
production objects are available and the app has a complete fallback for every pose.

- Create one cache for the signed-in player's `ConnectionSettings.accountScope`. Use the
  bundle resource directory as `local`. Do this off the main thread.
- First call `prepare` without a fetcher for the saved outfit. This protects it while
  the latest bag and skills arrive. Repeat with the refreshed outfit and the transport.
  Always supply the full list of poses to keep, with the most likely one first.
  On Watch, the only rest picture used today is `RestRoadTallSitting`.
- Create `WardrobeCache.Transport(base:)` once with the app's trusted HTTPS artwork
  root and pass `transport.fetch` to `prepare`. A refresh can supersede an offline
  check for the same outfit. Cancelling the initiating task stops the transfer.
- The transport requests only the selected hashes in an ephemeral session without
  player credentials, cookies or a second response cache. Redirects are refused.
  A transfer stops at the first excess byte. The cache checks the exact size and
  SHA-256 against the bundled catalogue before writing a file. A new catalogue
  requires a new bundle.
- `layers` reads one pose offline in the order used by `BodyArtBook.files`. Decode the
  returned data with the existing size checks before swapping in the finished figure.
  On failure keep the last complete image for this player, or draw the bundled stand-in.
  Discard a completed image if the player or intended outfit has changed.
- On sign-out call `retire()` before `PlayerTraces.clear`. Each player's files are kept
  under their own token and excluded from backups. Only the names of the last complete set of objects
  and a checksum are kept. A missing or corrupt list prevents eviction until a complete
  outfit is verified again.

The default limit is 20 MiB of downloaded PNG data per account, with a 2 MiB limit
per layer. The budget must fit both the last prepared and the incoming outfit while
they change over. An object shared by both counts once. Files outside those sets are
removed as needed, preferring to keep pieces used recently in the current session.
A failed transfer can leave verified pieces available for the retry.

The tests are in `game/tests/IronroadAppOrchestrationTests/WardrobeCacheTests.swift`.
