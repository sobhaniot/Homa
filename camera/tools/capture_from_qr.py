"""خواندن محلی QR مالک و دریافت تصویر؛ اطلاعات ورود فقط در حافظه استفاده می‌شود."""
import argparse
import base64
import json
import pathlib
import subprocess
import sys
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/'vendor'/'python-packages'))
import zxingcpp
from PIL import Image
import capture_v380

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('image', help='Path to owner-provided V380 share QR image')
parser.add_argument('--seconds', type=int, default=12)
args = parser.parse_args()
barcode = zxingcpp.read_barcode(Image.open(args.image))
if not barcode or not barcode.text.startswith('HSS^'):
    raise SystemExit('Unsupported or unreadable share QR')
share = json.loads(base64.b64decode(barcode.text.split('^',1)[1]))
operation = Cipher(algorithms.AES(base64.b64decode(share['akey'])), modes.ECB()).decryptor()
plain = operation.update(bytes.fromhex(share['msg'])) + operation.finalize()
padding = plain[-1]
if not 1 <= padding <= 16 or plain[-padding:] != bytes([padding])*padding:
    raise SystemExit('Unsupported QR encryption or invalid padding')
user_encoded, password_encoded = plain[:-padding].decode().split('#',1)
username = base64.b64decode(user_encoded).decode()
password = base64.b64decode(password_encoded).decode()
# شناسهٔ QR باید با دستگاه موردنظر این پروژه یکسان باشد.
if share['did'] != 24455575:
    raise SystemExit('QR belongs to a different camera')
sys.argv = [__file__,'--id',str(share['did']),'--seconds',str(args.seconds)]
capture_v380.main(password_override=password, username_override=username)
subprocess.run(['C:/ffmpeg/bin/ffmpeg.exe','-hide_banner','-loglevel','error','-y',
    '-f','h264','-i',str(ROOT/'reports'/'capture.h264'),'-frames:v','1',
    str(ROOT/'reports'/'snapshot.jpg')],check=True,timeout=30)
print('Snapshot saved:', ROOT/'reports'/'snapshot.jpg')
