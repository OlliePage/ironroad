# Stage wardrobe artwork for static hosting

`tools/art/wardrobe_host.py` builds a fresh `remote/` tree from the phone and
compiled Watch exports. It has no deployment or network step. Run it only after
both exports have passed their own delivery checks. Create the output parent first:

```sh
mkdir -p "$WORK/host"
python3 tools/art/wardrobe_host.py stage "$WORK/phone" "$WORK/wrist" "$WORK/host/remote"
python3 tools/art/wardrobe_host.py verify "$WORK/host/remote" "$WORK/phone" "$WORK/wrist"
```

The output folder must not exist. Staging validates both local books, indexes,
catalogues and every referenced wearable object before writing. It writes to a
temporary sibling, then renames the complete tree into place; validation errors
leave no output folder. Shared object digests are stored once. To retain all
objects and catalogue versions from the previous host tree for supported older
clients, pass `--previous /path/to/old/remote`. Retention is explicit: no old
generation is inferred or deleted. Keep the output as a review artifact and
serve its contents at the artwork origin root, so catalogue URLs are
`catalogues/<sha256>.json` and object URLs are `objects/<sha256>.png`.
The tool supports remote trees up to 512 MiB, including retained older generations.
It refuses larger trees before staging them.

`verify` is read-only. It checks the staged tree against both exports and lists
missing or corrupt required paths per client. It exits unsuccessfully when a
required file is absent or differs. Run it against the exact directory selected
for release after copying or syncing it to the host's staging area.

Configure the static server to return `application/json` for `.json` and
`image/png` for `.png`, and serve exact bytes without content rewriting. These
names are content-addressed. Successful responses can use
`Cache-Control: public, max-age=31536000, immutable`. Keep every catalogue and
object referenced by any supported client for the full support window. A new
painting gets a new object URL; do not replace bytes at an existing digest URL.

Roll out by staging and verifying the object tree, making the objects available
over the app's trusted HTTPS origin, confirming the pinned catalogue and objects
return successfully, then releasing the client that references them. For
rollback, keep the prior complete tree and restore its catalogue set while
retaining objects needed by every still-supported client. Do not publish player
details or account data in this static tree. It contains artwork, hashes and
catalogue item identifiers only.

The tool and its tests perform no external requests. An HTTPS availability probe
is intentionally left to the deployment environment, where the actual origin
and certificate can be checked without adding network behaviour to this tool.
