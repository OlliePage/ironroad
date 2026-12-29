"""Says inside a picture's own file that an image model made it, and keeps that said.

    python3 tools/art/picture_label.py PICTURE.png ...          what each file says
    python3 tools/art/picture_label.py --check                  refuses a picture from an image model that does not say so
    python3 tools/art/picture_label.py --say made --credit "Made with Apple Image Playground" PICTURE.png ...

The label is IPTC's Digital Source Type (https://cv.iptc.org/newscodes/digitalsourcetype/) and a credit, in the XMP packet
of the PNG. Only that packet is written: every other byte of the file, and so every pixel, stays as it was.

It is OUR label. It is not Apple's, and it proves nothing: a picture copied from a window brings no label with it, so what
the maker wrote in its own file is not known here. Apple forbids taking such labels off (macOS 27 licence, 6E xi). So:

- Take a picture out of Image Playground with Share, as a file. Never copy it from the window.
- Keep that file as it came, beside its `.prompt.txt`. A signed label holds for that file alone and ends with the first
  change, so the tools here refuse to go on from one until somebody has read it and labelled a working copy.
- A hidden watermark cannot be seen from here. Nothing here says whether a picture has one.

`tools/content/rights.json` names the pictures that need the label ("label"), so `--check` finds a new one too.
"""
from __future__ import annotations

import argparse
import fnmatch
import json
from pathlib import Path
import re
import struct
import subprocess
import sys
from xml.sax.saxutils import escape, unescape
import zlib

ROOT = Path(__file__).resolve().parents[2]
RIGHTS = ROOT / "tools/content/rights.json"
SIGNATURE = b"\x89PNG\r\n\x1a\n"
KEY = b"XML:com.adobe.xmp\0"
TERMS = "http://cv.iptc.org/newscodes/digitalsourcetype/"
KINDS = {
    "made": "trainedAlgorithmicMedia",      # an image model made it; trimmed, cut out or made smaller since
    "part": "compositeSynthetic",           # put together from pieces, at least one of them made by an image model
}
SIGNED = {"caBX"}                           # where a PNG keeps signed content credentials (C2PA)
HARMLESS = {"exif:PixelXDimension", "exif:PixelYDimension"}     # what macOS writes when it converts a picture: its size


class LabelError(RuntimeError):
    """The file holds something that must not be lost without somebody reading it."""


def chunks(data: bytes) -> list[tuple[str, bytes]]:
    if data[:8] != SIGNATURE:
        raise LabelError("not a PNG")
    at, found = 8, []
    while at < len(data):
        size, = struct.unpack(">I", data[at:at + 4])
        found.append((data[at + 4:at + 8].decode("latin1"), data[at:at + 12 + size]))
        at += 12 + size
    return found


def body(chunk: bytes) -> bytes:
    return chunk[8:-4]


def is_packet(name: str, chunk: bytes) -> bool:
    return name == "iTXt" and body(chunk).startswith(KEY)


def packets(data: bytes) -> list[str]:
    found = []
    for name, chunk in chunks(data):
        if is_packet(name, chunk):
            rest = body(chunk)[len(KEY):]
            zipped, words = rest[0], rest[2:].split(b"\0", 2)[2]
            found.append((zlib.decompress(words) if zipped else words).decode("utf-8"))
    return found


def read(path) -> dict | None:
    """What the picture says of itself: its kind and its credit. None when it says nothing."""
    for packet in packets(Path(path).read_bytes()):
        kind = re.search(re.escape(TERMS) + r"(\w+)", packet)
        if kind:
            credit = re.search(r"<photoshop:Credit>(.*?)</photoshop:Credit>", packet, re.S)
            return {"kind": kind[1], "credit": unescape(credit[1]) if credit else ""}
    return None


def signed(path) -> bool:
    return any(name in SIGNED for name, _ in chunks(Path(path).read_bytes()))


def packet(kind: str, credit: str) -> bytes:
    words = ('<x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">'
             '<rdf:Description rdf:about="" xmlns:Iptc4xmpExt="http://iptc.org/std/Iptc4xmpExt/2008-02-29/"'
             ' xmlns:photoshop="http://ns.adobe.com/photoshop/1.0/">'
             f"<Iptc4xmpExt:DigitalSourceType>{TERMS}{kind}</Iptc4xmpExt:DigitalSourceType>"
             f"<photoshop:Credit>{escape(credit)}</photoshop:Credit>"
             "</rdf:Description></rdf:RDF></x:xmpmeta>")
    inside = b"iTXt" + KEY + b"\0\0\0\0" + words.encode("utf-8")
    return struct.pack(">I", len(inside) - 4) + inside + struct.pack(">I", zlib.crc32(inside))


def label(path, kind: str, credit: str) -> None:
    """Write the label into the file. `kind` is IPTC's word. Every chunk but the packet is copied as it stands."""
    if kind not in KINDS.values() or not credit:
        raise LabelError(f"{path}: say what it is ({', '.join(KINDS.values())}) and who or what made it")
    path = Path(path)
    data = path.read_bytes()
    if signed(path):
        raise LabelError(f"{path}: it carries a signed label, which any change would break. Label a copy and keep this file.")
    for old in packets(data):
        kept = set(re.findall(r"<(\w+:\w+)[ >]", old)) - {"x:xmpmeta", "rdf:RDF", "rdf:Description"} - HARMLESS
        if kept - {"Iptc4xmpExt:DigitalSourceType", "photoshop:Credit"}:
            raise LabelError(f"{path}: it already says {', '.join(sorted(kept))}. Read that before writing over it.")
    parts = [(name, chunk) for name, chunk in chunks(data) if not is_packet(name, chunk)]
    first = next(i for i, (name, _) in enumerate(parts) if name == "IDAT")
    path.write_bytes(SIGNATURE + b"".join(c for _, c in parts[:first]) + packet(kind, credit) + b"".join(c for _, c in parts[first:]))


def carry(source, made) -> None:
    """Give the made file the label of the picture it was made from. A source without one stops the work."""
    said = read(source)
    if signed(source):
        raise LabelError(f"{source}: it carries a signed label. Work from a labelled copy, and keep this file as it came.")
    if not said:
        raise LabelError(f"{source}: it does not say what made it. Label it first: tools/art/picture_label.py --say ...")
    label(made, said["kind"], said["credit"])


def owed() -> list[str]:
    """Every shipped or source picture that rights.json says must carry the label."""
    entries = [e for e in json.loads(RIGHTS.read_text(encoding="utf-8"))["files"] if e.get("label")]
    done = subprocess.run(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--", "app/sources", *sum((e["label"] for e in entries), [])],
                          cwd=ROOT, check=True, capture_output=True, text=True)
    patterns = [p for e in entries for p in e["paths"] + e["label"]]
    found = sorted({p for p in done.stdout.split("\0") if p.endswith(".png") and (ROOT / p).is_file()
                    and any(fnmatch.fnmatchcase(p, one) for one in patterns)})
    if not found:
        raise LabelError(f"{RIGHTS} names no picture that needs a label. Has it changed shape?")
    return found


def problems() -> list[str]:
    return [f"{p}: an image model made it, and the file does not say so" for p in owed() if not read(ROOT / p)]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--say", choices=KINDS)
    parser.add_argument("--credit", default="")
    parser.add_argument("pictures", nargs="*")
    options = parser.parse_args()
    if options.check:
        found = problems()
        print("\n".join(found) if found else f"{len(owed())} pictures from an image model, and every file says so.")
        return 1 if found else 0
    for one in options.pictures:
        if options.say:
            label(one, KINDS[options.say], options.credit)
        said = read(one)
        print(f"{one}: " + (f"{said['kind']}, {said['credit']!r}" if said else "says nothing") + (", signed" if signed(one) else ""))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except LabelError as error:
        sys.exit(f"PROBLEM: {error}")
