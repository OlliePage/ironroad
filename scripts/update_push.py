"""Operator-only update alerts using existing Fly registrations and Apple's key.

No backend deployment or database writes. Tokens are read for an explicitly
paired installation and passed to the Mac APNs sender in memory only.
"""

import hashlib
import json
from pathlib import Path
import re
import shlex
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[1]
BUILDER = "swift:6.2.4-jammy@sha256:194964e01e2d1ad9bb51f547fb7edf91c01c48be6c7a16cd62ec7f1e1ef16b36"


class PushError(Exception):
    pass


def private_command(arguments, *, data=None, timeout=90):
    """Never echo stdout/stderr or subprocess exception text containing secrets."""
    try:
        result = subprocess.run([str(argument) for argument in arguments], input=data,
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=timeout)
    except (OSError, subprocess.TimeoutExpired) as error:
        raise PushError(f"{arguments[0]} did not finish the update-notification operation.") from error
    if result.returncode:
        raise PushError(f"{arguments[0]} failed the update-notification operation (exit {result.returncode}).")
    return result.stdout


def configuration(directory):
    path = directory / "push-config.json"
    if not path.exists():
        raise PushError("Update notices need this Mac's one-time push setup; see docs/operations/app-updates.md.")
    config = json.loads(path.read_text())
    required = ("flyApp", "machine", "database", "user", "keyPath", "keyID", "teamID", "devices")
    if not all(key in config for key in required) or not isinstance(config["devices"], dict):
        raise PushError("The local update push configuration is incomplete.")
    return config


def reader(directory, config):
    source = ROOT / "tools/connection/update_push_target.c"
    digest = hashlib.sha256(source.read_bytes()).hexdigest()[:16]
    cache = directory / "push-tools"
    cache.mkdir(mode=0o700, exist_ok=True)
    binary = cache / ("push-target-" + digest)
    if not binary.exists():
        print("Preparing the small read-only push registration helper…", flush=True)
        private_command(["docker", "run", "--rm", "--platform", "linux/amd64", "--network", "none",
                         "--mount", f"type=bind,source={source.parent},target=/source,readonly",
                         "--mount", f"type=bind,source={cache},target=/out", BUILDER,
                         "clang", "-Wall", "-Wextra", "-Werror", "-O2", "/source/update_push_target.c", "-ldl",
                         "-o", "/out/" + binary.name], timeout=180)
    remote = "/tmp/ironroad-" + binary.name
    probe = subprocess.run(["fly", "ssh", "console", "--quiet", "--app", config["flyApp"],
                            "--machine", config["machine"], "--command", shlex.join(["test", "-x", remote])],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=60)
    if probe.returncode:
        private_command(["fly", "ssh", "sftp", "put", "--app", config["flyApp"], "--machine", config["machine"],
                         "--mode", "0755", binary, remote])
    return remote


def lookup(directory, config, platform=None, installation=None):
    remote = reader(directory, config)
    arguments = [remote, config["database"], config["user"]]
    if platform is not None:
        arguments += [platform, installation]
    return private_command(["fly", "ssh", "console", "--quiet", "--app", config["flyApp"], "--machine", config["machine"],
                            "--user", "ironroad", "--command", shlex.join(arguments)]).decode().strip()


def send(directory, platform, device_identifier, version, build_number, revision, notification_id):
    config = configuration(directory)
    target = config["devices"].get(device_identifier)
    if not target or target.get("platform") != platform:
        raise PushError("This physical device has no confirmed push-installation mapping in push-config.json.")
    token = lookup(directory, config, "ios" if platform == "iOS" else "watchos", target["installationID"])
    if not re.fullmatch(r"(?:[0-9a-f]{2}){1,256}", token):
        raise PushError("The selected installation did not return a valid push token.")
    source = ROOT / "scripts/SendUpdatePush.swift"
    digest = hashlib.sha256(source.read_bytes()).hexdigest()[:16]
    binary = directory / "push-tools" / ("send-update-" + digest)
    if not binary.exists():
        private_command(["xcrun", "swiftc", "-parse-as-library", source, "-o", binary], timeout=180)
    payload = {key: config[key] for key in ("keyPath", "keyID", "teamID")}
    payload.update(token=token, topic="uk.co.ollie.ironroad" + (".watch" if platform == "watchOS" else ""),
                   version=version, build=build_number, revision=revision, notificationID=notification_id)
    response = json.loads(private_command([binary], data=json.dumps(payload).encode(), timeout=45))
    if response.get("accepted") is not True or response.get("apnsID") != notification_id:
        raise PushError("APNs did not accept the update notification.")
    return response


if __name__ == "__main__":
    # Non-secret registration IDs for operator setup, never tokens.
    if sys.argv[1:] != ["--list-installations"]:
        raise SystemExit("Use --list-installations for one-time device mapping; the updater sends notices itself.")
    from update_apps import state_directory
    directory = state_directory()
    print(lookup(directory, configuration(directory)))
