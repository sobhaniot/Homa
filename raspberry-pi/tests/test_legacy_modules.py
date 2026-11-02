"""قرارداد دستگاه‌های قدیمی؛ بدون اتصال یا فرمان به سخت‌افزار."""
import json
import sys
from pathlib import Path
import unittest
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from server import validate_module, module_ui, parameter_command, measurement

def module(protocol,fields=None):
    return validate_module(dict(id='legacy-test',name='آزمون',request_topic='legacy/info',
        response_topic='legacy/result',protocol=protocol,fields=fields or [],polling=False))

class LegacyTests(unittest.TestCase):
    def command(self,m,values,row=None,**extra):
        data=dict(confirm=True,values=values,schema_revision=module_ui(m,row)['revision'])
        data.update(extra)
        return parameter_command(m,row,data)
    def test_light_buttons_and_exact_payloads(self):
        m=module('legacy_lights_v1')
        f=module_ui(m,None)['fields'][0]
        self.assertTrue(f['action']);self.assertIsNone(f['value'])
        self.assertEqual([c['value'] for c in f['choices']],list(range(1,9)))
        for value in range(1,8):
            self.assertEqual(self.command(m,{'LampCommand':value}),dict(type='CMD',Lamp=value))
        self.assertEqual(self.command(m,{'LampCommand':8}),dict(type='SIM'))
    def test_light_rejects_unconfirmed_or_mixed_commands(self):
        m=module('legacy_lights_v1')
        for values in ({'LampCommand':0},{'LampCommand':9},{'LampCommand':True},{'LampCommand':2.5},
                       {'LampCommand':1,'SIM':1},{'Lamp':1}):
            with self.assertRaises(ValueError):self.command(m,values)
        with self.assertRaises(ValueError):self.command(m,{'LampCommand':1},confirm=False)
    def test_light_has_no_invented_state(self):
        m=module('legacy_lights_v1');m['parameter_values']={'LampCommand':3}
        self.assertIsNone(module_ui(m,dict(payload='{"SIM":0,"type":"Info"}'))['fields'][0]['value'])
        self.assertFalse(measurement(m,'{"Lamp":1,"type":"Success"}'))
        self.assertTrue(measurement(m,'{"SIM":0,"type":"Info"}'))
    def test_air_partial_fills_other_thresholds(self):
        fields=[dict(key=k,label=k,type='integer',editable=True,min=0,max=500) for k in ('TempH','TempL','GasH','GasL')]
        m=module('legacy_air_v1',fields)
        row=dict(payload=json.dumps(dict(TempH=18,TempL=28,GasH=200,GasL=20,Temp=23,Gas=182,type='Info')))
        self.assertEqual(self.command(m,{'GasH':210},row),dict(type='Param',TempH=18,TempL=28,GasH=210,GasL=20))
        with self.assertRaises(ValueError):self.command(m,{'GasH':210})
        self.assertFalse(measurement(m,'{"type":"Success"}'))
        self.assertFalse(measurement(m,'{"type":"Info","Temp":22}'))
        self.assertTrue(measurement(m,row['payload']))
    def test_protocol_changes_invalidate_open_form(self):
        a=module('param');b=module('legacy_lights_v1')
        self.assertNotEqual(module_ui(a,None)['revision'],module_ui(b,None)['revision'])
        with self.assertRaises(ValueError):module('unknown-protocol')

if __name__=='__main__':unittest.main()
