import { open, showHUD } from "@raycast/api";
import { open as openFile } from "node:fs/promises";
import { constants } from "node:fs";
import { homedir, userInfo } from "node:os";
import { join } from "node:path";

export type App = { bundle: string; name: string; percent: number; muted: boolean; armed: boolean };
export type Device = { uid: string; name: string; direction: "input" | "output"; selected: boolean };
export type State = { version: 1; updatedAt: number; profileID: string; meeting: boolean; bypassed: boolean;
  apps: App[]; devices: Device[]; profiles: { id: string; name: string }[] };
function object(v: unknown): v is Record<string, unknown> { return typeof v === "object" && v !== null && !Array.isArray(v); }
function str(v: unknown): v is string { return typeof v === "string" && v.length > 0 && v.length <= 512 && !/[\u0000-\u001f\u007f]/.test(v); }
function bool(v: unknown): v is boolean { return typeof v === "boolean"; }
function array(v: unknown, max: number, validate: (x: unknown) => boolean): boolean {
  return Array.isArray(v) && v.length <= max && v.every(validate);
}
export function parseState(v: unknown, now = Date.now()/1000): State {
  if (!object(v) || v.version !== 1 || typeof v.updatedAt !== "number" || !Number.isFinite(v.updatedAt) ||
      now-v.updatedAt > 30 || v.updatedAt-now > 5 || !str(v.profileID) || !bool(v.meeting) || !bool(v.bypassed) ||
      !array(v.apps,256,x=>object(x)&&str(x.bundle)&&str(x.name)&&typeof x.percent==="number"&&Number.isInteger(x.percent)&&x.percent>=0&&x.percent<=100&&bool(x.muted)&&bool(x.armed)) ||
      !array(v.devices,256,x=>object(x)&&str(x.uid)&&str(x.name)&&(x.direction==="input"||x.direction==="output")&&bool(x.selected)) ||
      !array(v.profiles,128,x=>object(x)&&str(x.id)&&str(x.name))) throw new Error("AuralDock state is unavailable or stale.");
  const state = v as State;
  if(new Set(state.apps.map(x=>x.bundle)).size!==state.apps.length ||
     new Set(state.devices.map(x=>JSON.stringify([x.direction,x.uid]))).size!==state.devices.length ||
     new Set(state.profiles.map(x=>x.id)).size!==state.profiles.length) throw new Error("Duplicate local state identifiers.");
  return state;
}
export async function readState(): Promise<State> {
  const path=join(homedir(),"Library","Application Support","AuralDock","Raycast","state-v1.json");
  const fd=await openFile(path, constants.O_RDONLY|constants.O_NOFOLLOW|constants.O_NONBLOCK);
  try {
    const info=await fd.stat();
    if (!info.isFile() || info.uid!==userInfo().uid || (info.mode&0o077)!==0 || info.size>262144) throw new Error("Invalid local state file.");
    const bytes=Buffer.alloc(262145);
    let total=0;
    while(total<bytes.length) {
      const {bytesRead}=await fd.read(bytes,total,bytes.length-total,null);
      if(!bytesRead) break;
      total+=bytesRead;
    }
    if(total>262144) throw new Error("State too large.");
    return parseState(JSON.parse(bytes.subarray(0,total).toString("utf8")));
  } finally { await fd.close(); }
}
export async function request(fields: Record<string,string>): Promise<void> {
  const url="auraldock://raycast/v1?"+new URLSearchParams(fields).toString().replace(/\+/g,"%20");
  if(url.length>4096) throw new Error("Request too large.");
  await open(url);
  await showHUD(fields.op==="refresh" ? "Refresh requested in AuralDock" : "Request sent — confirm in AuralDock");
}
