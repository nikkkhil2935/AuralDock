import { showToast, Toast } from "@raycast/api";
import { request } from "./bridge";
export default async function Command() {
  try { await request({op:"mute-microphones"}); }
  catch { await showToast({style:Toast.Style.Failure,title:"Could not open AuralDock"}); }
}
