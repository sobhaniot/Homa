"""معرفی دو ماژول تأییدشده به رزبری؛ بدون ارسال فرمان یا تغییر آستانه‌ها."""
import json
from urllib.request import Request, urlopen

BASE='http://127.0.0.1:8080'
def call(path, data=None):
    req=Request(BASE+path, data=None if data is None else json.dumps(data).encode(),
                method='GET' if data is None else 'PUT',headers={'Content-Type':'application/json'})
    with urlopen(req,timeout=10) as response:
        return json.load(response)
def field(key,label,unit='',editable=False):
    item=dict(key=key,label=label,type='text' if key=='IP' else 'integer' if key not in ('Temp','DTempH','DTempL') else 'number',
              visible=True,editable=editable,unit=unit)
    if editable:
        item.update(min=0,max=100 if key.startswith('Temp') else 500,step=1)
    return item

air_fields=[field('Temp','دمای زیرزمین','°C'),field('Gas','مقدار خام سنسور گاز'),
            field('DTempH','بیشینهٔ دمای روز','°C'),field('DTempL','کمینهٔ دمای روز','°C'),
            field('DGasH','بیشینهٔ گاز روز'),field('DGasL','کمینهٔ گاز روز'),
            field('TempH','حد بالای هشدار دما','°C',True),field('TempL','حد پایین هشدار دما','°C',True),
            field('GasH','حد بالای هشدار گاز','',True),field('GasL','حد پایین هشدار گاز','',True),field('IP','آدرس شبکه')]
light_fields=[field('SIM','شبیه‌سازی حضور (۰ خاموش، ۱ روشن)'),field('IP','آدرس شبکه')]
prefix='/eleknow.com/nahbos5672730/'
definitions=[
    dict(id='underground',name='زیرزمین',protocol='legacy_air_v1',order=1,
         request_topic=prefix+'burgerland/13/kitchen/gastemp',interval=60,fields=air_fields),
    dict(id='home-lights',name='چراغ‌های خانه',protocol='legacy_lights_v1',order=2,
         request_topic=prefix+'home/Lamp',interval=30,fields=light_fields)]
existing={m['id']:m for m in call('/api/modules')}
for item in definitions:
    item.update(kind='generic',route='local',response_topic=item['request_topic']+'Result',
                request_payload='{"type":"Info"}',enabled=True,polling=True,timeout=180,
                share='off',columns=2,client_interval=15)
    old=existing.get(item['id'])
    if old:
        if old['request_topic']!=item['request_topic']:
            raise RuntimeError('Existing module has different topic: '+item['id'])
        print('Already registered; not overwritten: '+item['id'])
        continue
    saved=call('/api/modules',item)
    print('Registered: '+item['id'])
