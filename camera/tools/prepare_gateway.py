"""آماده‌سازی تنظیم محرمانهٔ واسط از QR مالک، بدون چاپ کلید یا رمز."""
import base64
import json
from pathlib import Path
import secrets
import sys
from cryptography.hazmat.primitives.ciphers import Cipher,algorithms,modes

root=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root/'vendor'/'python-packages'))
import zxingcpp
from PIL import Image

directory=root/'.local'
directory.mkdir(exist_ok=True)
target=directory/'gateway.json'
if target.exists():
    raise SystemExit('Configuration already exists; keep existing key and pairing')
result=zxingcpp.read_barcode(Image.open(sys.argv[1]))
share=json.loads(base64.b64decode(result.text.split('^',1)[1]))
operation=Cipher(algorithms.AES(base64.b64decode(share['akey'])),modes.ECB()).decryptor()
plain=operation.update(bytes.fromhex(share['msg']))+operation.finalize()
padding=plain[-1]
if not 1<=padding<=16 or plain[-padding:]!=bytes([padding])*padding:
    raise SystemExit('Invalid QR')
user,password=[base64.b64decode(value).decode() for value in plain[:-padding].decode().split('#',1)]
key=base64.b64encode(secrets.token_bytes(32)).decode()
topic='homa-camera/'+secrets.token_hex(16)
config={'key':key,'bind':'0.0.0.0','port':8095,'ffmpeg':'/usr/bin/ffmpeg',
    'mqtt':{'enabled':True,'host':'broker.emqx.io','port':8883,'tls':True,'topic':topic},
    'cameras':[{'id':'living-room','name':'پذیرایی','ip':'192.168.1.14',
        'device_id':share['did'],'username':user,'password':password,'source_fps':2,'refresh_seconds':1}]}
target.write_text(json.dumps(config,ensure_ascii=False,indent=2),encoding='utf8')
pair={'v':1,'key':key,'local':'http://192.168.1.55:8095','broker':'broker.emqx.io',
    'broker_port':8883,'tls':True,'topic':topic}
code=base64.urlsafe_b64encode(json.dumps(pair,separators=(',',':')).encode()).decode()
(directory/'pairing-code.txt').write_text(code,encoding='utf8')
print('Gateway configuration and pairing code created in camera/.local; secrets not printed.')
