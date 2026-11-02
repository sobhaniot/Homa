"""بررسی اتصال به پورت‌های رسمی بروکر، بدون ارسال اطلاعات دوربین."""
import socket
import ssl
import time
from concurrent.futures import ThreadPoolExecutor
def check(port):
    started=time.monotonic()
    try:
        with socket.create_connection(('test.mosquitto.org',port),timeout=6) as connection:
            connection.settimeout(6)
            if port==8886:
                with ssl.create_default_context().wrap_socket(connection,server_hostname='test.mosquitto.org'):
                    pass
        return port,'connected',round(time.monotonic()-started,2)
    except Exception as error:
        return port,type(error).__name__,str(error)
for result in ThreadPoolExecutor(2).map(check,[1883,8886]):
    print(result,flush=True)
