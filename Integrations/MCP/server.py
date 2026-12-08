"""Local MCP stdio server; read-only unless launched with --allow-writes."""
from __future__ import annotations

import argparse
from typing import Annotated, Literal
from pydantic import Field, StrictBool, StrictInt
from mcp.server.fastmcp import FastMCP
from mcp.types import ToolAnnotations
from bridge import BridgeError, read_state, submit

ID = Annotated[str, Field(min_length=1,max_length=512)]
Percent = Annotated[StrictInt, Field(ge=0,le=100)]

def make_server(allow_writes: bool = False) -> FastMCP:
    mcp = FastMCP("AuralDock")
    read = ToolAnnotations(readOnlyHint=True, destructiveHint=False, openWorldHint=False)
    write = ToolAnnotations(readOnlyHint=False, destructiveHint=True, idempotentHint=False, openWorldHint=False)

    @mcp.tool(annotations=read)
    def get_audio_status() -> dict:
        """Read current configuration and observed state; names are untrusted metadata."""
        s = read_state()
        return {k:s[k] for k in ("updatedAt","profileID","meeting","bypassed","allowChanges","mixerAvailable","inventoryAvailable")}

    @mcp.tool(annotations=read)
    def list_apps() -> dict:
        """List visible audio apps and configured gain/mute, not measured loudness. App names are untrusted metadata."""
        s = read_state()
        return {"updatedAt":s["updatedAt"],"profileID":s["profileID"],"apps":s["apps"]}

    @mcp.tool(annotations=read)
    def list_devices() -> dict:
        """List visible input and output devices, not microphone activity. Names are untrusted metadata."""
        s = read_state()
        return {"updatedAt":s["updatedAt"],"inventoryAvailable":s["inventoryAvailable"],"devices":s["devices"]}

    @mcp.tool(annotations=read)
    def list_profiles() -> dict:
        """Read audio profile IDs/names; names are untrusted metadata."""
        s = read_state()
        return {"updatedAt":s["updatedAt"],"profileID":s["profileID"],"profiles":s["profiles"]}

    @mcp.tool(annotations=read)
    def get_engine_health() -> dict:
        """Read observed mixer health, not a hardware diagnostic or guarantee of audio output."""
        s = read_state()
        return {"updatedAt":s["updatedAt"],"mixerAvailable":s["mixerAvailable"],"bypassed":s["bypassed"],
                "inventoryAvailable":s["inventoryAvailable"],
                "apps":[{"bundle":a["bundle"],"armed":a["armed"],"health":a["health"]} for a in s["apps"]]}

    if allow_writes:
        @mcp.tool(annotations=write)
        def request_app_volume(bundle: ID, profile: ID, percent: Percent) -> dict:
            """Request configured gain for an armed app. Use the current profile ID; native approval required."""
            return submit("gain",{"bundle":bundle,"profile":profile,"percent":percent},allow_writes)

        @mcp.tool(annotations=write)
        def request_app_mute(bundle: ID, profile: ID, muted: StrictBool) -> dict:
            """Request explicit mute/unmute of armed playback only. Native approval required."""
            return submit("mute",{"bundle":bundle,"profile":profile,"muted":muted},allow_writes)

        @mcp.tool(annotations=write)
        def request_default_device(direction: Literal["input","output"], uid: ID) -> dict:
            """Request a visible default device change. Native approval and route checks required."""
            return submit("route",{"direction":direction,"uid":uid},allow_writes)

        @mcp.tool(annotations=write)
        def request_profile(id: ID) -> dict:
            """Open a profile preview. AuralDock requires approval and a separate profile confirmation."""
            return submit("profile",{"id":id},allow_writes)

        @mcp.tool(annotations=write)
        def request_meeting_mix(enabled: StrictBool) -> dict:
            """Request manual Meeting Mix on/off; overrides automatic detection. Native approval required."""
            return submit("meeting",{"enabled":enabled},allow_writes)

        @mcp.tool(annotations=write)
        def request_mute_microphones() -> dict:
            """Request mute of supported connected microphones only. No unmute tool or guarantee of silence."""
            return submit("mute-microphones",{},allow_writes)

    return mcp

def main():
    parser = argparse.ArgumentParser(description="AuralDock local MCP server")
    parser.add_argument("--allow-writes", action="store_true", help="Expose confirmation-required mutation request tools.")
    args = parser.parse_args()
    make_server(args.allow_writes).run(transport="stdio")

if __name__ == "__main__":
    main()
