"""Bounded same-user AuralDock bridge. No listener, shell, or audio data."""
from __future__ import annotations

import json
import os
from pathlib import Path
import stat
import subprocess
import threading
import time
from urllib.parse import urlencode, quote

MAX_STATE = 262_144
STATE_DIR = Path.home() / "Library" / "Application Support" / "AuralDock" / "MCP"
_gate = threading.Lock()
_last_request = float("-inf")

class BridgeError(Exception):
    pass

def identifier(value):
    return (isinstance(value, str) and 0 < len(value.encode("utf-8")) <= 512
            and not any(ord(c) < 32 or 127 <= ord(c) <= 159 for c in value))

def boolean(value):
    return type(value) is bool

def valid_rows(rows, limit, key, validator):
    if not isinstance(rows, list) or len(rows) > limit:
        return False
    if not all(isinstance(row, dict) and validator(row) for row in rows):
        return False
    return len({key(row) for row in rows}) == len(rows)

def parse_state(raw: bytes, now: float | None = None) -> dict:
    if len(raw) > MAX_STATE:
        raise BridgeError("State too large.")
    def pairs(items):
        result = {}
        for key, val in items:
            if key in result:
                raise ValueError("duplicate key")
            result[key] = val
        return result
    def reject_constant(_):
        raise ValueError("invalid JSON constant")
    try:
        s = json.loads(raw, object_pairs_hook=pairs, parse_constant=reject_constant)
        now = time.time() if now is None else now
        if not isinstance(s, dict) or type(s.get("version")) is not int or s["version"] != 1:
            raise ValueError("version")
        updated = s.get("updatedAt")
        if type(updated) not in (int,float) or not -5 <= now - updated <= 30:
            raise ValueError("stale")
        if not identifier(s.get("profileID")) or not all(boolean(s.get(k)) for k in
                ("meeting","bypassed","allowChanges","mixerAvailable","inventoryAvailable")):
            raise ValueError("state")
        if not valid_rows(s.get("apps"),256,lambda a:a["bundle"],lambda a:
                identifier(a.get("bundle")) and identifier(a.get("name")) and
                type(a.get("percent")) is int and 0 <= a["percent"] <= 100 and
                boolean(a.get("muted")) and boolean(a.get("armed")) and
                (a.get("health") is None or identifier(a["health"]))):
            raise ValueError("apps")
        if not valid_rows(s.get("devices"),256,lambda d:(d["direction"],d["uid"]),lambda d:
                identifier(d.get("uid")) and identifier(d.get("name")) and
                d.get("direction") in ("input","output") and boolean(d.get("selected"))):
            raise ValueError("devices")
        if not valid_rows(s.get("profiles"),128,lambda p:p["id"],lambda p:
                identifier(p.get("id")) and identifier(p.get("name"))):
            raise ValueError("profiles")
    except (ValueError, TypeError, UnicodeError, OverflowError, RecursionError) as exc:
        raise BridgeError("Invalid or stale AuralDock state. Open AuralDock and enable Local MCP Integration.") from exc
    # Whitelist returned fields. Extra data in the source is never disclosed.
    return {
        "version":1, "updatedAt":updated, "profileID":s["profileID"],
        **{k:s[k] for k in ("meeting","bypassed","allowChanges","mixerAvailable","inventoryAvailable")},
        "apps":[{k:a.get(k) for k in ("bundle","name","percent","muted","armed","health")} for a in s["apps"]],
        "devices":[{k:d[k] for k in ("uid","name","direction","selected")} for d in s["devices"]],
        "profiles":[{k:p[k] for k in ("id","name")} for p in s["profiles"]],
    }

def read_state(directory: Path = STATE_DIR) -> dict:
    """Read only a private regular file, with no symlink following at final components."""
    try:
        dfd = os.open(directory, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
        try:
            ds = os.fstat(dfd)
            if ds.st_uid != os.geteuid() or ds.st_mode & 0o077:
                raise BridgeError("Invalid MCP directory permissions.")
            fd = os.open("state-v1.json", os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=dfd)
            try:
                info = os.fstat(fd)
                if not stat.S_ISREG(info.st_mode) or info.st_uid != os.geteuid() or info.st_mode & 0o077 or info.st_size > MAX_STATE:
                    raise BridgeError("Invalid MCP state file.")
                chunks = bytearray()
                while len(chunks) <= MAX_STATE:
                    block = os.read(fd, min(8192, MAX_STATE + 1 - len(chunks)))
                    if not block:
                        break
                    chunks.extend(block)
                return parse_state(bytes(chunks))
            finally:
                os.close(fd)
        finally:
            os.close(dfd)
    except OSError as exc:
        raise BridgeError("MCP state unavailable. Open AuralDock and enable Local MCP Integration.") from exc

def command_fields(op: str, args: dict, state: dict, writes_enabled: bool) -> dict:
    if not writes_enabled or not state["allowChanges"]:
        raise BridgeError("Write requests are disabled in the client or AuralDock.")
    if state["bypassed"] and op != "mute-microphones":
        raise BridgeError("AuralDock is bypassed. No audio changes requested.")
    if op in ("gain","mute"):
        keys = {"bundle","profile","percent" if op=="gain" else "muted"}
        if set(args) != keys or not identifier(args["bundle"]) or args["profile"] != state["profileID"]:
            raise BridgeError("Invalid app target or stale profile. Read state again.")
        if not any(a["bundle"]==args["bundle"] and a["armed"] for a in state["apps"]):
            raise BridgeError("App is not armed or unavailable.")
        if op=="gain" and (type(args["percent"]) is not int or not 0<=args["percent"]<=100):
            raise BridgeError("Volume must be an integer from 0 to 100.")
        if op=="mute" and not boolean(args["muted"]):
            raise BridgeError("Mute must be a boolean.")
    elif op=="route":
        if set(args)!={"direction","uid"} or args["direction"] not in ("input","output") or not identifier(args["uid"]):
            raise BridgeError("Invalid device request.")
        if not state["inventoryAvailable"] or not any(d["uid"]==args["uid"] and d["direction"]==args["direction"] for d in state["devices"]):
            raise BridgeError("Device unavailable.")
    elif op=="profile":
        if set(args)!={"id"} or not identifier(args["id"]) or not any(p["id"]==args["id"] for p in state["profiles"]):
            raise BridgeError("Profile unavailable.")
    elif op=="meeting":
        if set(args)!={"enabled"} or not boolean(args["enabled"]) or not state["mixerAvailable"]:
            raise BridgeError("Invalid meeting request or mixer unavailable.")
    elif op=="mute-microphones":
        if args:
            raise BridgeError("Unexpected microphone arguments.")
    else:
        raise BridgeError("Unsupported operation.")
    return {"op":op, **{k: str(v).lower() if boolean(v) else str(v) for k,v in args.items()}}

def submit(op: str, args: dict, writes_enabled: bool) -> dict:
    global _last_request
    fields = command_fields(op, args, read_state(), writes_enabled)
    url = "auraldock://mcp/v1?" + urlencode(fields, quote_via=quote, safe="")
    if len(url.encode("utf-8")) > 4096:
        raise BridgeError("Request too large.")
    with _gate:
        now = time.monotonic()
        if now - _last_request < 3:
            raise BridgeError("Request rate limited. Wait for the current confirmation.")
        _last_request = now
        try:
            subprocess.run(["/usr/bin/open","-b","com.auraldock.app",url], check=True,
                           timeout=5, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                           stderr=subprocess.DEVNULL)
        except (OSError, subprocess.SubprocessError) as exc:
            raise BridgeError("Could not dispatch the request to AuralDock.") from exc
    return {"status":"submitted_not_applied",
            "message":"Confirm the request in AuralDock. The outcome is not known to this server.",
            "profilePreviewRequired":op=="profile"}
