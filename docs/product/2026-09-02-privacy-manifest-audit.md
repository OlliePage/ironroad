# Privacy manifest and App Store disclosure audit

> **Superseded, 22 December 2026,** by [the December audit](2026-12-22-privacy-audit.md). The apps and server
> now handle more than this page lists.

**Audited:** 2 September 2026  
**Targets:** `Ironroad` (iOS) and `IronroadWatch` (watchOS)

This records what the bundled privacy manifests declare, why each declaration
exists, and which App Store privacy decisions still require the product
operator. It is not a privacy policy or legal advice.

## Apple requirements used

- [Privacy manifest files](https://developer.apple.com/documentation/bundleresources/privacy-manifest-files): each app bundle includes a file named `PrivacyInfo.xcprivacy` at its root.
- [Describing use of required-reason API](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api): every executable that uses a covered API declares an approved reason in its own bundle.
- [Required-reason API categories and reasons](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype): `UserDefaults` is covered; `CA92.1` is the approved reason for data accessible only to the app itself.
- [Describing data use in privacy manifests](https://developer.apple.com/documentation/bundleresources/describing-data-use-in-privacy-manifests): collected-data entries record the type, purpose, tracking use, and whether data is linked to the user.
- [App privacy details](https://developer.apple.com/app-store/app-privacy-details/): collection means transmitting data off-device so the developer or a partner can access it longer than needed to service the request in real time. Data processed only on-device is not collected, but data derived from it and sent off-device must be considered separately.

These requirements can change. Repeat this audit immediately before every App
Store submission and after adding a dependency, Apple framework, telemetry,
network route, or persistence feature.

## Required-reason API audit

| Target | Category | Reason | Concrete use |
|---|---|---|---|
| iOS | `NSPrivacyAccessedAPICategoryUserDefaults` | `CA92.1` | App-private connection-profile migration flags and presentation cache in `ConnectionSettings`; each account's saved Sleep recovery choice in `SleepRecoverySettingPolicy`. |
| watchOS | `NSPrivacyAccessedAPICategoryUserDefaults` | `CA92.1` | App-private connection-profile migration flags and presentation cache in the shared `ConnectionSettings`. |

The audit found no direct use in either app target of Apple's current file
timestamp, system boot time, disk-space, or active-keyboard required-reason API
categories. Normal reads and writes of files inside Application Support do not
by themselves access file timestamps or disk-capacity APIs, so those categories
must not be declared pre-emptively.

`CA92.1` is accurate because the defaults domains are private to each app. The
iPhone and Watch exchange selected values through `WatchConnectivity`; neither
target uses an App Group defaults suite or reads system/other-app defaults.

## iOS collected-data declarations

The iOS manifest deliberately does **not** claim that no data is collected.
Ironroad's durable Fly/SQLite service is part of the app's functionality, and
the client performs mutations against it. The manifest uses the conservative
linked-to-user classification because the authenticated, single-user dataset
can be associated with its operator even though there is no multi-user account
table.

| Data type | Linked | Tracking | Purpose | Basis |
|---|---:|---:|---|---|
| `NSPrivacyCollectedDataTypeFitness` | Yes | No | App functionality | The service durably stores Hevy workout dates, titles, exercise templates, sets, loads, repetitions and their scored fitness history. This collection occurs through the product's Hevy integration even though the raw workout is fetched server-side rather than uploaded by the iPhone process. |
| `NSPrivacyCollectedDataTypeGameplayContent` | Yes | No | App functionality | The service durably stores XP, levels, Energy outcomes, item drops, inventory and equipment state. The iPhone submits equipment mutations and Energy finalisation claims. |
| `NSPrivacyCollectedDataTypeHealth` | Yes | No | App functionality | Raw Apple Health sleep samples stay on the iPhone, but the iPhone submits and the service stores a bounded pre-workout Energy balance that can be derived in part from sleep. Apple requires a separately transmitted derivative to be considered; the manifest conservatively treats that derivative as Health as well as gameplay state. |

The app contains no advertising, attribution, analytics, data-broker, or
cross-company tracking code. Both manifests therefore set tracking to false
and omit the tracking-domains key, following Apple's invalid-manifest guidance
for apps that contact no tracking domains.

## HealthKit boundary

The iOS target reads only `sleepAnalysis`, after an explicit optional action.
It requests no Health writes. Sleep intervals, stages, source identifiers,
sample UUIDs, metadata, and query anchor remain in protected local storage and
are excluded from backup. The Watch has no HealthKit capability (until
decision 25, which gives the Watch a read of heart rate and workouts during a
Watch-recorded cardio workout, and nothing else). The only HealthKit-derived
value represented in the server write schema is a bounded pre-workout Energy
balance plus evidence/version/cursor fields; it contains no sleep duration or
sample identity.

**Dated note, 2026-09-06.** Under decision 25 the Watch manifest gains Health
(heart rate, workouts) declared as linked to the user for App Functionality,
scoped to a Watch-recorded cardio workout only. The six release blockers
below are live work under decision 26 (`pl-privacy-policy`,
`pl-data-deletion`).

## Watch collection

The Watch is read-only against the Ironroad service. Its authenticated GETs
return existing workout/game state; it sends no equipment or Energy mutations.
Its paired-device configuration and Energy presentation snapshot remain local
to the user's devices. Its manifest therefore declares no Watch-side collected
data, while still declaring app-private `UserDefaults` access.

## Release blockers and operator decisions

Before an App Store release, the Account Holder must complete all of these:

1. **Align App Store Connect with the iOS manifest.** Declare Health, Fitness,
   and Gameplay Content as linked to the user, not used for tracking, and used
   for App Functionality. Do not select a no-collection label while the current
   server retains this data.
2. **Confirm the derived-Energy classification.** This audit conservatively
   declares Health because the stored Energy balance can be derived from sleep.
   Narrowing it to Gameplay Content only requires a documented decision backed
   by current Apple guidance; do not silently remove Health.
3. **Audit infrastructure logs and retention.** Confirm whether Fly.io, the
   reverse proxy, or any future observability/crash service retains client IP
   addresses, device identifiers, diagnostics, request bodies, or credentials.
   If so, add the corresponding data types and purposes to both the manifest
   and App Store Connect before release. Current application code does not
   deliberately persist an iPhone or Watch IP address.
4. **Publish a privacy policy and in-app link.** It must describe the Hevy
   import, exact server retention/deletion behavior, the local-only raw sleep
   boundary, the derived Energy upload, processors/hosting providers, security,
   user rights, and a contact method. App Store Connect also requires the public
   privacy-policy URL.
5. **Choose retention and deletion behavior.** Workout/XP history is currently
   append-only, and there is no user-facing server export or deletion path.
   The operator must settle and implement retention, account/data deletion, and
   Hevy-disconnection behavior before claiming those controls in a policy.
6. **Re-run the archive privacy report.** From a signed Release archive, choose
   **Generate Privacy Report** in Xcode Organizer and reconcile every bundled
   SDK/framework declaration with App Store Connect. A generic Simulator build
   proves bundling, not App Store acceptance.

Any future notifications work must add its APNs token/installation behavior to
this audit before release. Whether that creates a Device ID declaration depends
on the final token storage, linking, and retention design; it is not declared
for code that does not yet exist.
