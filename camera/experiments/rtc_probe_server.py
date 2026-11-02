"""آزمون WebRTC واقعی بدون TURN؛ MQTT فقط SDP رمزگذاری‌شده را جابه‌جا می‌کند."""
import argparse
import asyncio
import base64
import json
from pathlib import Path
import secrets
import time
import urllib.request
from aiortc import RTCPeerConnection, RTCSessionDescription, RTCConfiguration, RTCIceServer
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
import paho.mqtt.client as mqtt
import aiortc.rtcsctptransport as sctp

# مسیر قابل‌حمل CRC32C برای برد قدیمی؛ بستهٔ بومی هنگام پیام بزرگ SIGILL داد.
_table=[]
for _value in range(256):
    for _bit in range(8):
        _value=(_value>>1)^(0x82f63b78 if _value&1 else 0)
    _table.append(_value)
def portable_crc32c(data):
    value=0xffffffff
    for byte in data:
        value=_table[(value^byte)&255]^(value>>8)
    return value^0xffffffff
assert portable_crc32c(b'123456789')==0xe3069283
sctp.crc32c=portable_crc32c

async def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--config',required=True)
    parser.add_argument('--report',required=True)
    args=parser.parse_args()
    config=json.loads(Path(args.config).read_text())
    aes=AESGCM(base64.b64decode(config['key']))
    reports=[]
    peers={}
    seen=set()
    loop=asyncio.get_running_loop()
    broker=config['mqtt']
    topic=broker['topic']+'/webrtc'
    def store():
        Path(args.report).write_text(json.dumps(reports,indent=2))
    def seal(value,aad):
        nonce=secrets.token_bytes(12)
        return base64.b64encode(nonce+aes.encrypt(nonce,json.dumps(value).encode(),aad)).decode()
    def frame():
        rid=secrets.token_hex(16)
        box=seal({'op':'frame','camera':'living-room','rid':rid,'viewer':secrets.token_hex(16),'ts':time.time()},b'homa-camera-v1:request')
        request=urllib.request.Request('http://127.0.0.1:8095/v1/request',data=json.dumps({'box':box}).encode(),headers={'Content-Type':'application/json'})
        reply=json.loads(urllib.request.urlopen(request,timeout=5).read())
        raw=base64.b64decode(reply['box'])
        result=json.loads(aes.decrypt(raw[:12],raw[12:],b'homa-camera-v1:response'))
        if result.get('rid')!=rid or result.get('error'):
            raise ValueError('No fresh camera image')
        return base64.b64decode(result['jpeg'])
    client=mqtt.Client(mqtt.CallbackAPIVersion.VERSION2,client_id='homa-rtc-'+secrets.token_hex(5))
    client.tls_set()
    client.on_connect=lambda c,u,f,r,p: (c.subscribe(topic+'/offer',qos=1),print('RTC signaling connected',flush=True)) if r==0 else None
    async def offer(message):
        try:
            raw=base64.b64decode(message,validate=True)
            request=json.loads(aes.decrypt(raw[:12],raw[12:],b'homa-rtc-probe:offer'))
            sid=request['sid']
            if len(sid)!=32 or sid in seen or abs(time.time()-request['ts'])>90:
                return
            if request['stun'] not in ['stun:stun.cloudflare.com:3478','stun:stun.l.google.com:19302']:
                return
            seen.add(sid)
            pc=RTCPeerConnection(RTCConfiguration(iceServers=[RTCIceServer(urls=request['stun'])]))
            peers[sid]=pc
            report={'sid':sid,'started':time.time(),'stun':request['stun'],'ice':[], 'connection':[], 'frames_sent':0}
            reports.append(report)
            @pc.on('iceconnectionstatechange')
            def ice():
                report['ice'].append({'time':time.time(),'state':pc.iceConnectionState})
                store()
                print('ICE:',pc.iceConnectionState,flush=True)
            @pc.on('connectionstatechange')
            def connection():
                report['connection'].append({'time':time.time(),'state':pc.connectionState})
                store()
                print('RTC:',pc.connectionState,flush=True)
            @pc.on('datachannel')
            def channel_ready(channel):
                @channel.on('message')
                async def receive(message):
                    if message=='frame' and channel.readyState=='open':
                        jpeg=await asyncio.to_thread(frame)
                        if channel.readyState=='open':
                            channel.send(jpeg)
                            report['frames_sent']+=1
                            store()
            await pc.setRemoteDescription(RTCSessionDescription(sdp=request['sdp'],type='offer'))
            await pc.setLocalDescription(await pc.createAnswer())
            sdp=pc.localDescription.sdp
            report['local_candidates']=[line for line in sdp.splitlines() if line.startswith('a=candidate:')]
            report['remote_candidates']=[line for line in request['sdp'].splitlines() if line.startswith('a=candidate:')]
            store()
            client.publish(topic+'/answer/'+sid,seal({'sid':sid,'sdp':sdp,'ts':time.time()},b'homa-rtc-probe:answer'),qos=1,retain=False)
            await asyncio.sleep(65)
            await pc.close()
            peers.pop(sid,None)
        except Exception as error:
            print('Probe error:',type(error).__name__,str(error),flush=True)
    def received(c,u,message):
        if not message.retain and len(message.payload)<40000:
            asyncio.run_coroutine_threadsafe(offer(message.payload),loop)
    client.on_message=received
    client.connect_async(broker['host'],broker['port'],30)
    client.loop_start()
    try:
        await asyncio.sleep(240)
    finally:
        for pc in list(peers.values()):
            await pc.close()
        client.disconnect()
        client.loop_stop()
        store()

asyncio.run(main())
