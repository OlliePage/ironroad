"""Preflight and stage immutable wardrobe files for a static HTTPS host."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import tempfile

MAX_TREE_BYTES = 512 * 1024 * 1024


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ValueError(message)


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def checked_file(root: Path, relative: str) -> Path:
    """Resolve a portable relative path without trusting any symlink component."""
    pure = PurePosixPath(relative)
    require(not pure.is_absolute() and bool(pure.parts), f"Unsafe path: {relative!r}")
    require(all(part not in ("", ".", "..") for part in pure.parts), f"Unsafe path: {relative!r}")
    path = root
    for part in pure.parts:
        path = path / part
        require(not path.is_symlink(), f"Symlink refused: {path}")
    require(path.is_file(), f"Missing regular file: {path}")
    return path


def safe_root(path: Path) -> Path:
    absolute = path.absolute()
    cursor = Path(absolute.anchor)
    for part in absolute.parts[1:]:
        cursor /= part
        require(not cursor.is_symlink(), f"Symlink path component refused: {cursor}")
    require(path.is_dir(), f"Not a directory: {path}")
    return absolute


def catalogue(remote: Path, name: str) -> tuple[bytes, dict]:
    require(re.fullmatch(r"[0-9a-f]{64}\.json", name) is not None, f"Unsafe catalogue name: {name}")
    raw = checked_file(remote, f"catalogues/{name}").read_bytes()
    require(sha(raw) == name[:-5], f"Corrupt catalogue: {name}")
    try:
        index = json.loads(raw)
    except (UnicodeDecodeError, json.JSONDecodeError) as error:
        raise ValueError(f"Invalid catalogue {name}: {error}") from error
    require(isinstance(index, dict) and index.get("schema") == 1, f"Unsupported catalogue: {name}")
    require(isinstance(index.get("files"), dict) and bool(index["files"]), f"Empty catalogue: {name}")
    return raw, index


def read_remote(remote: Path, *, validate_content: bool = True) -> dict[str, bytes]:
    """Validate every regular file in a remote tree and return exact bytes."""
    remote = safe_root(remote)
    entries: dict[str, bytes] = {}
    total = 0
    for path in sorted(remote.rglob("*")):
        require(not path.is_symlink(), f"Symlink refused: {path}")
        if path.is_dir():
            continue
        require(path.is_file(), f"Non-regular file refused: {path}")
        relative = path.relative_to(remote).as_posix()
        pure = PurePosixPath(relative)
        require(not pure.is_absolute() and all(p not in ("", ".", "..") for p in pure.parts),
                f"Unsafe path: {relative}")
        total += path.stat().st_size
        require(total <= MAX_TREE_BYTES, f"Remote tree exceeds {MAX_TREE_BYTES} byte supported limit")
        entries[relative] = path.read_bytes()

    for relative, data in entries.items():
        if relative.startswith("catalogues/"):
            name = relative.removeprefix("catalogues/")
            require("/" not in name, f"Unsafe catalogue path: {relative}")
            require(re.fullmatch(r"[0-9a-f]{64}\.json", name), f"Unsafe catalogue path: {relative}")
            if validate_content:
                require(sha(data) == name[:-5], f"Corrupt or misnamed catalogue: {relative}")
        elif relative.startswith("objects/"):
            name = relative.removeprefix("objects/")
            require("/" not in name and re.fullmatch(r"[0-9a-f]{64}\.png", name),
                    f"Unsafe object path: {relative}")
            if validate_content:
                require(sha(data) == name[:-4], f"Corrupt object: {relative}")
        else:
            raise ValueError(f"Unexpected remote path: {relative}")
    if validate_content:
        for relative, data in entries.items():
            if not relative.startswith("catalogues/"):
                continue
            try:
                index = json.loads(data)
            except (UnicodeDecodeError, json.JSONDecodeError) as error:
                raise ValueError(f"Invalid catalogue {relative}: {error}") from error
            require(isinstance(index, dict) and index.get("schema") == 1 and
                    isinstance(index.get("files"), dict), f"Unsupported catalogue: {relative}")
            for logical, info in index["files"].items():
                require(isinstance(logical, str) and isinstance(info, dict), f"Invalid layer record in {relative}")
                if "item" not in info:
                    continue
                digest, size = info.get("sha256"), info.get("bytes")
                require(isinstance(digest, str) and re.fullmatch(r"[0-9a-f]{64}", digest) and
                        type(size) is int and size >= 0, f"Invalid object record in {relative}")
                object_path = f"objects/{digest}.png"
                require(object_path in entries and len(entries[object_path]) == size and
                        sha(entries[object_path]) == digest, f"Missing or corrupt object: {object_path}")
    return entries


def client_files(local: Path, remote: Path) -> dict[str, bytes]:
    """Validate a client's exact catalogue and every object it references."""
    local, remote = safe_root(local), safe_root(remote)
    for path in local.rglob("*"):
        require(not path.is_symlink(), f"Symlink refused: {path}")
        require(path.is_dir() or path.is_file(), f"Non-regular path refused: {path}")
    inventory = read_remote(remote)
    book = checked_file(local, "own-body/book.json").read_bytes()
    index_path = checked_file(local, "wardrobe.json")
    index_raw = index_path.read_bytes()
    try:
        index = json.loads(index_raw)
    except (UnicodeDecodeError, json.JSONDecodeError) as error:
        raise ValueError(f"Invalid client index {index_path}: {error}") from error
    require(isinstance(index, dict) and index.get("schema") == 1, f"Unsupported client index: {index_path}")
    require(index.get("bookSHA256") == sha(book), f"Book checksum mismatch: {index_path}")
    require(isinstance(index.get("files"), dict) and bool(index["files"]), f"Empty client index: {index_path}")
    version = sha(index_raw)
    cat_name = f"catalogues/{version}.json"
    cat_data = inventory.get(cat_name)
    require(cat_data is not None, f"Missing catalogue: {cat_name}")
    checked_data, cat_index = catalogue(remote, f"{version}.json")
    require(cat_data == checked_data, f"Catalogue changed while reading: {cat_name}")
    require(cat_data == index_raw and cat_index == index, f"Client catalogue mismatch: {cat_name}")
    required = {cat_name: cat_data}
    for logical, info in index["files"].items():
        pure = PurePosixPath(logical) if isinstance(logical, str) else None
        require(pure is not None and not pure.is_absolute() and
                all(part not in ("", ".", "..") for part in pure.parts), f"Unsafe layer path: {logical!r}")
        require(isinstance(info, dict), f"Invalid layer record: {logical}")
        if "item" not in info:
            data = checked_file(local, f"own-body/{logical}").read_bytes()
            digest, size = info.get("sha256"), info.get("bytes")
            require(isinstance(digest, str) and re.fullmatch(r"[0-9a-f]{64}", digest), f"Invalid base digest: {logical}")
            require(type(size) is int and size >= 0, f"Invalid base byte count: {logical}")
            require(len(data) == size and sha(data) == digest, f"Missing or corrupt base layer: {logical}")
            continue
        digest, size = info.get("sha256"), info.get("bytes")
        require(isinstance(digest, str) and re.fullmatch(r"[0-9a-f]{64}", digest), f"Invalid digest: {logical}")
        require(type(size) is int and size >= 0, f"Invalid byte count: {logical}")
        object_name = f"objects/{digest}.png"
        data = checked_file(remote, object_name).read_bytes()
        require(len(data) == size and sha(data) == digest, f"Missing or corrupt object: {object_name}")
        required[object_name] = data
    return required


def _merge(target: dict[str, bytes], incoming: dict[str, bytes]) -> None:
    for path, data in incoming.items():
        require(path not in target or target[path] == data, f"Conflicting bytes for {path}")
        target[path] = data


def stage(phone: Path, watch: Path, destination: Path, previous: Path | None = None) -> dict:
    """Validate all inputs, then atomically create a complete fresh remote tree."""
    require(not destination.exists() and not destination.is_symlink(), f"Output already exists: {destination}")
    parent = destination.absolute().parent
    parent = safe_root(parent)
    payload: dict[str, bytes] = {}
    _merge(payload, client_files(phone / "local", phone / "remote"))
    _merge(payload, client_files(watch / "local", watch / "remote"))
    if previous is not None:
        _merge(payload, read_remote(previous))
    require(sum(map(len, payload.values())) <= MAX_TREE_BYTES,
            f"Combined tree exceeds {MAX_TREE_BYTES} byte supported limit")
    # No writes to the final output happen until every source has passed validation.
    with tempfile.TemporaryDirectory(prefix=".wardrobe-host-", dir=parent) as scratch:
        staged = Path(scratch) / "remote"
        for relative, data in sorted(payload.items()):
            target = staged / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(data)
        # Cooperating staging calls use this short exclusive sibling claim.
        lock = parent / f".{destination.name}.wardrobe-host-lock"
        try:
            lock.mkdir()
        except FileExistsError as error:
            raise ValueError(f"Another staging operation owns output lock: {lock}") from error
        try:
            require(not destination.exists() and not destination.is_symlink(), f"Output appeared during staging: {destination}")
            os.rename(staged, destination)
        finally:
            lock.rmdir()
    return {"files": len(payload), "bytes": sum(map(len, payload.values())),
            "catalogues": sum(path.startswith("catalogues/") for path in payload),
            "objects": sum(path.startswith("objects/") for path in payload)}


def verify(remote: Path, phone: Path, watch: Path) -> dict:
    """Read-only check of what each supported client requires from a staged tree."""
    remote = safe_root(remote)
    staged = read_remote(remote, validate_content=False)
    clients = {}
    for label, root in (("phone", phone), ("watch", watch)):
        expected = client_files(root / "local", root / "remote")
        missing, corrupt = [], []
        for path, data in expected.items():
            actual = staged.get(path)
            if actual is None:
                missing.append(path)
            elif actual != data:
                corrupt.append(path)
        clients[label] = {"ok": not missing and not corrupt, "missing": missing, "corrupt": corrupt}
    return {"ok": all(client["ok"] for client in clients.values()), "clients": clients}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_subparsers(dest="action", required=True)
    build = actions.add_parser("stage", help="stage a fresh complete remote tree")
    build.add_argument("phone", type=Path, help="phone export root")
    build.add_argument("watch", type=Path, help="Watch export root")
    build.add_argument("output", type=Path, help="new output directory")
    build.add_argument("--previous", type=Path, help="previous remote tree to retain")
    check = actions.add_parser("verify", help="check a staged tree against both clients")
    check.add_argument("remote", type=Path)
    check.add_argument("phone", type=Path)
    check.add_argument("watch", type=Path)
    args = parser.parse_args()
    try:
        if args.action == "stage":
            print(json.dumps(stage(args.phone, args.watch, args.output, args.previous), indent=2))
        else:
            result = verify(args.remote, args.phone, args.watch)
            print(json.dumps(result, indent=2))
            if not result["ok"]:
                raise ValueError("Staged tree is incomplete or corrupt")
    except (OSError, ValueError, KeyError, TypeError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
