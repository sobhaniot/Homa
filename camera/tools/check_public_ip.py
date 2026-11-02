"""بررسی فقط‌خواندنی IP عمومی با خروج اجباری از رابط وای‌فای ویندوز."""
import datetime
import ipaddress
import json
import pathlib
import socket
import ssl
import struct

results = []
for host, path in [('api.ipify.org','/'), ('checkip.amazonaws.com','/')]:
    try:
        address = socket.gethostbyname(host)
        with socket.socket(socket.AF_INET,socket.SOCK_STREAM) as connection:
            connection.settimeout(12)
            # IP_UNICAST_IF در ویندوز؛ شمارهٔ رابط از route print همان جلسه است.
            connection.setsockopt(socket.IPPROTO_IP,31,struct.pack('!I',10))
            connection.bind(('192.168.1.13',0))
            connection.connect((address,443))
            with ssl.create_default_context().wrap_socket(connection,server_hostname=host) as tls:
                tls.sendall(('GET '+path+' HTTP/1.0\r\nHost: '+host+'\r\nConnection: close\r\n\r\n').encode())
                response = bytearray()
                while True:
                    data = tls.recv(8192)
                    if not data:
                        break
                    response.extend(data)
        headers,body = bytes(response).split(b'\r\n\r\n',1)
        value = body.decode().strip()
        ipaddress.ip_address(value)
        results.append({'service':host,'public_ip':value,'forced_interface':10,'source':'192.168.1.13'})
    except Exception as error:
        results.append({'service':host,'error':str(error)})
report = {'time':datetime.datetime.now().astimezone().isoformat(),'results':results}
output = pathlib.Path(__file__).resolve().parents[1]/'reports'/'public-ip.json'
output.write_text(json.dumps(report,indent=2),encoding='utf8')
print(json.dumps(report,indent=2))
