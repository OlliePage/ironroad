# Downloadable training artwork

The [wardrobe tool](wardrobe.md) produces the approved layers for training poses. iPhone, iPad and Watch builds bundle every base layer and the fixed artwork, then fetch wearable layers from the HTTPS origin set in `app/project.yml`. The tools below prepare and verify files offline.

## Export both devices

Run from the repository root. Set `WORK` to a fresh directory in the run's verified scratch folder. Use the same checkout and Xcode toolchain that will build the apps, and the same Python with Pillow used for the art checks.

```sh
mkdir -p "$WORK/full-watch" "$WORK/host"
SDKROOT="$(xcrun --no-cache --sdk macosx --show-sdk-path)" xcrun --no-cache --sdk macosx swift -module-cache-path "$WORK/WatchArtModules" tools/art/watch-training.swift "$PWD" "$WORK/full-watch" --body-only
python3 tools/art/wardrobe_delivery.py export "$WORK/phone"
python3 tools/art/wardrobe_delivery.py export "$WORK/wrist" --watch --source "$WORK/full-watch/own-body"
```

The phone export also serves iPad. It reads `design/assets/own-body`. The Watch exporter reads the compiled 2× PNG files and preserves the exact compiled book. It checks the original artwork before checking the expected poses and sizes in the compiled copy. Watch keeps only `RestRoadTallSitting` among the layered rest poses. The painted rest portraits, icons and scenery remain bundled separately.

Each export validates its book and artwork, refuses an existing destination and prints the SHA-256 of its catalogue bytes.

| File relative to the package | Use |
| --- | --- |
| `local/own-body/book.json` | The complete device book, byte for byte |
| `local/own-body/<pose>/<file>.png` | Every layer with no equipment slot, in all its drawn sizes |
| `local/wardrobe.json` | The index to bundle with that book |
| `remote/objects/<sha256>.png` | One file per distinct wearable drawing |
| `remote/catalogues/<sha256>.json` | The same index under its immutable name |

The index has `schema` 1, `bookSHA256` for the exact book bytes and a `files` dictionary keyed by the relative paths returned by `BodyArtBook.files`. Each record has a byte count and a lowercase SHA-256. Wearable layers also carry `item`, the raw catalogue item ID. Layers without `item` are bundled.

## Stage and verify the object store

```sh
python3 tools/art/wardrobe_host.py stage "$WORK/phone" "$WORK/wrist" "$WORK/host/remote"
python3 tools/art/wardrobe_host.py verify "$WORK/host/remote" "$WORK/phone" "$WORK/wrist"
```

Follow the [static hosting guide](wardrobe-host.md) to retain older supported catalogues and verify the exact tree selected for serving. Before releasing a new artwork catalogue, verify the certificate for the exact configured HTTPS host and check the exact base path, including any path prefix. Read back both pinned catalogues and every required object from that base over HTTPS. Require a direct HTTP 200 response at each digest URL and compare the byte counts and SHA-256 values with the verified exports. Check the phone and Watch catalogues separately. Local verification alone does not establish that those URLs are available.

## Build with the verified origin

`app/project.yml` sets `IRONROAD_WARDROBE_BASE_URL` for both Debug and Release, including the embedded Watch app. To test a different verified host, pass its absolute HTTPS base without credentials, query or fragment. Set `IRONROAD_WARDROBE_PYTHON` to the path of an existing Python executable with Pillow if Xcode cannot find one.

```sh
xcodebuild -project app/Ironroad.xcodeproj -scheme Ironroad "IRONROAD_WARDROBE_BASE_URL=$ARTWORK_ORIGIN" "IRONROAD_WARDROBE_PYTHON=$PILLOW_PYTHON" build
```

Here `ARTWORK_ORIGIN` is the verified URL and `PILLOW_PYTHON` is that executable path. Leave out the Python setting when Xcode already finds a suitable interpreter. The build adds the exact URL as UTF-8 in `wardrobe-origin.txt` with no trailing newline. The signing step seals it together with the catalogue, book and local artwork.

The TestFlight audit checks the signed archive and export against the verified origin and the two catalogue hashes pinned in `tools/scripts/prepare_testflight.py`. Each pinned catalogue identifies the expected book and bundled layers. When artwork changes, verify both new exports at the origin and update the two pins before releasing.

Pass `IRONROAD_WARDROBE_BASE_URL=` explicitly to `xcodebuild` for a local full-wardrobe build where the artwork fits. The full Watch wardrobe exceeds its build budget.

## Measure a download

```sh
python3 tools/art/wardrobe_delivery.py plan "$WORK/phone/local" --device phone --pose RestRoadTallSitting --wear plate_cuirass --level chest=55
```

The plan reports missing object paths and their total bytes. Repeat `--wear` for other slots, `--level` for other skills and `--pose` for other screens. Unspecified skills start at level 1. Omitting poses selects all poses for that device. Use `"$WORK/wrist/local" --device watch` for Watch byte counts. Add `--cache "$WORK/host/remote"` to check the staged store. Missing and damaged objects both count towards a download.
