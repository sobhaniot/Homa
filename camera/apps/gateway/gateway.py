"""واسط دوربین هما: دریافت V380 و درخواست/پاسخ رمزگذاری‌شده روی LAN و MQTT."""
import argparse
import base64
import collections
import json
import ipaddress
import os
from pathlib import Path
import re
import secrets
import socket
import socketserver
import struct
import subprocess
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
import paho.mqtt.client as mqtt

def exact(connection, count):
    result = bytearray()
    while len(result) < count:
        part = connection.recv(count-len(result))
        if not part:
            raise EOFError('Camera disconnected')
        result.extend(part)
    return bytes(result)

def encrypt_ecb(value, key):
    operation = Cipher(algorithms.AES(key), modes.ECB()).encryptor()
    return operation.update(value)+operation.finalize()


_discovery_lock = threading.Lock()


def discover_camera(device_id, timeout=3):
    """فقط دوربین با شناسهٔ ثبت‌شده را در شبکهٔ محلی پیدا می‌کند."""
    # پورت پاسخ V380 ثابت است؛ جستجوی چند دوربین نباید هم‌زمان آن را بگیرد.
    with _discovery_lock, socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as client:
        client.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
        client.bind(('0.0.0.0', 10009))
        client.settimeout(0.25)
        client.sendto(b'NVDEVSEARCH^100', ('255.255.255.255', 10008))
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            try:
                payload, source = client.recvfrom(8192)
            except socket.timeout:
                continue
            parts = payload.decode('ascii', errors='replace').split('^')
            if len(parts) < 13 or parts[0] != 'NVDEVRESULT' or parts[12] != str(device_id):
                continue
            try:
                address = ipaddress.IPv4Address(source[0])
                reported = ipaddress.IPv4Address(parts[3])
            except ipaddress.AddressValueError:
                continue
            if address == reported and address.is_private and not address.is_loopback:
                return str(address)
    return None

class Camera:
    def __init__(self, config, ffmpeg):
        self.config, self.ffmpeg = config, ffmpeg
        self.lock = threading.Lock()
        self.jpeg, self.timestamp, self.error = None, 0, 'در حال اتصال به دوربین'
        self.stop = threading.Event()
        self.process = None
        self.last_discovery = float('-inf')
        threading.Thread(target=self.run,daemon=True).start()

    def video(self):
        camera = self.config
        password = camera['password'].encode()
        password += bytes(16-len(password)%16)
        random_key = secrets.token_hex(8).encode()
        encrypted = random_key+encrypt_ecb(encrypt_ecb(password,b'macrovideo+*#!^@'),random_key)
        request = bytearray(256)
        struct.pack_into('<IIBII',request,0,1167,1022,2,1,camera['device_id'])
        username = camera['username'].encode()
        if len(username)>31 or len(encrypted)>64:
            raise ValueError('Unsupported credential length')
        request[49:49+len(username)] = username
        request[81:81+len(encrypted)] = encrypted
        with socket.create_connection((camera['ip'],8800),timeout=5) as auth:
            auth.sendall(request)
            reply = exact(auth,256)
        command,result = struct.unpack_from('<II',reply)
        if command != 1168 or result != 1001:
            raise ValueError('Camera authentication rejected: '+str(result))
        if reply[12]>30:
            raise ValueError('Camera requires encrypted-media decoder')
        ticket = struct.unpack_from('<I',reply,13)[0]
        with socket.create_connection((camera['ip'],8800),timeout=7) as stream:
            request = bytearray(256)
            struct.pack_into('<IIIHI',request,0,301,camera['device_id'],0,20,ticket)
            struct.pack_into('<II',request,22,4096,1)
            stream.sendall(request)
            # پاسخ این فریم‌ویر ۴۱۲ بایت تضمین‌شده نیست؛ فقط بخش لازم خوانده می‌شود.
            reply = stream.recv(412)
            if len(reply)<18:
                reply += exact(stream,18-len(reply))
            command,result = struct.unpack_from('<Ii',reply)
            if command!=401 or result not in (1001,402):
                raise ValueError('Camera stream login rejected')
            start = bytearray(256)
            struct.pack_into('<II',start,0,303,result)
            stream.sendall(start)
            frame = bytearray()
            expected = 0
            while not self.stop.is_set():
                header = exact(stream,12)
                if header[0]!=0x7f:
                    continue
                total,index,length = struct.unpack_from('<HHH',header,3)
                if not total or index>=total or length>20000:
                    raise ValueError('Invalid video fragment')
                payload = exact(stream,length)
                if header[1] not in (0,1):
                    continue
                if index==0:
                    frame.clear()
                    expected=0
                if index!=expected:
                    raise ValueError('Missing video fragment')
                expected+=1
                frame.extend(payload)
                if len(frame)>4*1024*1024:
                    raise ValueError('Video frame too large')
                if index==total-1:
                    data = bytes(frame)
                    if data[16:20]==b'\0\0\0\1':
                        data=data[16:]
                    yield data

    def read_jpegs(self, process):
        buffer=bytearray()
        while not self.stop.is_set():
            chunk=os.read(process.stdout.fileno(),8192)
            if not chunk:
                return
            buffer.extend(chunk)
            while True:
                start=buffer.find(b'\xff\xd8')
                end=buffer.find(b'\xff\xd9',max(0,start+2))
                if start<0 or end<0:
                    break
                jpeg=bytes(buffer[start:end+2])
                del buffer[:end+2]
                with self.lock:
                    self.jpeg,self.timestamp,self.error=jpeg,time.time(),None
            if len(buffer)>2*1024*1024:
                buffer.clear()

    def run(self):
        while not self.stop.is_set():
            process=None
            try:
                fps=float(self.config.get('source_fps',2))
                process=subprocess.Popen([self.ffmpeg,'-hide_banner','-loglevel','error',
                    '-f','h264','-i','pipe:0','-an','-vf',f'fps={fps},scale=640:-2',
                    '-q:v','7','-f','image2pipe','-vcodec','mjpeg','pipe:1'],
                    stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=None)
                self.process=process
                threading.Thread(target=self.read_jpegs,args=(process,),daemon=True).start()
                for frame in self.video():
                    process.stdin.write(frame)
                    process.stdin.flush()
            except Exception as error:
                with self.lock:
                    self.error=type(error).__name__+': '+str(error)
                print('Camera unavailable:',self.config['id'],type(error).__name__,flush=True)
            finally:
                if process:
                    process.kill()
                    process.wait()
            # نشانی کشف‌شده فقط در حافظه است؛ رمز و تنظیمات دستگاه تغییر نمی‌کند.
            if not self.stop.is_set() and time.monotonic() - self.last_discovery >= 20:
                self.last_discovery = time.monotonic()
                try:
                    address = discover_camera(self.config['device_id'])
                    if address and address != self.config['ip']:
                        self.config = dict(self.config, ip=address)
                        print('Camera address updated:', self.config['id'], address, flush=True)
                        continue
                except OSError as error:
                    print('Camera discovery unavailable:', type(error).__name__, flush=True)
            self.stop.wait(4)

class Gateway:
    def __init__(self, config):
        self.config=config
        self.aes=AESGCM(base64.b64decode(config['key']))
        self.cameras={c['id']:Camera(c,config.get('ffmpeg','ffmpeg')) for c in config['cameras']}
        self.seen=collections.OrderedDict()
        self.lock=threading.Lock()
        self.client=None

    def seal(self, value):
        nonce=secrets.token_bytes(12)
        ciphertext=self.aes.encrypt(nonce,json.dumps(value,separators=(',',':')).encode(),b'homa-camera-v1:response')
        return base64.b64encode(nonce+ciphertext).decode()

    def open(self, box):
        if not isinstance(box,str) or len(box)>8192:
            raise ValueError('Invalid request')
        data=base64.b64decode(box,validate=True)
        plain=self.aes.decrypt(data[:12],data[12:],b'homa-camera-v1:request')
        request=json.loads(plain)
        rid=request.get('rid','')
        viewer=request.get('viewer','')
        if not re.fullmatch('[a-f0-9]{32}',rid) or not re.fullmatch('[a-f0-9]{32}',viewer):
            raise ValueError('Invalid request identity')
        if abs(time.time()-float(request['ts']))>30:
            raise ValueError('Expired request')
        with self.lock:
            while self.seen and next(iter(self.seen.values()))<time.time()-90:
                self.seen.popitem(last=False)
            if rid in self.seen or len(self.seen)>4096:
                raise ValueError('Repeated request')
            self.seen[rid]=time.time()
        return request

    def answer(self, request):
        response={'rid':request['rid'],'ts':time.time()}
        if request.get('op')=='catalog':
            response['cameras']=[{'id':c['id'],'name':c['name'],
                'refresh_seconds':c.get('refresh_seconds',1)} for c in self.config['cameras']]
        elif request.get('op')=='frame':
            camera=self.cameras.get(request.get('camera'))
            if not camera:
                response['error']='دوربین پیدا نشد'
            else:
                with camera.lock:
                    if not camera.jpeg or time.time()-camera.timestamp>6:
                        response['error']='دوربین در دسترس نیست'
                    else:
                        response.update(jpeg=base64.b64encode(camera.jpeg).decode(),captured_at=camera.timestamp)
        else:
            response['error']='درخواست نامعتبر'
        return self.seal(response)

    def start_mqtt(self):
        broker=self.config.get('mqtt',{})
        if not broker.get('enabled',False):
            return
        self.client=mqtt.Client(mqtt.CallbackAPIVersion.VERSION2,client_id='homa-camera-'+secrets.token_hex(6))
        if broker.get('username'):
            self.client.username_pw_set(broker['username'],broker.get('password',''))
        if broker.get('tls',True):
            self.client.tls_set()
        def connected(client,userdata,flags,reason,properties):
            if reason==0:
                client.subscribe(broker['topic']+'/request',qos=1)
            print('MQTT connection:',reason,flush=True)
        def received(client,userdata,message):
            if message.retain:
                return
            try:
                request=self.open(message.payload.decode())
                response=self.answer(request)
                client.publish(broker['topic']+'/response/'+request['viewer'],response,qos=1,retain=False)
            except Exception:
                pass # دادهٔ بدون کلید معتبر پاسخ یا اطلاعات تشخیصی دریافت نمی‌کند.
        self.client.on_connect=connected
        self.client.on_connect_fail=lambda *args: print('MQTT connection failed; retrying',flush=True)
        self.client.on_log=lambda client,userdata,level,message: print('MQTT:',message,flush=True) if level in (mqtt.MQTT_LOG_ERR,mqtt.MQTT_LOG_WARNING) else None
        self.client.on_message=received
        self.client.connect_async(broker['host'],int(broker.get('port',8883)),60)
        self.client.loop_start()

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--config',required=True)
    args=parser.parse_args()
    config=json.loads(Path(args.config).read_text())
    gateway=Gateway(config)
    # عکس فقط از سوکت محلی با مجوز سیستم‌عامل در اختیار سرویس دزدگیر است.
    class SnapshotHandler(socketserver.BaseRequestHandler):
        def handle(self):
            self.request.settimeout(2)
            camera=gateway.cameras.get(config.get('alarm_camera', next(iter(gateway.cameras), '')))
            if camera:
                with camera.lock:
                    if camera.jpeg and time.time()-camera.timestamp <= 6:
                        self.request.sendall(camera.jpeg)
    class SnapshotServer(socketserver.ThreadingUnixStreamServer):
        daemon_threads=True
    snapshot_server=None
    if os.name != 'nt' and Path('/run/homa-camera').is_dir():
        socket_path=Path('/run/homa-camera/snapshot.sock')
        # سوکت باقی‌مانده از توقف قبلی فقط در پوشهٔ اختصاصی سرویس پاک می‌شود.
        if socket_path.exists():
            socket_path.unlink()
        snapshot_server=SnapshotServer(str(socket_path),SnapshotHandler)
        socket_path.chmod(0o660)
        threading.Thread(target=snapshot_server.serve_forever,daemon=True).start()
    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path!='/health':
                self.send_error(404)
                return
            self.send_response(200)
            self.send_header('Content-Type','application/json')
            self.end_headers()
            self.wfile.write(b'{"service":"homa-camera","version":1}')
        def do_POST(self):
            try:
                if self.path!='/v1/request':
                    self.send_error(404)
                    return
                length=int(self.headers.get('Content-Length','0'))
                if not 0<length<=12000:
                    raise ValueError('Invalid length')
                self.connection.settimeout(5)
                request=gateway.open(json.loads(self.rfile.read(length))['box'])
                response=json.dumps({'box':gateway.answer(request)}).encode()
                self.send_response(200)
                self.send_header('Content-Type','application/json')
                self.send_header('Cache-Control','no-store')
                self.send_header('Content-Length',str(len(response)))
                self.end_headers()
                self.wfile.write(response)
            except Exception:
                self.send_error(400,'Invalid request')
        def log_message(self,*args):
            pass
    gateway.start_mqtt()
    server=ThreadingHTTPServer((config.get('bind','0.0.0.0'),int(config.get('port',8095))),Handler)
    print('Camera gateway ready',flush=True)
    try:
        server.serve_forever()
    finally:
        if snapshot_server:
            snapshot_server.shutdown()
            snapshot_server.server_close()
            socket_path.unlink(missing_ok=True)
        for camera in gateway.cameras.values():
            camera.stop.set()
            if camera.process:
                camera.process.kill()
        if gateway.client:
            gateway.client.disconnect()
            gateway.client.loop_stop()

if __name__=='__main__':
    main()
