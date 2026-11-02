"""کشف دوبارهٔ میزبان SSH در همین شبکهٔ خصوصی؛ فقط بررسی اتصال TCP."""
from concurrent.futures import ThreadPoolExecutor
import socket
def check(number):
    address='192.168.1.'+str(number)
    try:
        with socket.create_connection((address,22),timeout=0.8):
            return address
    except OSError:
        return None
with ThreadPoolExecutor(48) as pool:
    for address in pool.map(check,range(1,255)):
        if address:
            print(address,flush=True)
