"""Verify held-source integrity; never run generation or interpret art approval."""

from __future__ import annotations

import argparse
import hashlib
from html.parser import HTMLParser
import json
import os
from pathlib import Path
import re
import struct
import subprocess
from urllib.parse import unquote, urlsplit


class Gallery(HTMLParser):
    def __init__(self) -> None:
        super().__init__()
        self.cards: list[dict[str, str | None]] = []
        self.links: list[str] = []
        self.text: list[str] = []

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        values = dict(attrs)
        if tag == "article":
            self.cards.append(values)
        for name in ("href", "src"):
            if values.get(name):
                self.links.append(values[name])

    def handle_data(self, data: str) -> None:
        self.text.append(data)


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--git", action="store_true", help="Also compare all pinned historical Git blobs and correction parent.")
    args = parser.parse_args()
    directory = Path(__file__).resolve().parent
    root = directory.parents[4]
    manifest = json.loads((directory / "preservation.json").read_text())
    assert manifest["status"] == "QA HOLD"
    assert len(manifest["files"]) == manifest["source_file_count"] == 93
    total = 0
    preserved: set[Path] = set()
    unique: set[str] = set()
    icons = 0
    for entry in manifest["files"]:
        path = (root / entry["preserved_path"]).resolve()
        assert path.is_relative_to(directory)
        assert path not in preserved
        preserved.add(path)
        content = path.read_bytes()
        assert len(content) == entry["bytes"], path
        assert hashlib.sha256(content).hexdigest() == entry["sha256"], path
        unique.add(entry["sha256"])
        assert entry["source_head"] == manifest["source_heads"][entry["lineage"]]
        if entry["original_path"].endswith((".md", ".html")):
            assert entry["role"] == "historical-text" and path.name.endswith(".historical.txt")
        if path.suffix == ".png":
            assert content[:8] == b"\x89PNG\r\n\x1a\n"
            assert content[12:16] == b"IHDR"
            width, height = struct.unpack_from(">II", content, 16)
            assert width > 0 and height > 0
            if path.name.endswith("-64.png"):
                assert (width, height, content[25]) == (64, 64, 6), path
                icons += 1
        if args.git:
            historical = subprocess.check_output(["git", "show", entry["source_head"] + ":" + entry["original_path"]], cwd=root)
            assert historical == content, path
            blob = subprocess.check_output(["git", "rev-parse", entry["source_head"] + ":" + entry["original_path"]], cwd=root).decode().strip()
            assert blob == entry["git_blob"], path
        total += len(content)
    assert len(unique) == 93
    assert total == manifest["source_bytes"] == 20_225_778
    assert total <= manifest["source_copy_budget_bytes"] == 32 * 1024 * 1024
    assert icons == 17
    assert preserved == {p.resolve() for p in (directory / "archive").rglob("*") if p.is_file()}
    archive26 = directory / "archive/pr219"
    historical26 = json.loads((archive26 / "lift-art-batch-26-preservation.json").read_text())
    pinned = 0
    for candidate in historical26["assets"]:
        for suffix, key in ((".png", "original_sha256"), ("-64.png", "icon_sha256")):
            assert digest(archive26 / (candidate["id"] + suffix)) == candidate[key]
            pinned += 1
    assert pinned == 16
    assert manifest["correction_parent"] == manifest["source_heads"]["218"]
    if args.git:
        parent = subprocess.check_output(["git", "rev-parse", manifest["source_heads"]["218 correction"] + "^"], cwd=root).decode().strip()
        assert parent == manifest["correction_parent"]
    for inherited in manifest["inherited_correction_sidecars"]:
        assert inherited["correction_source_head"] == manifest["source_heads"]["218 correction"]
        assert inherited["inherited_from_head"] == manifest["correction_parent"]
        target = (root / inherited["preserved_target"]).resolve()
        adjacent = root / inherited["adjacent_link"]
        assert adjacent.is_symlink() and os.readlink(adjacent) == inherited["relative_target"]
        assert adjacent.resolve() == target
        assert target in preserved
        assert len(target.read_bytes()) == inherited["bytes"]
        assert digest(target) == inherited["sha256"]
        if args.git:
            correction_bytes = subprocess.check_output(["git", "show", inherited["correction_source_head"] + ":" + inherited["correction_original_path"]], cwd=root)
            assert correction_bytes == target.read_bytes()
    expected_links = {root / e["adjacent_link"] for e in manifest["inherited_correction_sidecars"]}
    assert {p for p in (directory / "archive").rglob("*") if p.is_symlink()} == expected_links
    for name in ("clean-and-jerk.png", "clean-and-jerk-64.png", "clean-and-jerk.prompt.txt"):
        assert digest(directory / "archive/pr218" / name) != digest(directory / "archive/pr218-correction-9aecafda" / name)
    assert len(manifest["candidates"]) == 25
    assert sum(c["lineage"] == "218 correction" for c in manifest["candidates"]) == 1
    for candidate in manifest["candidates"]:
        assert candidate["status"] == "QA HOLD" and not candidate["approved"] and not candidate["integrated"]
        for name in ("original", "prompt", "inspection_icon"):
            if candidate[name]:
                assert (root / candidate[name]).resolve() in preserved
    gallery = Gallery()
    gallery.feed((directory / "index.html").read_text())
    assert len(gallery.cards) == 25
    assert all(card.get("data-status") == "QA HOLD" for card in gallery.cards)
    assert sum(card.get("data-lineage") == "218 correction" for card in gallery.cards) == 1
    assert "".join(gallery.text).count("QA HOLD — UNAPPROVED") == 25
    links = 0
    receipt = root / "docs/operations/2026-10-15-held-lift-source-preservation.md"
    for path in (directory / "index.html", directory / "README.md", receipt):
        content = path.read_text()
        targets = re.findall(r"(?:src|href)=[\"']([^\"']+)", content)
        targets += re.findall(r"\]\(([^)]+)\)", content)
        for target in targets:
            parsed = urlsplit(target)
            if parsed.scheme or not parsed.path:
                continue
            resolved = (path.parent / unquote(parsed.path)).resolve()
            assert resolved.is_relative_to(root) and resolved.exists(), (path, target)
            links += 1
    documents = [p for p in directory.rglob("*") if p.is_file() and not p.is_relative_to(directory / "archive")]
    document_bytes = sum(p.stat().st_size for p in documents) + receipt.stat().st_size
    assert document_bytes <= manifest["new_document_budget_bytes"] == 256 * 1024
    print(f"Preservation: 93 unique blobs / {total:,} bytes; 16 batch-26 pins; 17 icon IHDRs; 25 QA HOLD cards; {links} current links; {document_bytes:,} document bytes.")
    if args.git:
        print("Historical Git comparisons: 93/93 exact; correction parent and both inherited sidecars match.")
    print("No anatomy, hard-alpha decoding, owner selection or runtime qualification is claimed.")


if __name__ == "__main__":
    main()
