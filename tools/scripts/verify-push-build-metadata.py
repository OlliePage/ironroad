#!/usr/bin/env python3
"""Read-only APNs metadata gate for the actual signed phone and embedded Watch.

Pass --expected-environment explicitly for the intended signing configuration.
Each app must also carry all that its own Info.plist in this checkout declares:
its background modes, the words Apple shows, one window. So a new key needs no
baseline made by hand; it is one as soon as it is in the source.
No device, provisioning, registration or notification operation is performed.
"""

import argparse
import json
from pathlib import Path
import plistlib
import subprocess

ROOT = Path(__file__).resolve().parents[2]


def declared_info(identifier):
    """What the source says, without what Xcode fills in as it builds."""
    platform = "watchOS" if identifier.endswith(".watch") else "iOS"
    info = plistlib.loads((ROOT / "app/sources" / platform / "Info.plist").read_bytes())
    return {key: value for key, value in info.items() if "$(" not in str(value)}


def read_entitlements(bundle):
    subprocess.run(
        ["codesign", "--verify", "--strict", str(bundle)],
        check=True, capture_output=True, timeout=30,
    )
    result = subprocess.run(
        ["codesign", "--display", "--entitlements", ":-", str(bundle)],
        check=True, capture_output=True, timeout=30,
    )
    return plistlib.loads(result.stdout)


def check_bundle(bundle, identifier, expected_environment):
    info = plistlib.loads((bundle / "Info.plist").read_bytes())
    entitlements = read_entitlements(bundle)
    if not isinstance(info, dict) or not isinstance(entitlements, dict):
        raise ValueError("Expected bundle metadata dictionaries")
    metadata_environment = info.get("IronroadAPSEnvironment")
    signed_environment = entitlements.get("aps-environment")
    checks = {
        "bundleIdentifier": info.get("CFBundleIdentifier") == identifier,
        "expectedMetadataEnvironment": metadata_environment == expected_environment,
        "expectedSignedEnvironment": signed_environment == expected_environment,
        "metadataMatchesSignature": metadata_environment is not None
            and metadata_environment == signed_environment,
        "versionPresent": isinstance(info.get("CFBundleShortVersionString"), str)
            and bool(info["CFBundleShortVersionString"])
            and isinstance(info.get("CFBundleVersion"), str) and bool(info["CFBundleVersion"]),
        "healthEntitlement": entitlements.get("com.apple.developer.healthkit") is True,
        "healthUsageDescriptions": all(
            isinstance(info.get(key), str) and bool(info[key].strip())
            for key in ("NSHealthShareUsageDescription", "NSHealthUpdateUsageDescription")),
    }
    not_as_declared = sorted(key for key, value in declared_info(identifier).items() if info.get(key) != value)
    checks["everythingDeclaredIsThere"] = not not_as_declared
    if identifier.endswith(".watch"):
        checks.update({
            "independentWatch": info.get("WKRunsIndependentlyOfCompanionApp") is True,
            "watchApplication": info.get("WKApplication") is True,
            "phoneCompanion": info.get("WKCompanionAppBundleIdentifier") == "uk.co.ollie.ironroad",
            "watchDeviceFamily": info.get("UIDeviceFamily") == [4],
        })
    else:
        checks.update({
            "sceneManifest": isinstance(info.get("UIApplicationSceneManifest"), dict),
            "oneWindow": (info.get("UIApplicationSceneManifest") or {}).get("UIApplicationSupportsMultipleScenes") is False,
            "launchScreen": isinstance(info.get("UILaunchScreen"), dict),
            "phoneAndPadDeviceFamily": info.get("UIDeviceFamily") == [1, 2],
            "portraitOrientation": info.get("UISupportedInterfaceOrientations~iphone")
                == ["UIInterfaceOrientationPortrait"],
            "everyPadOrientation": len(set(info.get("UISupportedInterfaceOrientations~ipad", []))) == 4,
        })
    return info, {
        "bundleIdentifier": identifier,
        "metadataEnvironment": metadata_environment,
        "signedEnvironment": signed_environment,
        "checks": checks,
        "notAsDeclared": not_as_declared,
        "passed": all(checks.values()),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    product = parser.add_mutually_exclusive_group(required=True)
    product.add_argument("--app", type=Path, help="iPhone app including the embedded Watch app.")
    product.add_argument("--watch-app", type=Path, help="Standalone Watch build product.")
    parser.add_argument("--expected-environment", required=True, choices=("development", "production"))
    args = parser.parse_args()
    try:
        watch, watch_result = check_bundle(
            args.watch_app or args.app / "Watch/Ironroad.app", "uk.co.ollie.ironroad.watch", args.expected_environment,
        )
        if args.watch_app:
            print(json.dumps({"passed": watch_result["passed"], "expectedEnvironment": args.expected_environment,
                              "bundles": [watch_result]}, indent=2, sort_keys=True))
            return 0 if watch_result["passed"] else 1
        phone, phone_result = check_bundle(
            args.app, "uk.co.ollie.ironroad", args.expected_environment,
        )
        matching_versions = all(phone.get(key) == watch.get(key)
            for key in ("CFBundleShortVersionString", "CFBundleVersion"))
        passed = phone_result["passed"] and watch_result["passed"] and matching_versions
        print(json.dumps({"passed": passed, "expectedEnvironment": args.expected_environment,
            "matchingPhoneWatchVersions": matching_versions,
            "bundles": [phone_result, watch_result]}, indent=2, sort_keys=True))
        return 0 if passed else 1
    except (OSError, ValueError, plistlib.InvalidFileException, subprocess.SubprocessError):
        # Never forward arbitrary command output or complete entitlement dictionaries.
        print(json.dumps({"passed": False, "error": "Could not validate the selected signed app bundles."}))
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
