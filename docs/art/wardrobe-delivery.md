# Downloadable training artwork

The [wardrobe tool](wardrobe.md) produces the approved layers that a training pose uses. The delivery tool separates the always available body from the drawings that depend on what a player wears. It works offline. The app still bundles its full wardrobe.

## Stage a package

Use a fresh output path under the run's verified scratch folder. The tool requires the same Python and Pillow environment as the wardrobe checks.

```sh
python3 tools/art/wardrobe_delivery.py export "$WORK/kit"
```

The source defaults to `design/assets/own-body`. The exporter checks the book against the game catalogue and frame geometry, verifies PNGs and writes a new directory. It prints the SHA-256 of the exact catalogue bytes. An existing destination is refused. Each product has a separate role.

| File relative to the package | Use |
| --- | --- |
| `local/own-body/book.json` | The original complete book, byte for byte |
| `local/own-body/<pose>/<file>.png` | Every layer with no equipment slot, in all its drawn sizes |
| `local/wardrobe.json` | The index to bundle with that book |
| `remote/objects/<sha256>.png` | One file per distinct wearable drawing, shared wherever the bytes match |
| `remote/catalogues/<sha256>.json` | The same index under its immutable name |

The index has `schema` 1, `bookSHA256` for the exact book bytes and a `files` dictionary keyed by the relative paths returned by `BodyArtBook.files`. Each record has integer `bytes` and a lowercase hexadecimal `sha256`. Wearable layers also carry `item`, the raw catalogue item ID. Its absence means the layer is bundled. Object paths are relative to the origin serving `remote/`.

## Stage the Watch separately

Use the `own-body` folder already produced by [the Watch compiler](../../tools/art/watch-training.swift) from the same checkout. Set `IRONROAD_WATCH_BODY` to its absolute path. The exporter reads those 2× PNGs and preserves the exact compiled book bytes. Its index therefore matches the Watch bundle. It checks the source artwork at full resolution, then verifies the Watch layers against the expected poses and frame sizes. The painted rest portraits, icons and scenery outside that folder remain separate.

```sh
python3 tools/art/wardrobe_delivery.py export "$WORK/wrist" --watch --source "$IRONROAD_WATCH_BODY"
python3 tools/art/wardrobe_delivery.py plan "$WORK/wrist/local" --device watch --pose RestRoadTallSitting --wear plate_cuirass
python3 -m unittest discover -s tools/art/tests -p test_wardrobe_delivery.py
```

The Watch catalogue includes the seven movement and finish poses and only the seated portrait at rest. The test reads the compiled files when `IRONROAD_WATCH_BODY` is exported in the environment. Each device needs the index that ships with its own book. Both editions can share the same remote object store. The app cache accepts layers up to 2 MiB each.

## Measure a download

```sh
python3 tools/art/wardrobe_delivery.py plan "$WORK/kit/local" --device phone --pose RestRoadTallSitting --wear plate_cuirass --level chest=55
```

The plan reports missing object paths and their total bytes. Repeat `--wear` for other slots, `--level` for other skills and `--pose` for other screens. Unspecified skills start at level 1. Omitting poses selects all poses for that device. The device flag filters poses. For Watch byte counts use the Watch export above. Phone and iPad can use both shapes of the valley. Add `--cache "$WORK/kit/remote"` to simulate a fully populated cache. Missing and damaged objects both count towards a download.

## Integrate with a future release

Publish objects first. Check they are available before publishing the catalogue or releasing a client that pins it. Keep each supported client's objects available. A corrected image receives a new URL while every unchanged image keeps its cache key.

Start with the signed app's local index and matching book. Select the player's drawn layers per pose with `BodyArtBook.files`. After a change of clothes or physique, fetch only missing objects. Check size and SHA-256 before making an object available. Keep the last complete pose on screen until all layers for the replacement are ready. A new player offline can always draw a complete unequipped figure from the bundled files.

The export contains artwork metadata only. It does not grant items, contact a server, change the app bundle or publish files.
