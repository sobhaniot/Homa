"""آزمون کلید ساختگی، بازپخش، انقضا و فرمان شبیه‌سازی‌شده؛ بدون تماس با سخت‌افزار."""
import base64
import json
from pathlib import Path
import sys
import tempfile
import unittest
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from remote_control import RemoteControl


class RemoteTests(unittest.TestCase):
    def setUp(self):
        self.folder=tempfile.TemporaryDirectory();self.now=1000;self.calls=[]
        self.remote=RemoteControl(self.folder.name,'test-house',lambda ident,data:self.calls.append((ident,data)) or dict(sent=True,queued=False),clock=lambda:self.now,
          catalog=lambda:dict(version=1,installation='test-house',modules=[dict(id='lights')]))
        self.device='a'*32;self.pair=self.remote.provision(self.device);self.key=base64.b64decode(self.pair['key'])
    def tearDown(self):self.remote.db.close();self.folder.cleanup()
    def packet(self,**extra):
        value=dict(rid='b'*32,ts=self.now,installation='test-house',op='settings',module='lights',data=dict(values=dict(LampCommand=1)))
        value.update(extra);return self.remote.seal(self.device,self.key,value,'request')
    def test_command_and_response_are_authenticated_and_direction_bound(self):
        packet=self.packet();device,reply=self.remote.handle(packet)
        self.assertEqual(device,self.device);self.assertEqual(len(self.calls),1)
        self.assertNotIn('LampCommand',packet);self.assertNotIn('sent',reply)
        self.assertIsNone(self.remote.handle(reply));self.assertEqual(len(self.calls),1)
    def test_duplicate_retained_expired_modified_wrong_key(self):
        packet=self.packet()
        self.assertIsNone(self.remote.handle(packet,True));self.assertEqual(self.calls,[])
        self.remote.handle(packet);self.assertIsNone(self.remote.handle(packet));self.assertEqual(len(self.calls),1)
        for changed in [dict(ts=self.now-31),dict(ts=self.now+31),dict(ts=True),dict(installation='other')]:
            self.assertIsNone(self.remote.handle(self.packet(rid='c'*32,**changed)))
        tampered=json.loads(self.packet(rid='d'*32));box=bytearray(base64.b64decode(tampered['box']));box[0]^=1;tampered['box']=base64.b64encode(box).decode()
        self.assertIsNone(self.remote.handle(json.dumps(tampered)))
        self.assertIsNone(self.remote.handle(self.remote.seal(self.device,bytes(32),dict(rid='f'*32,ts=self.now,op='probe',installation='test-house'),'request')))
        self.assertEqual(len(self.calls),1)
    def test_replay_survives_restart_and_revoke(self):
        packet=self.packet();self.remote.handle(packet);self.remote.db.close()
        self.remote=RemoteControl(self.folder.name,'test-house',lambda *_:self.calls.append('wrong'),clock=lambda:self.now)
        self.assertIsNone(self.remote.handle(packet));self.remote.revoke(self.device)
        self.assertIsNone(self.remote.handle(self.packet(rid='e'*32)));self.assertEqual(len(self.calls),1)
    def test_probe_and_encrypted_catalog_send_no_commands(self):
        self.assertIsNotNone(self.remote.handle(self.packet(op='probe')))
        result=self.remote.handle(self.packet(op='catalog',rid='c'*32))
        self.assertIsNotNone(result);self.assertNotIn('lights',result[1]);self.assertEqual(self.calls,[])
    def test_rate_limit(self):
        for n in range(11):self.remote.handle(self.packet(rid=format(n,'032x')))
        self.assertEqual(len(self.calls),10)
    def test_power_history_is_encrypted_read_only_and_authenticated(self):
        self.remote.power_history=lambda:dict(events=[dict(name='power-test', duration_seconds=60)])
        device, reply=self.remote.handle(self.packet(op='power_history'))
        self.assertEqual(device,self.device)
        self.assertNotIn('power-test',reply)
        self.assertEqual(self.calls,[])
    def test_schema_rejection_is_consumed_without_replay(self):
        def reject(*_):raise ValueError('schema revision mismatch')
        self.remote.apply=reject;packet=self.packet();self.assertIsNotNone(self.remote.handle(packet));self.assertIsNone(self.remote.handle(packet))


if __name__=='__main__':unittest.main()
