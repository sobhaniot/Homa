"""خواندن فقط وضعیت آزمون از VM Service محلی اپ آزمایشی؛ بدون خواندن کلیدها."""
import json
import urllib.parse
import urllib.request
from pathlib import Path
base=(Path(__file__).resolve().parents[1]/'.local'/'probe-vm-url.txt').read_text().strip()
def rpc(method,**parameters):
    with urllib.request.urlopen(base+method+'?'+urllib.parse.urlencode(parameters),timeout=5) as response:
        value=json.load(response)
    if 'error' in value:
        raise RuntimeError(value['error'])
    return value['result']
isolate=rpc('getVM')['isolates'][0]['id']
library=rpc('getIsolate',isolateId=isolate)['rootLib']['id']
classes=rpc('getObject',isolateId=isolate,objectId=library)['classes']
state=next(value for value in classes if value['name']=='_ProbeState')
instances=rpc('getInstances',isolateId=isolate,objectId=state['id'],limit=1)['instances']
if instances:
    fields=rpc('getObject',isolateId=isolate,objectId=instances[0]['id'])['fields']
    lines=next(item['value'] for item in fields if item['name']=='lines')
    values=rpc('getObject',isolateId=isolate,objectId=lines['id'])['elements']
    print(json.dumps([value.get('valueAsString') for value in values],ensure_ascii=True))
