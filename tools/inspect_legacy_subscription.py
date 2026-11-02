"""تشخیص تاپیک SUBSCRIBE تنها برای ماژول زیرزمین؛ بدون ثبت رمز یا ترافیک دیگر."""
import json
import socket
import struct
import time
import paho.mqtt.client as mqtt

capture = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0800))
capture.settimeout(1)
# یک اتصال هم‌نام، نشست قدیمی همین ماژول را آزاد می‌کند تا اشتراکش را دوباره اعلام کند.
# هیچ پیام کاربردی یا فرمانی منتشر نمی‌شود.
probe = mqtt.Client(client_id='GasTempesp8266')
probe.connect('127.0.0.1',1883,10)
probe.disconnect()
deadline=time.time()+80
try:
    while time.time()<deadline:
        try:
            frame=capture.recv(65535)
        except socket.timeout:
            continue
        ip=frame[14:]
        if len(ip)<40 or ip[9]!=6 or socket.inet_ntoa(ip[12:16])!='192.168.1.21':
            continue
        tcp=ip[(ip[0]&15)*4:]
        if len(tcp)<20 or struct.unpack('!H',tcp[2:4])[0]!=1883:
            continue
        packet=tcp[(tcp[12]>>4)*4:]
        if not packet or packet[0]>>4!=8:
            continue
        pos=1
        while packet[pos]&128:
            pos+=1
        pos+=3
        while pos+2<=len(packet):
            size=struct.unpack('!H',packet[pos:pos+2])[0];pos+=2
            if pos+size>len(packet):
                break
            print(json.dumps({'subscription':packet[pos:pos+size].decode()},ensure_ascii=False),flush=True)
            pos+=size+1
        break
finally:
    capture.close()
