"""آزمون فقط‌خواندنی قرارداد MQTT؛ هیچ فرمان عملیاتی ارسال نمی‌کند."""
import json
import threading
import time
import paho.mqtt.client as mqtt

TOPICS = ['/eleknow.com/nahbos5672730/home/Lamp',
          '/eleknow.com/nahbos5672730/home/gastemp',
          '/eleknow.com/nahbos5672730/home/GasTemp',
          '/eleknow.com/nahbos5672730/home/underground',
          '/eleknow.com/nahbos5672730/burgerland/13/kitchen/gastemp']
ready = threading.Event()
def connected(client, userdata, flags, rc):
    client.subscribe('/eleknow.com/nahbos5672730/home/#', qos=0)
    client.subscribe('/eleknow.com/nahbos5672730/burgerland/13/kitchen/#', qos=0)
    ready.set()
def message(client, userdata, msg):
    if msg.topic in TOPICS or msg.topic.endswith('refrigeratorResult'):
        return
    print(json.dumps(dict(topic=msg.topic, retained=bool(msg.retain),
                         payload=msg.payload.decode(errors='replace')), ensure_ascii=False), flush=True)
client = mqtt.Client(client_id='homa-legacy-probe-' + str(int(time.time())))
client.on_connect = connected
client.on_message = message
client.connect('127.0.0.1', 1883, 30)
client.loop_start()
try:
    if not ready.wait(5):
        raise RuntimeError('Local MQTT connection timed out')
    time.sleep(1)
    for topic in TOPICS:
        client.publish(topic, json.dumps({'type': 'Info'}), qos=0, retain=False).wait_for_publish()
    time.sleep(8)
finally:
    client.disconnect()
    client.loop_stop()
