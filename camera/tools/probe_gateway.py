"""آزمون واقعی دریافت رمزگذاری‌شده از LAN یا مسیر بروکر خارجی."""
import argparse
import base64
import json
from pathlib import Path
import secrets
import sys
import threading
import time
import urllib.request
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

root=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root/'vendor'/'python-packages'))
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--route',choices=('local','mqtt'),required=True)
parser.add_argument('--op',choices=('frame','catalog'),default='frame')
args=parser.parse_args()
config=json.loads((root/'.local'/'gateway.json').read_text(encoding='utf8'))
aes=AESGCM(base64.b64decode(config['key']))
rid,viewer=secrets.token_hex(16),secrets.token_hex(16)
request={'op':args.op,'camera':'living-room','rid':rid,'viewer':viewer,'ts':time.time()}
nonce=secrets.token_bytes(12)
box=base64.b64encode(nonce+aes.encrypt(nonce,json.dumps(request).encode(),b'homa-camera-v1:request')).decode()
if args.route=='local':
    opener=urllib.request.build_opener(urllib.request.ProxyHandler({}))
    reply=json.loads(opener.open(urllib.request.Request('http://192.168.1.55:8095/v1/request',
        data=json.dumps({'box':box}).encode(),headers={'Content-Type':'application/json'}),timeout=12).read())['box']
else:
    import paho.mqtt.client as mqtt
    broker=config['mqtt']
    client=mqtt.Client(mqtt.CallbackAPIVersion.VERSION2,client_id='camera-probe-'+secrets.token_hex(5))
    client.tls_set()
    event=threading.Event()
    replies=[]
    def connected(c,u,f,r,p):
        if r==0:
            c.subscribe(broker['topic']+'/response/'+viewer,qos=1)
    def subscribed(c,u,mid,reasons,properties):
        c.publish(broker['topic']+'/request',box,qos=1,retain=False)
    def received(c,u,message):
        replies.append(message.payload.decode())
        event.set()
    client.on_connect=connected
    client.on_subscribe=subscribed
    client.on_message=received
    client.connect(broker['host'],broker['port'],30)
    client.loop_start()
    success=event.wait(25)
    client.disconnect()
    client.loop_stop()
    if not success:
        raise SystemExit('External broker response timed out')
    reply=replies[0]
data=base64.b64decode(reply)
response=json.loads(aes.decrypt(data[:12],data[12:],b'homa-camera-v1:response'))
assert response['rid']==rid and abs(time.time()-response['ts'])<30
if response.get('error'):
    raise SystemExit(response['error'])
if 'jpeg' in response:
    image=base64.b64decode(response['jpeg'])
    assert image.startswith(b'\xff\xd8') and image.endswith(b'\xff\xd9')
    target=root/'reports'/('gateway-'+args.route+'.jpg')
    target.write_bytes(image)
    print(json.dumps({'route':args.route,'jpeg_bytes':len(image),
        'frame_age_seconds':round(time.time()-response['captured_at'],2),'saved':str(target)}))
else:
    print(json.dumps({'route':args.route,'cameras':response.get('cameras')},ensure_ascii=True))
