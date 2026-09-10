# Updating the day-to-day iPhone and Watch apps

Run these from a checkout containing the updater:

```sh
make update          # Start one detached update; the terminal can close.
make update-status   # Read its progress, device results and log location.
make update-check    # Fetch master and query both installed app versions now.
```

`make update-foreground` runs the same update attached to the terminal. Xcode's
verbose build output streams into the log in either mode. `make update-status`
does not contact devices or GitHub; it shows the last attempt. `update-check`
does contact them, and never installs anything. An unreachable device produces
an error rather than a claim that it is current.

For Ollie's existing development folders, the convenient daily entry point is
`~/Developer/ironroad-daily`, a link to the updater's managed checkout. From any
terminal directory:

```sh
make -C ~/Developer/ironroad-daily update
make -C ~/Developer/ironroad-daily update-status
```

That convenience link is local setup, not a second app or a tracked repository
requirement. On another Mac, use `make update` from the normal checkout instead.

## What reaches the devices

The updater fetches `origin/master` and uses its exact committed contents in a
dedicated detached worktree. It builds the existing Ironroad iPhone app, embedded
Watch app and both notification extensions with normal developer signing. It
checks their identities, matching versions and signatures before installing.
It queries each physical device afterwards to confirm the installed build and
then launches the app. A successful install with a blocked launch remains
distinct from a fully completed update in the receipt.

The app version appears at the bottom of Settings on both devices. For example,
`0.1.0 (700)` is the marketing version and build number. The following line is
the first twelve characters of the exact source commit. The numeric build is
the full Git history's commit count for that revision, so repeated attempts at
the same merged revision use the same number. `make update-check` compares that
number with current merged master. Documentation-only master commits also get
a new number; it identifies the whole checkout, not a separately tagged release.

Ordinary Xcode Run builds show `Local Xcode build` unless the source stamp is
explicitly supplied. The daily command is the route to an identifiable merged
build. It builds the tip captured at the start of the run; changes merged during
the build arrive on the next update.

The managed checkout, incremental build cache, logs and JSON receipts are under
the repository's shared Git directory at `ironroad-updates/`. No branch switch,
stash, reset or clean is applied to the developer's working folder. Edits found
inside the managed checkout also cause a stop; preserve them before retrying.
The worktree's updater script advances with fetched master, so subsequent runs
from the daily link use the updated tooling too.

Both apps keep their existing bundle IDs, app containers and Keychain data.
There is no uninstall, database reset, workout replay or credential replacement.
The managed build has no local `Secrets/worlds.json`: existing connection setup
remains on the phone and syncs to the Watch normally. These are Debug-signed
physical apps with development APNs entitlements, as in the qualified live
workout loop. The selected server world remains independent of signing: Prod
continues to mean `https://ironroad.fly.dev`.

## Device and Mac requirements

Full Xcode must be installed and selected, with its Apple developer account
configured for signing; the Xcode window does not need to stay open. The project
reproducibility check uses the repository's pinned XcodeGen 2.46.0. GitHub fetch
uses the Mac's configured credentials. A shallow clone is rejected because it
cannot produce reliable build numbers.

The iPhone and Watch must be paired with Xcode, have Developer Mode enabled and
be reachable. Connect the phone by USB or its established wireless developer
connection, keep the Watch nearby and unlock both when installing/launching.
The command cannot approve a trust dialog, unlock a device, or renew an expired
account session for you. Its log gives the underlying Xcode/device error.

When multiple devices are paired, select the pair explicitly:

```sh
python3 scripts/update_apps.py --background --phone 'phone name' --watch 'watch name'
```

A per-repository lock prevents overlapping runs across worktrees. If one device
fails after the other succeeds, its individual result stays in the receipt.
Reconnect/unlock it and run the command again; an already matching install is
retained and its launch retried. A crashed updater is reported as interrupted
once its lock is gone. No scheduled daemon is installed: run `make update` when
you want the newest merged build. The Mac must remain awake and connected while
the build and installation complete.

## Server releases and developer verification

App installation and Fly deployment are separate. This command runs no Fly
commands and cannot activate server-only mechanics. Follow the existing release
runbook when a change also needs a backend deployment. Pulling Git changes alone
does not update installed apps or the running server.

Before merging updater changes, an operator can build/audit a fully committed
candidate with `python3 scripts/update_apps.py --build-only --revision <full SHA>`.
Omit `--build-only` to install that candidate; explicit revisions always install,
because branch commit counts can coincide. Return both devices to merged master
with ordinary `make update` afterwards. Do not use `--revision` for routine daily
updates, or mix the managed build directory with `build-for-testing` products.

Regression checks are `make test-updater` and `scripts/regenerate-project.sh
--check`, followed by the platform compile gates and actual signed-product/device
verification. The updater never claims a physical install from a simulator run.

Apple references: [command-line tools](https://developer.apple.com/documentation/xcode/xcode-command-line-tool-reference),
[running on physical devices](https://developer.apple.com/documentation/Xcode/running-your-app-on-simulated-or-physical-devices),
and [bundle build numbers](https://developer.apple.com/documentation/bundleresources/information-property-list/cfbundleversion).
