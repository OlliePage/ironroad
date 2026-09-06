"""Start Blender with the blender-mcp addon's server listening (art pipeline contract §3.2).

    open -na /Applications/Blender.app --args --python tools/art/blender_start.py

The addon (`blender_mcp_addon`, enabled in the user preferences) exposes the
`blendermcp.start_server` operator; it needs a window, so this only works for
a GUI Blender, never `-b`. The server listens on localhost:9876; check it with
`python tools/art/blender_rpc.py ping`. A Claude Code session started after
`claude mcp add --scope user blender -- uvx blender-mcp` sees the MCP tools;
any session can use the socket client.
"""
import bpy


def _start():
    try:
        bpy.ops.blendermcp.start_server()
        print("BlenderMCP: started on port", bpy.context.scene.blendermcp_port)
    except Exception as exc:  # noqa: BLE001 - report, the timer must not raise
        print("BlenderMCP: start failed:", exc)
    return None  # run once


bpy.app.timers.register(_start, first_interval=1.0)
