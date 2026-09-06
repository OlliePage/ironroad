"""A small client for the blender-mcp addon's socket protocol (art pipeline contract §3.2).

The addon (`blender_mcp_addon`, ahujasid/blender-mcp) listens on
localhost:9876 inside a running Blender and accepts one JSON object per
request, `{"type": <command>, "params": {...}}`, answering with one JSON
object `{"status": "success"|"error", "result"|"message": ...}`. This module
speaks that protocol directly so a script or a test can drive Blender
without the MCP layer, which only a fresh Claude Code session can load.

Usage:
    python tools/art/blender_rpc.py ping
    python tools/art/blender_rpc.py scene
    python tools/art/blender_rpc.py run  path/to/script.py   # execute_code with the file's text
    python tools/art/blender_rpc.py code "import bpy; print(bpy.app.version_string)"
"""
from __future__ import annotations

import json
import socket
import sys
from pathlib import Path
from typing import Any

HOST = "localhost"
PORT = 9876


class BlenderError(RuntimeError):
    pass


def call(command: str, params: dict[str, Any] | None = None, *, host: str = HOST,
         port: int = PORT, timeout: float = 120.0) -> Any:
    """Send one command and return its `result`; raise BlenderError on an error reply."""
    payload = json.dumps({"type": command, "params": params or {}}).encode("utf-8")
    with socket.create_connection((host, port), timeout=timeout) as sock:
        sock.sendall(payload)
        buffer = b""
        while True:
            chunk = sock.recv(65536)
            if not chunk:
                break
            buffer += chunk
            try:
                reply = json.loads(buffer.decode("utf-8"))
            except (UnicodeDecodeError, json.JSONDecodeError):
                continue
            break
        else:  # pragma: no cover
            pass
    if not buffer:
        raise BlenderError("empty reply from Blender")
    reply = json.loads(buffer.decode("utf-8"))
    if reply.get("status") != "success":
        raise BlenderError(reply.get("message", str(reply)))
    return reply.get("result")


def ping(**kw: Any) -> bool:
    return bool(call("ping", **kw).get("pong"))


def scene_info(**kw: Any) -> dict[str, Any]:
    return call("get_scene_info", **kw)


def execute(code: str, **kw: Any) -> Any:
    """Run Python inside Blender; the result carries whatever the addon captured (prints)."""
    return call("execute_code", {"code": code}, **kw)


def run_file(path: Path, **kw: Any) -> Any:
    return execute(Path(path).read_text(encoding="utf-8"), **kw)


def main(argv: list[str]) -> int:
    if len(argv) < 2:
        print(__doc__)
        return 64
    verb = argv[1]
    try:
        if verb == "ping":
            print("pong" if ping() else "no pong")
        elif verb == "scene":
            print(json.dumps(scene_info(), indent=2))
        elif verb == "run":
            print(json.dumps(run_file(Path(argv[2])), indent=2))
        elif verb == "code":
            print(json.dumps(execute(argv[2]), indent=2))
        else:
            print(f"unknown verb {verb}")
            return 64
    except (BlenderError, OSError) as exc:
        print(f"blender: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
