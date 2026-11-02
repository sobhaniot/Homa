"""آزمون نگاشت UDP روی همان سوکت، بدون تغییر مودم یا ارسال تصویر."""
import json
from pathlib import Path
import secrets
import socket
import struct
import time

COOKIE=0x2112A442

def binding(connection, host, port):
    server=socket.gethostbyname(host)
    transaction=secrets.token_bytes(12)
    packet=struct.pack('!HHI',1,0,COOKIE)+transaction
    for attempt in range(3):
        connection.sendto(packet,(server,port))
        deadline=time.monotonic()+2
        while time.monotonic()<deadline:
            try:
                data,source=connection.recvfrom(2048)
            except socket.timeout:
                break
            if len(data)<20 or data[8:20]!=transaction or source[0]!=server:
                continue
            message,length,cookie=struct.unpack_from('!HHI',data)
            if message!=0x101 or cookie!=COOKIE:
                continue
            offset=20
            while offset+4<=min(len(data),20+length):
                kind,size=struct.unpack_from('!HH',data,offset)
                value=data[offset+4:offset+4+size]
                if kind in (1,0x20) and len(value)>=8 and value[1]==1:
                    mapped_port=struct.unpack_from('!H',value,2)[0]
                    mapped_ip=struct.unpack_from('!I',value,4)[0]
                    if kind==0x20:
                        mapped_port^=COOKIE>>16
                        mapped_ip^=COOKIE
                    return {'server':host,'port':port,'mapped_ip':socket.inet_ntoa(struct.pack('!I',mapped_ip)),
                        'mapped_port':mapped_port,'attempt':attempt+1}
                offset+=4+((size+3)//4)*4
    return {'server':host,'port':port,'error':'No matching STUN response after 3 attempts'}

def main():
    results=[]
    with socket.socket(socket.AF_INET,socket.SOCK_DGRAM) as connection:
        connection.bind(('0.0.0.0',0))
        connection.settimeout(2)
        local_port=connection.getsockname()[1]
        for host,port in [('stun.cloudflare.com',3478),('stun.l.google.com',19302),('stun1.l.google.com',19302)]:
            try:
                result=binding(connection,host,port)
            except Exception as error:
                result={'server':host,'port':port,'error':type(error).__name__+': '+str(error)}
            results.append(result)
            print(json.dumps(result),flush=True)
    report={'time':time.time(),'local_port':local_port,'results':results}
    Path(__file__).with_name('stun-report.json').write_text(json.dumps(report,indent=2))

if __name__=='__main__':
    main()
