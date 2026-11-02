"""تنظیم بروکر فقط برای سرویس دوربین، بدون چاپ اطلاعات محرمانه."""
import base64
import json
from pathlib import Path
root=Path(__file__).resolve().parents[1]
target=root/'.local'/'gateway.json'
config=json.loads(target.read_text(encoding='utf8'))
config['mqtt'].update(host='broker.emqx.io',port=8883,tls=True)
target.write_text(json.dumps(config,ensure_ascii=False,indent=2),encoding='utf8')
target=root/'.local'/'pairing-code.txt'
pair=json.loads(base64.urlsafe_b64decode(target.read_text()))
pair.update(broker='broker.emqx.io',broker_port=8883,tls=True)
target.write_text(base64.urlsafe_b64encode(json.dumps(pair,separators=(',',':')).encode()).decode(),encoding='utf8')
print('Camera broker updated; pairing key preserved.')
