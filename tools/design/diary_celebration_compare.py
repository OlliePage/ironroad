#!/usr/bin/env python3
"""Side-by-side frames of the diary celebration: the approved prototype
beside the native app (nt-diary-celebration, visual parity).

Three subcommands, each safe to rerun:

  ref      Renders the prototype's own frames in headless Chrome. The page
           is driven over the DevTools protocol (a stdlib client below), with
           the prototype's `dcDebug` clock frozen and advanced by hand, so a
           frame is the exact beat time asked for rather than wherever real
           time happened to land.
  app      Launches the DEBUG review screen on a dedicated simulator at the
           same beat time (`--ironroad-diary-celebration-review` plus the
           IRONROAD_DIARY_CELEBRATION_REVIEW_* variables) and screenshots it.
  compose  Puts each pair side by side, prototype left, both at one height.
  casket   Screenshots the Roadwarden casket reveal and the opened sealed
           casket, and sets each beside an earlier screenshot of the same
           screen (the gold-light rework).
  casket-overlay
           Draws the casket opening polygons from RewardLightView.swift over
           the source art, to check the trace by eye.

The prototype's beat clock and the app's elapsed clock share an origin
(0 ms = the dim starts), so `tier@1300` means the same moment in both.
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import shutil
import socket
import struct
import subprocess
import tempfile
import time
import urllib.request
from pathlib import Path

# Public execution always enters the shared owner before any producer or device effect.
if __name__ == '__main__' and '_IRONROAD_MANAGED_WORKER' not in globals():
    import runpy as _lifecycle_runpy
    raise SystemExit(_lifecycle_runpy.run_path(
        str(Path(__file__).resolve().parents[2] / 'tools/qa/lifecycle_adapter.py')
    )['entry']('diary'))

CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
BUNDLE_ID = "uk.co.ollie.ironroad"

# (name, prototype variant, app review kind, beat ms). The app has no
# single-task "Road" book with a three-row list, so `three` maps to the
# three-task session and `task` to the single task.
FRAMES = [
    ("task-mid", "task", "task", 800),
    ("task-settled", "task", "task", 1600),
    ("three-mid", "three", "session", 900),
    ("three-settled", "three", "session", 1600),
    ("tier-mid", "tier", "tier", 1300),
    ("tier-settled", "tier", "tier", 3500),
    ("diary-mid", "diary", "diary", 2600),
    ("diary-settled", "diary", "diary", 4500),
]

REF_STYLE = """<style id="refonly">
main{padding:0!important;max-width:none!important;margin:0!important}
header.top,.panel,.hud,.caption{display:none!important}
.layout{display:block!important}
.stagecell{position:static!important;display:block!important}
#stage{border-radius:0!important;box-shadow:none!important}
html,body{overflow:hidden!important;background:#000}
</style>
</head>"""

REF_DRIVER = """<script id="refdriver">
window.refPlay = (variant, ms) => {
  document.querySelector('[data-play=' + variant + ']').click();
  dcDebug.frozen = true;
  dcDebug.advance(620 + ms);
  return document.fonts.check('16px "Pixelify Sans"');
};
</script>
</body>"""


# ---------------------------------------------------------------- DevTools


class DevTools:
    """Just enough of a WebSocket client to speak the DevTools protocol."""

    def __init__(self, ws_url: str):
        host_port, path = ws_url[len("ws://") :].split("/", 1)
        host, port = host_port.split(":")
        self.sock = socket.create_connection((host, int(port)), timeout=30)
        key = base64.b64encode(os.urandom(16)).decode()
        self.sock.sendall(
            (
                f"GET /{path} HTTP/1.1\r\nHost: {host_port}\r\nUpgrade: websocket\r\n"
                f"Connection: Upgrade\r\nSec-WebSocket-Key: {key}\r\n"
                "Sec-WebSocket-Version: 13\r\n\r\n"
            ).encode()
        )
        response = b""
        while b"\r\n\r\n" not in response:
            response += self.sock.recv(1)
        if b" 101 " not in response.split(b"\r\n", 1)[0]:
            raise RuntimeError(response.decode(errors="replace"))
        self.next_id = 0

    def _recv_exact(self, n: int) -> bytes:
        data = b""
        while len(data) < n:
            chunk = self.sock.recv(n - len(data))
            if not chunk:
                raise ConnectionError("DevTools socket closed")
            data += chunk
        return data

    def _recv_message(self) -> str:
        payload = b""
        while True:
            first, second = self._recv_exact(2)
            length = second & 0x7F
            if length == 126:
                length = struct.unpack(">H", self._recv_exact(2))[0]
            elif length == 127:
                length = struct.unpack(">Q", self._recv_exact(8))[0]
            payload += self._recv_exact(length)
            if first & 0x80:
                return payload.decode()

    def call(self, method: str, **params):
        self.next_id += 1
        body = json.dumps(
            {"id": self.next_id, "method": method, "params": params}
        ).encode()
        mask = os.urandom(4)
        header = bytes([0x81])
        if len(body) < 126:
            header += bytes([0x80 | len(body)])
        elif len(body) < 65536:
            header += bytes([0x80 | 126]) + struct.pack(">H", len(body))
        else:
            header += bytes([0x80 | 127]) + struct.pack(">Q", len(body))
        self.sock.sendall(
            header + mask + bytes(b ^ mask[i % 4] for i, b in enumerate(body))
        )
        while True:
            message = json.loads(self._recv_message())
            if message.get("id") == self.next_id:
                if "error" in message:
                    raise RuntimeError(f"{method}: {message['error']}")
                return message.get("result", {})


def free_port() -> int:
    with socket.socket() as probe:
        probe.bind(("127.0.0.1", 0))
        return probe.getsockname()[1]


def ref(args) -> None:
    out = args.out
    out.mkdir(parents=True, exist_ok=True)
    page = out / "proto.html"
    source = args.prototype.read_text()
    page.write_text(
        source.replace("</head>", REF_STYLE, 1).replace("</body>", REF_DRIVER, 1)
    )
    port = free_port()
    profile = out / "chrome-profile"
    chrome = subprocess.Popen(
        [
            CHROME,
            "--headless=new",
            "--disable-gpu",
            "--hide-scrollbars",
            f"--remote-debugging-port={port}",
            f"--user-data-dir={profile}",
            "--window-size=390,844",
            "about:blank",
        ],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    try:
        for _ in range(50):
            try:
                targets = json.load(
                    urllib.request.urlopen(f"http://127.0.0.1:{port}/json")
                )
                break
            except OSError:
                time.sleep(0.2)
        target = next(t for t in targets if t["type"] == "page")
        tools = DevTools(target["webSocketDebuggerUrl"])
        tools.call("Page.enable")
        tools.call(
            "Emulation.setDeviceMetricsOverride",
            width=390,
            height=844,
            deviceScaleFactor=args.scale,
            mobile=True,
        )
        for name, variant, _, ms in FRAMES:
            if args.only and name not in args.only:
                continue
            tools.call("Page.navigate", url=page.as_uri())
            for _ in range(100):
                ready = tools.call(
                    "Runtime.evaluate",
                    expression="document.readyState === 'complete' && "
                    "typeof window.refPlay === 'function'",
                    returnByValue=True,
                )
                if ready["result"].get("value"):
                    break
                time.sleep(0.1)
            tools.call(
                "Runtime.evaluate",
                expression="document.fonts.ready.then(() => true)",
                awaitPromise=True,
            )
            fonts = tools.call(
                "Runtime.evaluate",
                expression=f"refPlay('{variant}', {ms})",
                returnByValue=True,
            )["result"].get("value")
            # CSS transitions and Web Animations still run on real time; let
            # them finish so the frame shows each element at rest.
            time.sleep(0.9)
            shot = tools.call("Page.captureScreenshot", format="png")
            target_png = out / f"proto-{name}.png"
            target_png.write_bytes(base64.b64decode(shot["data"]))
            print(f"{target_png}  (Pixelify Sans loaded: {fonts})", flush=True)
    finally:
        chrome.terminate()
        chrome.wait(timeout=10)


# ---------------------------------------------------------------- app


def app(args) -> None:
    out = args.out
    out.mkdir(parents=True, exist_ok=True)
    # The launcher supplies registered per-run TMPDIR. A refused external
    # destination fails without allocating unregistered internal staging.
    staging = Path(tempfile.mkdtemp(prefix="diary-celebration-"))
    for name, _, kind, ms in FRAMES:
        if args.only and name not in args.only:
            continue
        subprocess.run(
            ["xcrun", "simctl", "terminate", args.device, BUNDLE_ID],
            capture_output=True,
        )
        env = dict(
            os.environ,
            SIMCTL_CHILD_IRONROAD_DIARY_CELEBRATION_REVIEW_KIND=kind,
            SIMCTL_CHILD_IRONROAD_DIARY_CELEBRATION_REVIEW_MS=str(ms),
        )
        subprocess.run(
            [
                "xcrun",
                "simctl",
                "launch",
                args.device,
                BUNDLE_ID,
                "--ironroad-diary-celebration-review",
            ],
            env=env,
            check=True,
            capture_output=True,
        )
        time.sleep(args.wait)
        staged = staging / f"app-{name}.png"
        subprocess.run(
            ["xcrun", "simctl", "io", args.device, "screenshot", str(staged)],
            check=True,
            capture_output=True,
        )
        shutil.copyfile(staged, out / staged.name)
        print(out / staged.name, flush=True)


# ---------------------------------------------------------------- compose


def compose(args) -> None:
    from PIL import Image, ImageDraw

    args.out.mkdir(parents=True, exist_ok=True)
    height = args.height
    for name, *_ in FRAMES:
        left_path, right_path = (
            args.ref / f"proto-{name}.png",
            args.app / f"app-{name}.png",
        )
        if not (left_path.exists() and right_path.exists()):
            continue
        left, right = (
            Image.open(left_path).convert("RGB"),
            Image.open(right_path).convert("RGB"),
        )
        left = left.resize(
            (round(left.width * height / left.height), height), Image.NEAREST
        )
        right = right.resize(
            (round(right.width * height / right.height), height), Image.LANCZOS
        )
        gap, label = 16, 28
        sheet = Image.new(
            "RGB", (left.width + right.width + gap, height + label), (24, 20, 14)
        )
        sheet.paste(left, (0, label))
        sheet.paste(right, (left.width + gap, label))
        draw = ImageDraw.Draw(sheet)
        draw.text((8, 8), f"PROTOTYPE  {name}", fill=(255, 233, 63))
        draw.text((left.width + gap + 8, 8), f"APP  {name}", fill=(255, 233, 63))
        target = args.out / f"compare-{name}.png"
        sheet.save(target)
        print(target, flush=True)


# ---------------------------------------------------------------- casket

CASKET_CASES = [
    ("roadwarden", ["--ironroad-roadwarden-proof", "--roadwarden-beat=opening"]),
    ("sealed", ["--ironroad-sealed-reward-review"]),
]


def side_by_side(left_path: Path, right_path: Path, target: Path, labels: tuple[str, str], height: int = 1200) -> None:
    from PIL import Image, ImageDraw

    left, right = Image.open(left_path).convert("RGB"), Image.open(right_path).convert("RGB")
    left = left.resize((round(left.width * height / left.height), height), Image.LANCZOS)
    right = right.resize((round(right.width * height / right.height), height), Image.LANCZOS)
    gap, label = 16, 28
    sheet = Image.new("RGB", (left.width + right.width + gap, height + label), (24, 20, 14))
    sheet.paste(left, (0, label))
    sheet.paste(right, (left.width + gap, label))
    draw = ImageDraw.Draw(sheet)
    draw.text((8, 8), labels[0], fill=(255, 233, 63))
    draw.text((left.width + gap + 8, 8), labels[1], fill=(255, 233, 63))
    sheet.save(target)
    print(target, flush=True)


def casket(args) -> None:
    args.out.mkdir(parents=True, exist_ok=True)
    staging = Path(tempfile.mkdtemp(prefix="casket-"))
    befores = {"roadwarden": args.before_roadwarden, "sealed": args.before_sealed}
    for name, launch in CASKET_CASES:
        subprocess.run(["xcrun", "simctl", "terminate", args.device, BUNDLE_ID], capture_output=True)
        subprocess.run(["xcrun", "simctl", "launch", args.device, BUNDLE_ID, *launch], check=True, capture_output=True)
        time.sleep(args.wait)
        staged = staging / f"app-casket-{name}.png"
        subprocess.run(["xcrun", "simctl", "io", args.device, "screenshot", str(staged)], check=True, capture_output=True)
        shutil.copyfile(staged, args.out / staged.name)
        if befores[name]:
            side_by_side(befores[name], staged, args.out / f"compare-casket-{name}.png", ("BEFORE", "AFTER"))


def casket_overlay(args) -> None:
    import re
    from PIL import Image, ImageDraw

    source = args.swift.read_text()
    assets = args.swift.parent / "RoadwardenAssets.xcassets"
    args.out.mkdir(parents=True, exist_ok=True)
    for constant, art in [("roadwardenOpen", "RoadwardenCasketOpen"), ("roadwardenBase", "RoadwardenCasketBase"),
                          ("roadwardenLidInnerFace", "RoadwardenCasketOpen")]:
        block = re.search(rf"static let {constant}[^\[]*\[\(?(.*?)\]\)", source, re.S).group(1)
        points = [(float(x), float(y)) for x, y in re.findall(r"\((\d+), (\d+)\)", block)]
        art_image = Image.open(assets / f"{art}.imageset/{art}.png").convert("RGBA")
        base = Image.new("RGBA", art_image.size, (40, 90, 160, 255))
        base.alpha_composite(art_image)
        overlay = Image.new("RGBA", art_image.size, (0, 0, 0, 0))
        draw = ImageDraw.Draw(overlay)
        draw.polygon(points, fill=(255, 0, 255, 70), outline=(0, 255, 0, 255))
        base.alpha_composite(overlay)
        target = args.out / f"casket-overlay-{constant}.png"
        base.convert("RGB").save(target)
        print(target, flush=True)


def main() -> None:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter, allow_abbrev=False
    )
    sub = parser.add_subparsers(dest="command", required=True)
    r = sub.add_parser("ref", allow_abbrev=False)
    r.add_argument("--prototype", type=Path, required=True)
    r.add_argument("--out", type=Path, required=True)
    r.add_argument("--scale", type=float, default=2)
    r.add_argument("--only", nargs="*")
    r.set_defaults(run=ref)
    a = sub.add_parser("app", allow_abbrev=False)
    a.add_argument("--device", required=True)
    a.add_argument("--out", type=Path, required=True)
    a.add_argument("--wait", type=float, default=3.5)
    a.add_argument("--only", nargs="*")
    a.set_defaults(run=app)
    c = sub.add_parser("compose", allow_abbrev=False)
    c.add_argument("--ref", type=Path, required=True)
    c.add_argument("--app", type=Path, required=True)
    c.add_argument("--out", type=Path, required=True)
    c.add_argument("--height", type=int, default=1200)
    c.set_defaults(run=compose)
    k = sub.add_parser("casket", allow_abbrev=False)
    k.add_argument("--device", required=True)
    k.add_argument("--out", type=Path, required=True)
    k.add_argument("--before-roadwarden", type=Path)
    k.add_argument("--before-sealed", type=Path)
    k.add_argument("--wait", type=float, default=4.0)
    k.set_defaults(run=casket)
    o = sub.add_parser("casket-overlay", allow_abbrev=False)
    o.add_argument("--swift", type=Path, default=Path("Apps/iOS/RewardLightView.swift"))
    o.add_argument("--out", type=Path, required=True)
    o.set_defaults(run=casket_overlay)
    args = parser.parse_args()
    args.run(args)


if __name__ == "__main__":
    main()
