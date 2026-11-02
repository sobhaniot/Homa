import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'vendor'/'python-packages'))
import paho.mqtt.client as mqtt
import secrets
import threading
from concurrent.futures import ThreadPoolExecutor

def probe(options):
    host,port,tls,transport=options
    ready=threading.Event()
    client=mqtt.Client(mqtt.CallbackAPIVersion.VERSION2,client_id='homa-test-'+secrets.token_hex(4),transport=transport)
    if tls:
        client.tls_set()
    client.connect_timeout=5
    def connected(c,u,f,reason,p):
        print(host,port,'CONNACK',reason,flush=True)
        ready.set()
    client.on_connect=connected
    client.connect_async(host,port,30)
    client.loop_start()
    result=ready.wait(12)
    client.disconnect()
    client.loop_stop()
    return host,port,'connected' if result else 'no CONNACK'
for result in ThreadPoolExecutor(2).map(probe,[('broker.emqx.io',8883,True,'tcp'),('broker.emqx.io',8084,True,'websockets')]):
    print(result,flush=True)
