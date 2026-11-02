"""دو کلاینت واقعی روی تاپیک تصادفی آزمایشی؛ هیچ ارتباطی با فرمان ماژول واقعی ندارد."""
import base64
import json
from pathlib import Path
import sys
import tempfile
import threading
import time
import unittest
import uuid
import paho.mqtt.client as mqtt
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from remote_control import RemoteControl


class SecureMqttTests(unittest.TestCase):
    def test_authenticated_roundtrip_and_replay(self):
        with tempfile.TemporaryDirectory() as folder:
            calls=[];channel=RemoteControl(folder,'isolated-test',lambda m,d:calls.append(m) or dict(sent=True,queued=False))
            device='f'*32;pair=channel.provision(device);key=base64.b64decode(pair['key'])
            root='integration/secure/'+uuid.uuid4().hex
            server=mqtt.Client(mqtt.CallbackAPIVersion.VERSION2,client_id='test-server-'+uuid.uuid4().hex[:8])
            client=mqtt.Client(mqtt.CallbackAPIVersion.VERSION2,client_id='test-client-'+uuid.uuid4().hex[:8])
            ready1,ready2,received=threading.Event(),threading.Event(),threading.Event();response=[]
            server.on_connect=lambda c,*_:c.subscribe(root+'/request',0)
            client.on_connect=lambda c,*_:c.subscribe(root+'/response',0)
            server.on_subscribe=lambda *_:ready1.set();client.on_subscribe=lambda *_:ready2.set()
            def inbound(c,u,message):
                result=channel.handle(message.payload.decode(),message.retain)
                if result:c.publish(root+'/response',result[1],qos=0,retain=False)
            server.on_message=inbound
            client.on_message=lambda c,u,m:(response.append(m.payload.decode()),received.set())
            try:
                server.connect('127.0.0.1',1883);client.connect('127.0.0.1',1883);server.loop_start();client.loop_start()
                self.assertTrue(ready1.wait(5));self.assertTrue(ready2.wait(5))
                packet=channel.seal(device,key,dict(op='settings',rid='e'*32,ts=time.time(),installation='isolated-test',module='simulated',data=dict(values=dict(x=1))),'request')
                client.publish(root+'/request',packet,qos=0,retain=False)
                self.assertTrue(received.wait(5));self.assertEqual(calls,['simulated'])
                self.assertNotIn('sent',response[0])
                client.publish(root+'/request',packet,qos=0,retain=False);time.sleep(.3)
                self.assertEqual(calls,['simulated']);self.assertEqual(len(response),1)
            finally:
                server.disconnect();client.disconnect();server.loop_stop();client.loop_stop();channel.db.close()
