import json
import os
from pathlib import Path
import tempfile
import time
import unittest
from bridge import BridgeError, parse_state, command_fields, read_state

def state():
    return {"version":1,"updatedAt":100,"profileID":"work","meeting":False,"bypassed":False,
            "allowChanges":True,"mixerAvailable":True,"inventoryAvailable":True,
            "apps":[{"bundle":"player","name":"Player","percent":65,"armed":True,"muted":False,"health":"rendering"}],
            "devices":[{"uid":"speaker","name":"Speaker","direction":"output","selected":True}],
            "profiles":[{"id":"work","name":"Work"}]}

class BridgeTests(unittest.TestCase):
    def test_state_validation_and_allowlist(self):
        s=state();s["secret"]="not exported";s["apps"][0]["secret"]="not exported"
        parsed=parse_state(json.dumps(s).encode(),100)
        self.assertNotIn("secret",parsed)
        self.assertNotIn("secret",parsed["apps"][0])
        for now in (69,131):
            with self.assertRaises(BridgeError): parse_state(json.dumps(s).encode(),now)
        with self.assertRaises(BridgeError): parse_state(b'{"version":1,"version":1}',100)

    def test_reject_bad_shape_and_duplicate_ids(self):
        for field,value in [("version",True),("allowChanges","true"),("updatedAt",float("nan"))]:
            s=state();s[field]=value
            with self.assertRaises(BridgeError): parse_state(json.dumps(s).encode(),100)
        s=state();s["apps"].append(s["apps"][0])
        with self.assertRaises(BridgeError): parse_state(json.dumps(s).encode(),100)

    def test_double_opt_in_and_stale_profile(self):
        s=state();args={"bundle":"player","profile":"work","percent":1}
        self.assertEqual(command_fields("gain",args,s,True)["percent"],"1")
        with self.assertRaises(BridgeError): command_fields("gain",args,s,False)
        s["allowChanges"]=False
        with self.assertRaises(BridgeError): command_fields("gain",args,s,True)
        s["allowChanges"]=True
        for change in ({"percent":True},{"percent":101},{"percent":1.0},{"profile":"old"},{"bundle":"unknown"}):
            with self.assertRaises(BridgeError): command_fields("gain",{**args,**change},s,True)
        s["apps"][0]["armed"]=False
        with self.assertRaises(BridgeError): command_fields("gain",args,s,True)

    def test_bypass_and_fixed_tools(self):
        s=state();s["bypassed"]=True
        with self.assertRaises(BridgeError): command_fields("meeting",{"enabled":True},s,True)
        self.assertEqual(command_fields("mute-microphones",{},s,True),{"op":"mute-microphones"})
        s["bypassed"]=False
        for op,args in [("unmute-microphones",{}),("route",{"uid":"missing","direction":"input"}),("profile",{"id":"missing"}),("meeting",{"enabled":"true"})]:
            with self.assertRaises(BridgeError): command_fields(op,args,s,True)

    def test_private_state_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory=Path(tmp);directory.chmod(0o700)
            path=directory/"state-v1.json"
            s=state();s["updatedAt"]=time.time()
            path.write_text(json.dumps(s));path.chmod(0o600)
            self.assertEqual(read_state(directory)["profileID"],"work")
            path.chmod(0o644)
            with self.assertRaises(BridgeError): read_state(directory)
            path.unlink()
            target=directory/"other.json";target.write_text(json.dumps(s));target.chmod(0o600)
            path.symlink_to(target)
            with self.assertRaises(BridgeError): read_state(directory)

if __name__=="__main__":
    unittest.main()
