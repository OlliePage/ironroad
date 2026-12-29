#!/usr/bin/env python3
"""Relocate a main Git checkout and its worktrees without changing their work.

Create a plan outside every directory being moved, pause all writers, then apply
that same manifest. Atomic same-filesystem renames preserve ignored files and
permissions too. The private manifest backs up indexes, binary diffs, and changed
or untracked files. It contains local paths and must not be committed or published.

This does not stop processes, rewrite application settings, discard build caches,
install apps, change refs, or edit conversation history. Re-running apply resumes
an interrupted relocation; it never rolls files back over newer work.
"""

import argparse
from contextlib import contextmanager
from datetime import datetime, timezone
import fcntl
import hashlib
import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import sys


class RelocationError(RuntimeError):
    pass


def git(path, *args):
    result = subprocess.run(["git", "--no-optional-locks", "-C", str(path), *args],
                            capture_output=True, env={**os.environ, "GIT_OPTIONAL_LOCKS": "0"})
    if result.returncode:
        raise RelocationError(f"Git failed in {path}: {result.stderr.decode(errors='replace').strip()}")
    return result.stdout


def digest(data):
    return hashlib.sha256(data).hexdigest()


def file_digest(path):
    value = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            value.update(block)
    return value.hexdigest()


def inside(path, root):
    return path == root or root in path.parents


def exists(path):
    return path.exists() or path.is_symlink()


def identity(path):
    value = path.stat()
    return [value.st_dev, value.st_ino]


def absolute(path):
    # Resolve existing parent symlinks without silently accepting a symlink root.
    path = Path(path).expanduser().absolute()
    if path.is_symlink():
        raise RelocationError(f"Use the real directory, not a symlink: {path}")
    return path.resolve()


def write_json(path, value):
    temporary = path.with_suffix(".tmp")
    with temporary.open("w", encoding="utf-8") as handle:
        os.chmod(temporary, 0o600)
        json.dump(value, handle, indent=2, ensure_ascii=True)
        handle.write("\n")
        handle.flush()
        os.fsync(handle.fileno())
    temporary.replace(path)


def write_private(path, data):
    with path.open("xb") as handle:
        os.chmod(path, 0o600)
        handle.write(data)


def worktrees(root):
    records = []
    for block in git(root, "worktree", "list", "--porcelain", "-z").split(b"\0\0"):
        if not block:
            continue
        row = {}
        for field in block.split(b"\0"):
            key, _, value = field.partition(b" ")
            row[os.fsdecode(key)] = os.fsdecode(value)
        if "worktree" in row:
            records.append(row)
    return records


def refs(root):
    return git(root, "for-each-ref", "--format=%(refname) %(objectname) %(symref)")


def git_state(root):
    return {
        "head": git(root, "rev-parse", "HEAD").decode().strip(),
        "headName": git(root, "rev-parse", "--symbolic-full-name", "HEAD").decode().strip(),
        "status": digest(git(root, "status", "--porcelain=v1", "-z", "--untracked-files=all")),
        "indexEntries": digest(git(root, "ls-files", "--stage", "-z")),
        "stagedDiff": digest(git(root, "diff", "--cached", "--binary", "--full-index", "--no-ext-diff")),
        "unstagedDiff": digest(git(root, "diff", "--binary", "--full-index", "--no-ext-diff")),
    }


def file_state(path):
    if not exists(path):
        return {"kind": "absent"}
    value = path.lstat()
    mode = stat.S_IMODE(value.st_mode)
    if path.is_symlink():
        return {"kind": "symlink", "target": os.readlink(path), "mode": mode}
    if path.is_file():
        return {"kind": "file", "sha256": file_digest(path), "size": value.st_size, "mode": mode}
    raise RelocationError(f"Changed or untracked non-file needs a separate plan: {path}")


def changed_paths(root):
    paths = set()
    for args in [("diff", "--name-only", "-z", "HEAD"),
                 ("diff", "--cached", "--name-only", "-z"),
                 ("diff", "--name-only", "-z"),
                 ("ls-files", "--others", "--exclude-standard", "-z")]:
        paths.update(os.fsdecode(p) for p in git(root, *args).split(b"\0") if p)
    return sorted(paths)


def snapshot(root, directory):
    directory.mkdir(mode=0o700)
    state = git_state(root)
    commands = {
        "status.bin": ("status", "--porcelain=v1", "-z", "--untracked-files=all"),
        "index-entries.bin": ("ls-files", "--stage", "-z"),
        "staged.patch": ("diff", "--cached", "--binary", "--full-index", "--no-ext-diff"),
        "unstaged.patch": ("diff", "--binary", "--full-index", "--no-ext-diff"),
    }
    for name, args in commands.items():
        write_private(directory / name, git(root, *args))
    administration = Path(os.fsdecode(git(root, "rev-parse", "--absolute-git-dir")).strip())
    admin_files = {}
    for name in ["HEAD", "index", "commondir", "gitdir", "config.worktree"]:
        source = administration / name
        if source.is_file():
            raw = source.read_bytes()
            write_private(directory / f"admin-{name}", raw)
            admin_files[name] = digest(raw)
    files = {}
    backups = directory / "files"
    backups.mkdir(mode=0o700)
    for number, relative in enumerate(changed_paths(root)):
        source = root / relative
        value = file_state(source)
        if value["kind"] == "file":
            backup = backups / str(number)
            shutil.copyfile(source, backup)
            os.chmod(backup, 0o600)
            if file_digest(backup) != value["sha256"]:
                raise RelocationError(f"File changed while being backed up: {source}")
            value["backup"] = str(backup.relative_to(directory))
        files[relative] = value
    if git_state(root) != state:
        raise RelocationError(f"Work changed while planning: {root}. Pause writers and make a fresh plan.")
    return {"git": state, "files": files, "adminDirectory": str(administration),
            "adminFiles": admin_files, "snapshot": directory.name, "identity": identity(root)}


def processes(roots):
    """Report names/CWDs only: command lines can contain credentials."""
    if shutil.which("lsof") is None:
        return {"available": False, "entries": []}
    result = subprocess.run(["lsof", "-n", "-P", "-d", "cwd", "-F", "pcn"],
                            capture_output=True, text=True)
    rows, current = [], {}
    for line in result.stdout.splitlines():
        if line.startswith("p"):
            current = {"pid": int(line[1:])}
        elif line.startswith("c"):
            current["command"] = line[1:]
        elif line.startswith("n") and any(inside(Path(line[1:]), root) for root in roots):
            rows.append({**current, "cwd": line[1:]})
    return {"available": result.returncode in [0, 1], "entries": rows}


@contextmanager
def updater_lock(common):
    path = common / "ironroad-updates" / "update.lock"
    if not path.exists():
        yield
        return
    with path.open("r") as handle:
        try:
            fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as error:
            raise RelocationError("An app update is running. Wait for it to finish before relocation.") from error
        yield


def check_git_locks(common):
    locks = list(common.glob("*.lock")) + list((common / "worktrees").glob("*/*.lock"))
    if locks:
        raise RelocationError("Git lock files exist; resolve the owning operation first: " +
                              ", ".join(str(path) for path in locks))


def validate_targets(source, destination, operations):
    if inside(destination, source) or inside(source, destination):
        raise RelocationError("Source and destination must be separate directories.")
    seen = set()
    for operation in operations:
        old, new = Path(operation["source"]), Path(operation["destination"])
        if exists(new):
            raise RelocationError(f"Destination already exists: {new}")
        if old != source and inside(new, destination) and exists(source / new.relative_to(destination)):
            raise RelocationError(f"Destination will already exist after the root move: {new}")
        key = str(new).casefold()
        if key in seen:
            raise RelocationError(f"Destination collision: {new}")
        seen.add(key)
        ancestor = new.parent
        while not ancestor.exists():
            ancestor = ancestor.parent
        if old.stat().st_dev != ancestor.stat().st_dev:
            raise RelocationError("Only atomic same-filesystem relocation is supported.")


def create_plan(source, destination, manifest_directory, container=None, container_destination=None):
    source, destination, directory = map(absolute, [source, destination, manifest_directory])
    if not (source / ".git").is_dir() or (source / ".git").is_symlink():
        raise RelocationError("Source must be the main checkout with its own .git directory.")
    if source != Path(os.fsdecode(git(source, "rev-parse", "--show-toplevel")).strip()).resolve():
        raise RelocationError("Source is not the main checkout root.")
    if exists(directory):
        raise RelocationError(f"Manifest directory already exists; use apply/verify or a fresh path: {directory}")
    common = source / ".git"
    listed = worktrees(source)
    operations = [{"source": str(source), "destination": str(destination), "identity": identity(source)}]
    mapping = {str(Path(row["worktree"])): str(destination / Path(row["worktree"]).relative_to(source))
               if inside(Path(row["worktree"]), source) else row["worktree"] for row in listed}
    containers = []
    if container:
        container = absolute(container)
        if inside(container, source) or inside(source, container):
            raise RelocationError("The legacy container must be outside the main checkout.")
        children = [Path(row["worktree"]) for row in listed if inside(Path(row["worktree"]), container)]
        if not children:
            raise RelocationError("No registered worktrees belong to the requested container.")
        if container_destination:
            target = absolute(container_destination)
            if inside(target, container) or inside(container, target) or inside(target, source):
                raise RelocationError("Container destination must be separate from the source directories.")
            operations.append({"source": str(container), "destination": str(target), "identity": identity(container)})
            for child in children:
                mapping[str(child)] = str(target / child.relative_to(container))
        else:
            if set(container.iterdir()) != set(children) or any(child.parent != container for child in children):
                raise RelocationError("Container has other contents. Preserve the whole container with --container-destination.")
            existing = {Path(value).name.casefold() for value in mapping.values()
                        if Path(value).parent == destination / ".claude/worktrees"}
            for child in children:
                if child.name.casefold() in existing or exists(source / ".claude/worktrees" / child.name):
                    raise RelocationError(f"Worktree name collision: {child.name}; choose --container-destination.")
                existing.add(child.name.casefold())
                target = destination / ".claude/worktrees" / child.name
                mapping[str(child)] = str(target)
                operations.append({"source": str(child), "destination": str(target), "identity": identity(child)})
            containers.append(str(container))
    elif container_destination:
        raise RelocationError("--container-destination requires --worktree-container.")
    validate_targets(source, destination, operations)
    all_roots = [Path(operation["source"]) for operation in operations] + [Path(path) for path in containers]
    if any(inside(directory, path) for path in all_roots) or any(
            inside(directory, Path(op["destination"])) for op in operations):
        raise RelocationError("Keep the preservation manifest outside all relocated directories.")
    for row in listed:
        path = Path(row["worktree"])
        if not path.is_dir() or path.is_symlink() or "prunable" in row:
            raise RelocationError(f"Missing, symlinked, or prunable worktree needs repair first: {path}")
        if b"160000 " in git(path, "ls-files", "--stage", "-z"):
            raise RelocationError(f"Submodules need a separate recursive relocation plan: {path}")
    with updater_lock(common):
        check_git_locks(common)
        directory.mkdir(mode=0o700, parents=True)
        before_refs = refs(source)
        write_private(directory / "refs.txt", before_refs)
        write_private(directory / "git-config", (common / "config").read_bytes())
        snapshots = []
        for number, row in enumerate(listed):
            path = Path(row["worktree"])
            value = snapshot(path, directory / f"worktree-{number:03d}")
            value.update(source=str(path), destination=mapping[str(path)])
            snapshots.append(value)
        if refs(source) != before_refs or worktrees(source) != listed:
            raise RelocationError("Refs or worktree registration changed while planning. Make a fresh plan.")
        manifest = {"schema": 1, "phase": "planned", "createdAt": datetime.now(timezone.utc).isoformat(),
                    "source": str(source), "destination": str(destination), "operations": operations,
                    "emptyContainers": containers, "worktrees": snapshots, "registry": listed,
                    "refsSHA256": digest(before_refs), "gitConfigSHA256": file_digest(common / "config"),
                    "processes": processes(all_roots), "completedOperations": []}
        write_json(directory / "manifest.json", manifest)
    return manifest


def read_manifest(directory):
    directory = absolute(directory)
    manifest = json.loads((directory / "manifest.json").read_text())
    if manifest.get("schema") != 1:
        raise RelocationError("Unsupported manifest schema.")
    return directory, manifest


def verify_snapshot(path, row):
    if identity(path) != row["identity"]:
        raise RelocationError(f"Worktree directory identity changed: {path}")
    current = git_state(path)
    differences = [name for name, value in row["git"].items() if current.get(name) != value]
    if differences:
        raise RelocationError(f"Worktree changed since the plan ({', '.join(differences)}): {path}")
    for relative, original in row["files"].items():
        expected = {key: value for key, value in original.items() if key != "backup"}
        if file_state(path / relative) != expected:
            raise RelocationError(f"File content or mode changed since the plan: {path / relative}")
    admin = Path(os.fsdecode(git(path, "rev-parse", "--absolute-git-dir")).strip())
    for name in ["HEAD", "index"]:
        if name in row["adminFiles"] and file_digest(admin / name) != row["adminFiles"][name]:
            raise RelocationError(f"Raw Git {name} changed since the plan: {path}")


def verify(directory, manifest=None):
    if manifest is None:
        directory, manifest = read_manifest(directory)
    root = Path(manifest["destination"])
    if exists(Path(manifest["source"])):
        raise RelocationError("Original checkout path still exists.")
    if digest(refs(root)) != manifest["refsSHA256"]:
        raise RelocationError("Git refs changed since the plan.")
    if file_digest(root / ".git/config") != manifest["gitConfigSHA256"]:
        raise RelocationError("Repository Git configuration changed since the plan.")
    registered = {row["worktree"] for row in worktrees(root)}
    expected = {row["destination"] for row in manifest["worktrees"]}
    if registered != expected:
        raise RelocationError("Repaired worktree registration does not match the plan.")
    common = (root / ".git").resolve()
    for row in manifest["worktrees"]:
        path = Path(row["destination"])
        actual = Path(os.fsdecode(git(path, "rev-parse", "--path-format=absolute", "--git-common-dir")).strip())
        if actual.resolve() != common:
            raise RelocationError(f"Worktree points at the wrong common repository: {path}")
        verify_snapshot(path, row)
    return {"worktrees": len(expected), "refsPreserved": True, "workPreserved": True}


def relocate_one(operation):
    old, new = Path(operation["source"]), Path(operation["destination"])
    if exists(old) and exists(new):
        raise RelocationError(f"Both relocation paths exist; refusing to overwrite: {old}, {new}")
    if exists(new):
        if identity(new) != operation["identity"]:
            raise RelocationError(f"Destination is a different directory: {new}")
        return
    if not exists(old) or identity(old) != operation["identity"]:
        raise RelocationError(f"Source directory is missing or changed: {old}")
    new.parent.mkdir(parents=True, exist_ok=True)
    os.rename(old, new)


def resume_preflight(root, manifest):
    # A crash can leave Git links temporarily stale. Repair the observed current
    # paths first, then reject any new work before performing another rename.
    current_paths = []
    for row in manifest["worktrees"]:
        old, new = Path(row["source"]), Path(row["destination"])
        candidates = {path for path in [old, new] if exists(path)}
        if len(candidates) != 1:
            raise RelocationError(f"Both relocation paths exist or neither is present: {old}, {new}")
        path = candidates.pop()
        if path.is_symlink() or identity(path) != row["identity"]:
            raise RelocationError(f"Worktree directory identity changed: {path}")
        current_paths.append(path)
    git(root, "worktree", "repair", *[str(path) for path in current_paths if path != root])
    if digest(refs(root)) != manifest["refsSHA256"] or file_digest(root / ".git/config") != manifest["gitConfigSHA256"]:
        raise RelocationError("Refs or Git configuration changed during interrupted relocation.")
    if {row["worktree"] for row in worktrees(root)} != {str(path) for path in current_paths}:
        raise RelocationError("Worktree membership changed during interrupted relocation.")
    for path, row in zip(current_paths, manifest["worktrees"]):
        verify_snapshot(path, row)


def apply(directory, writers_paused=False):
    if not writers_paused:
        raise RelocationError("Pause Git, builds, app updates, and editing tasks; then pass --writers-paused.")
    directory, manifest = read_manifest(directory)
    lock_path = directory / "relocation.lock"
    with lock_path.open("a+") as lock:
        os.chmod(lock_path, 0o600)
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as error:
            raise RelocationError("This relocation is already running.") from error
        if manifest["phase"] == "complete":
            return verify(directory, manifest)
        source, destination = Path(manifest["source"]), Path(manifest["destination"])
        current_root = source if exists(source) else destination
        with updater_lock(current_root / ".git"):
            check_git_locks(current_root / ".git")
            if manifest["phase"] == "planned":
                if worktrees(source) != manifest["registry"] or digest(refs(source)) != manifest["refsSHA256"]:
                    raise RelocationError("Refs or worktrees changed since planning. Create a fresh plan.")
                if file_digest(source / ".git/config") != manifest["gitConfigSHA256"]:
                    raise RelocationError("Git configuration changed since planning. Create a fresh plan.")
                validate_targets(source, destination, manifest["operations"])
                for row in manifest["worktrees"]:
                    verify_snapshot(Path(row["source"]), row)
                manifest["phase"] = "moving"
                write_json(directory / "manifest.json", manifest)
            else:
                resume_preflight(current_root, manifest)
            for number, operation in enumerate(manifest["operations"]):
                relocate_one(operation)
                if number not in manifest["completedOperations"]:
                    manifest["completedOperations"].append(number)
                write_json(directory / "manifest.json", manifest)
            manifest["phase"] = "repairing"
            write_json(directory / "manifest.json", manifest)
            # Explicitly include nested checkouts, the updater source, and external
            # worktrees that did not move. Repair fixes both administrative links.
            git(destination, "worktree", "repair", *[row["destination"] for row in manifest["worktrees"]
                                                     if row["destination"] != str(destination)])
            result = verify(directory, manifest)
            for container in manifest["emptyContainers"]:
                path = Path(container)
                if path.exists():
                    try:
                        path.rmdir()  # Empty directories only; never recursive deletion.
                    except OSError as error:
                        raise RelocationError(f"Relocation verified, but legacy container is not empty: {path}") from error
            manifest.update(phase="complete", completedAt=datetime.now(timezone.utc).isoformat(), verification=result)
            write_json(directory / "manifest.json", manifest)
            return result


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    plan = commands.add_parser("plan", help="Inspect and snapshot; do not move any directory.")
    plan.add_argument("source")
    plan.add_argument("destination")
    plan.add_argument("--manifest", required=True, help="New private evidence directory outside all moved paths.")
    plan.add_argument("--worktree-container", help="Legacy container of registered worktrees to consolidate.")
    plan.add_argument("--container-destination", help="Move the whole legacy container instead of consolidating.")
    run = commands.add_parser("apply", help="Apply or resume a previously inspected plan.")
    run.add_argument("--manifest", required=True)
    run.add_argument("--writers-paused", action="store_true", help="Assert that all editing/build/update tasks are paused.")
    check = commands.add_parser("verify", help="Verify paths, Git links, refs, indexes, and preserved work.")
    check.add_argument("--manifest", required=True)
    args = parser.parse_args(argv)
    try:
        if args.command == "plan":
            manifest = create_plan(args.source, args.destination, args.manifest,
                                   args.worktree_container, args.container_destination)
            print(f"Plan saved: {Path(args.manifest).resolve() / 'manifest.json'}")
            print(f"{len(manifest['worktrees'])} worktrees; {len(manifest['operations'])} directory moves.")
            for operation in manifest["operations"]:
                print(f"  {operation['source']} -> {operation['destination']}")
            print(f"Processes with a source CWD: {len(manifest['processes']['entries'])}; inspect the manifest before applying.")
        else:
            result = apply(args.manifest, args.writers_paused) if args.command == "apply" else verify(args.manifest)
            print(f"Verified {result['worktrees']} worktrees; refs, indexes, and working changes preserved.")
    except (RelocationError, OSError, ValueError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
