"""چیدمان و ارسال فوری؛ همهٔ ارسال‌ها ساختگی‌اند و هیچ چراغی تغییر نمی‌کند."""
import json
from pathlib import Path
import sys
import tempfile
import threading
from types import SimpleNamespace
import unittest
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from server import Application, validate_module, module_ui

class MosaicTests(unittest.TestCase):
    def test_phone_mqtt_callback_bypasses_queue_without_waiting_for_its_own_thread(self):
        with tempfile.TemporaryDirectory() as folder:
            app=Application(folder,'test-only','')
            m=app.store.save_module(dict(id='lights-test',name='چراغ',protocol='legacy_lights_v1',
                route='local',request_topic='test/lights',response_topic='test/result',polling=False))
            calls=[]
            def never_wait(**kwargs):
                self.fail('MQTT callback must not wait on its own thread')
            app.collector.clients['local']=SimpleNamespace(_thread=threading.current_thread())
            app.collector.publish=lambda *args: calls.append(args) or SimpleNamespace(wait_for_publish=never_wait)
            root='homa/'+app.store.setting('installation')
            data=dict(client_id='phone-test123',request_id='request-test123',confirm=True,
                schema_revision=module_ui(m,None)['revision'],values={'LampCommand':1})
            app.collector.on_message('local',SimpleNamespace(topic=root+'/modules/lights-test/settings',
                payload=json.dumps(data).encode(),retain=False))
            self.assertEqual(len(app.collector.jobs),0)
            self.assertEqual(json.loads(calls[0][-1]),dict(type='CMD',Lamp=1))
            reply=json.loads(calls[-1][-1])
            self.assertTrue(reply['sent']);self.assertFalse(reply['queued'])
            self.assertFalse(reply['device_acknowledged'])
            self.assertEqual(reply['request_id'],data['request_id'])
            app.store.db.close()
    def test_layout_roundtrip_and_validation(self):
        data=dict(id='tile',name='کارت',request_topic='test/info',response_topic='test/result',
                  tile_width=560,tile_height=820,order=2)
        m=validate_module(data)
        self.assertEqual((m['tile_width'],m['tile_height']),(560,820))
        changed=validate_module(dict(data,tile_width=700,tile_height=900,order=1))
        self.assertEqual(module_ui(m,None)['revision'],module_ui(changed,None)['revision'])
        for size in (True,0,319,1801):
            with self.assertRaises(ValueError):validate_module(dict(data,tile_width=size))
    def test_light_bypasses_collector_queue_and_never_persists_command(self):
        with tempfile.TemporaryDirectory() as folder:
            app=Application(folder,'test-only','')
            m=app.store.save_module(dict(id='lights-test',name='چراغ',protocol='legacy_lights_v1',
                route='local',request_topic='test/lights',response_topic='test/result',polling=False))
            calls=[]
            app.collector.publish=lambda *args: calls.append(args) or SimpleNamespace(wait_for_publish=lambda **kw:None,is_published=lambda:True)
            revision=module_ui(m,None)['revision']
            result=app.collector.apply_values(m['id'],dict(confirm=True,schema_revision=revision,values={'LampCommand':1}))
            self.assertTrue(result['sent']);self.assertFalse(result['queued'])
            self.assertEqual(len(app.collector.jobs),0)
            self.assertEqual(json.loads(calls[0][-1]),dict(type='CMD',Lamp=1))
            self.assertNotIn('parameter_values',next(x for x in app.store.modules() if x['id']==m['id']))
            app.store.db.close()

if __name__=='__main__':unittest.main()
