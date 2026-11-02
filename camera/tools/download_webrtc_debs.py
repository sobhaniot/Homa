"""دریافت بسته‌های رسمی Debian در کامپیوتر با تطبیق SHA256 فهرست امضاشدهٔ apt رزبری."""
from concurrent.futures import ThreadPoolExecutor
import hashlib
from pathlib import Path
import subprocess
import urllib.request

root=Path(__file__).resolve().parents[1]
packages='python3-aioice python3-aiortc python3-anyio python3-click python3-crc32c python3-dnspython python3-h11 python3-h2 python3-hpack python3-httpcore python3-httpx python3-hyperframe python3-ifaddr python3-openssl python3-pyee python3-pylibsrtp python3-sniffio'.split()
ssh=['ssh','-i','C:/Users/Sobhan/.ssh/homa_pi_ed25519','-o','HostKeyAlias=192.168.1.12','-o','StrictHostKeyChecking=yes','-o','BatchMode=yes','sobhan@192.168.1.55']
metadata=subprocess.check_output(ssh+['apt-cache show --no-all-versions '+' '.join(packages)],text=True)
entries=[]
for paragraph in metadata.split('\n\n'):
    fields=dict(line.split(': ',1) for line in paragraph.splitlines() if ': ' in line and not line.startswith(' '))
    if fields.get('Package') in packages:
        entries.append(fields)
if len(entries)!=len(packages):
    raise SystemExit('Incomplete package metadata')
directory=root/'.local'/'debian-webrtc'
directory.mkdir(parents=True,exist_ok=True)
def download(entry):
    path=directory/Path(entry['Filename']).name
    if path.exists() and hashlib.sha256(path.read_bytes()).hexdigest()==entry['SHA256']:
        return
    data=urllib.request.urlopen('https://deb.debian.org/debian/'+entry['Filename'],timeout=25).read()
    if hashlib.sha256(data).hexdigest()!=entry['SHA256']:
        raise ValueError('Invalid checksum '+entry['Package'])
    path.write_bytes(data)
    print(entry['Package']+': SHA256 verified',flush=True)
with ThreadPoolExecutor(4) as pool:
    list(pool.map(download,entries))
