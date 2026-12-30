"""Stage the exact bundled body and HTTPS root for an opted-in app build."""
from __future__ import annotations

import argparse
import os
from pathlib import Path
import re
from urllib.parse import urlsplit

import wardrobe_delivery as delivery


def origin_bytes(origin: str) -> bytes:
    """Preserve the configured URL as written, after validating it for the app."""
    message = "IRONROAD_WARDROBE_BASE_URL must be an absolute HTTPS URL without credentials, query or fragment"
    if not origin.startswith("https://") or re.search(r"[\s\x00-\x1f\x7f\\?#]", origin):
        raise ValueError(message)
    if re.search(r"%(?![0-9a-f]{2})|%(?:[01][0-9a-f]|7f)", origin, re.IGNORECASE):
        raise ValueError(message)
    try:
        base = urlsplit(origin)
        port = base.port
    except ValueError:
        raise ValueError(message) from None
    if (not base.hostname or base.username is not None or "%" in base.netloc
            or base.netloc.endswith(":") or port == 0):
        raise ValueError(message)
    if base.netloc.startswith("["):
        if not re.fullmatch(r"\[[^\[\]]+\](?::[0-9]+)?", base.netloc):
            raise ValueError(message)
    elif not re.fullmatch(r"[a-z0-9.-]+", base.hostname.encode("idna").decode(), re.IGNORECASE):
        raise ValueError(message)
    return origin.encode("utf-8")


def stage(source: Path, destination: Path, *, origin: str, watch: bool = False) -> str:
    encoded = origin_bytes(origin)
    version = delivery.export(source, destination, watch=watch)
    (destination / "local/wardrobe-origin.txt").write_bytes(encoded)
    return version


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--source", type=Path, default=delivery.body.ART)
    parser.add_argument("--watch", action="store_true")
    args = parser.parse_args()
    try:
        print(stage(args.source, args.destination, watch=args.watch,
                    origin=os.environ.get("IRONROAD_WARDROBE_BASE_URL", "")))
    except (OSError, ValueError, KeyError, SyntaxError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
