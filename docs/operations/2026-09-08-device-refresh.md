# Signed device refresh — 2026-09-08

Roadmap node: `qa-device-refresh-20260908`.

## Scope and source

Ollie requested the latest implemented app in Xcode and on his iPhone and
Watch. The checkout was fast-forwarded to `origin/master` at `5cc35d8`, then
the refresh was claimed on `codex/device-refresh-2026-09-08` at `ceb75f1`.
The app sources, package pins, `project.yml` and generated project are
unchanged from that master snapshot. No server was deployed, account was
reconfigured, app was uninstalled, or progress was reset.

This build does **not** implement the approved live 3D map/fight renderer.
The new art standards remain in PR #48, open when checked during this run;
its app sources and project files have no differences from this build's
master baseline.

## Results

| Check | Result |
|---|---|
| Xcode | 26.6, build 17F113. Opened `Ironroad.xcodeproj` in the IDE. No IDE upgrade was necessary to compile. |
| Generated project | `scripts/regenerate-project.sh --check` passed before the build and again after opening Xcode. No project-file changes are required. |
| iPhone build | Signed Debug build, scheme `Ironroad`, generic iOS destination: **BUILD SUCCEEDED**. Includes the signed Watch app. |
| Watch build | Signed Debug build, scheme `IronroadWatch`, generic watchOS destination: **BUILD SUCCEEDED**. |
| Signatures | `codesign --verify --deep --strict` passed for both app bundles. |
| Stored world configuration | The iPhone's `BundledWorlds.json` matches the existing gitignored `Secrets/worlds.json`, checked without printing its contents. |
| iPhone installation | Installed successfully on the paired iPhone 17 Pro after one interrupted connection. CoreDevice JSON reports `outcome: success` and `uk.co.ollie.ironroad`. |
| iPhone launch | CoreDevice reports successful foreground launch of `uk.co.ollie.ironroad`. Installed version is 0.1.0 (1). |
| Watch installation | **Unconfirmed / blocked by the device connection.** Direct installation on the paired Apple Watch Ultra failed, then a retry could not establish its network tunnel. |
| Gameplay/device QA | Not performed. Launch is not evidence of HealthKit background delivery, WatchConnectivity convergence, closed-app pushes or the new visual standard. No unit-test pass is claimed for this refresh. |

## Build and install artifacts

Local, temporary artifacts are under
`/tmp/ironroad-device-refresh-20260908.SWEy2w/`:

- `iphone-build.log` and `watch-build.log` contain the build results.
- `iphone-install-retry.json` and `iphone-launch.json` report success.
- `watch-install.json` and `watch-install-retry.json` record the failures.
- Phone: `DerivedData/Build/Products/Debug-iphoneos/Ironroad.app`.
- Watch: `DerivedData/Build/Products/Debug-watchos/Ironroad.app`.

The phone bundle deliberately contains the owner's stored server keys.
Do not commit, publicly upload or attach the app bundle or private world
configuration to a PR. The temporary directory is not durable storage;
rebuild from the pinned source if it is no longer present.

Both schemes were built using `xcodebuild -project Ironroad.xcodeproj`,
`-configuration Debug`, `-allowProvisioningUpdates` and the derived-data
directory above. The destinations were `generic/platform=iOS` and
`generic/platform=watchOS` respectively.

## Remaining operator step

Make the paired Watch reachable from Xcode: unlock it, keep it near the
phone/Mac and ensure its network connection is available. The first direct
install failed with CoreDevice 3002 / IXRemoteErrorDomain 6 (connection
invalid); the retry failed with CoreDevice 4000 / RemotePairingError 1001
(network tunnel timeout). A query for its installed app also disconnected.

Once connected, install the signed Watch product and confirm the installed
bundle `uk.co.ollie.ironroad.watch` and a successful launch. The phone's
embedded companion may propagate through the Watch app, but that has not
been observed and must not be reported as a successful Watch update.

Keep this refresh node blocked until that evidence exists. Broader
`pl-physical-devices`, `go-devices` and live-render QA gates stay unchanged.
