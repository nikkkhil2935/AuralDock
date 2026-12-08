import { Action, ActionPanel, Form, List, Icon, showToast, Toast } from "@raycast/api";
import { useEffect, useState } from "react";
import { readState, request, State, App } from "./bridge";

function GainForm({app,profile}:{app:App;profile:string}) {
  const [error,setError]=useState<string>();
  return <Form actions={<ActionPanel><Action.SubmitForm title="Request Volume Change" onSubmit={async (v:{percent:string})=>{
    if(!/^\d{1,3}$/.test(v.percent)||Number(v.percent)>100){setError("Enter a whole number from 0 to 100.");return;}
    await send({op:"gain",bundle:app.bundle,profile,percent:String(Number(v.percent))});
  }}/></ActionPanel>}>
    <Form.TextField id="percent" title="Volume (%)" defaultValue={String(app.percent)} error={error} onChange={()=>setError(undefined)}/>
  </Form>;
}
async function send(fields:Record<string,string>) {
  try { await request(fields); } catch { await showToast({style:Toast.Style.Failure,title:"Could not open AuralDock",message:"Check that the app is installed."}); }
}
export default function Command() {
  const [state,setState]=useState<State>();
  const [loading,setLoading]=useState(true);
  const [error,setError]=useState("");
  async function reload(){
    setLoading(true);
    try{setState(await readState());setError("");}
    catch{setState(undefined);setError("Open AuralDock and enable Raycast Integration in Automation settings.");}
    finally{setLoading(false);}
  }
  useEffect(()=>{void reload();const timer=setInterval(()=>void reload(),5000);return()=>clearInterval(timer);},[]);
  return <List isLoading={loading} searchBarPlaceholder="Search apps, devices and profiles...">
    {!state ? <List.EmptyView title="AuralDock state unavailable" description={error} actions={<ActionPanel>
      <Action title="Request Refresh" onAction={()=>send({op:"refresh"})}/>
      <Action title="Reload State" onAction={reload}/>
    </ActionPanel>}/> : <>
      <List.Section title="Managed Applications">
        {state.apps.map(app=><List.Item key={app.bundle} icon={app.muted?Icon.Muted:Icon.Speaker} title={app.name}
          subtitle={app.armed?(app.muted?"Muted":"Managed"):"Mixing not enabled"}
          accessories={[{text:app.percent+"%"}]}
          actions={<ActionPanel>
            {app.armed&&!state.bypassed&&<>
              <Action.Push title="Set Volume" target={<GainForm app={app} profile={state.profileID}/>}/>
              <Action title={app.muted?"Unmute":"Mute"} onAction={()=>send({op:"mute",bundle:app.bundle,profile:state.profileID,muted:String(!app.muted)})}/>
              <ActionPanel.Submenu title="Volume Presets">{[0,25,50,75,100].map(percent=><Action key={percent} title={percent+"%"} onAction={()=>send({op:"gain",bundle:app.bundle,profile:state.profileID,percent:String(percent)})}/>)}</ActionPanel.Submenu>
            </>}
            <Action title="Reload State" onAction={reload}/>
          </ActionPanel>}/>)}
      </List.Section>
      {["input","output"].map(direction=><List.Section key={direction} title={direction==="input"?"Input Devices":"Output Devices"}>
        {state.devices.filter(d=>d.direction===direction).map(device=><List.Item key={direction+device.uid} title={device.name}
          accessories={device.selected?[{text:"Default"}]:[]} actions={<ActionPanel>
            {!state.bypassed&&<Action title="Request Default Device" onAction={()=>send({op:"route",direction,uid:device.uid})}/>}
            <Action title="Reload State" onAction={reload}/>
          </ActionPanel>}/>)}
      </List.Section>)}
      <List.Section title="Profiles">
        {state.profiles.map(profile=><List.Item key={profile.id} title={profile.name} accessories={profile.id===state.profileID?[{text:"Active"}]:[]}
          actions={<ActionPanel>{!state.bypassed&&<Action title="Preview Profile in AuralDock" onAction={()=>send({op:"profile",id:profile.id})}/>}
            <Action title="Reload State" onAction={reload}/></ActionPanel>}/>)}
      </List.Section>
      <List.Section title="Quick Controls">
        <List.Item title={state.meeting?"Turn Meeting Mix Off":"Turn Meeting Mix On"} actions={<ActionPanel>
          {!state.bypassed&&<Action title="Request Meeting Mix Change" onAction={()=>send({op:"meeting",enabled:String(!state.meeting)})}/>}
          <Action title="Reload State" onAction={reload}/></ActionPanel>}/>
        <List.Item title="Mute Supported Microphones" actions={<ActionPanel><Action title="Request Microphone Mute" onAction={()=>send({op:"mute-microphones"})}/></ActionPanel>}/>
        <List.Item title="Refresh AuralDock State" actions={<ActionPanel><Action title="Request Refresh" onAction={()=>send({op:"refresh"})}/><Action title="Reload State" onAction={reload}/></ActionPanel>}/>
      </List.Section>
    </>}
  </List>;
}
