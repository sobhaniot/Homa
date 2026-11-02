"""انتقال محلی یک‌بارهٔ کلید به فضای خصوصی اپ‌های نصب‌شده، بدون چاپ مقدار کلید."""
import argparse
import os
from pathlib import Path
import subprocess

root=Path(__file__).resolve().parents[1]
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--phone',action='store_true')
parser.add_argument('--windows',action='store_true')
args=parser.parse_args()
code=(root/'.local'/'pairing-code.txt').read_bytes()
if args.windows:
    support=Path(os.environ['APPDATA'])/'com.example'/'homa_control'
    support.mkdir(parents=True,exist_ok=True)
    (support/'camera-pairing-import.txt').write_bytes(code)
    print('Windows private pairing import prepared')
if args.phone:
    adb='F:/_DevTools/android-toolchain/android-sdk/platform-tools/adb.exe'
    command=[adb,'-s','R58M76XRN9M','shell']
    subprocess.run(command+['run-as com.eleknow.homa_mobile mkdir -p files'],check=True,capture_output=True)
    subprocess.run(command+['run-as com.eleknow.homa_mobile sh -c "cat > files/camera-pairing-import.txt"'],
        input=code,stdout=subprocess.DEVNULL,check=True)
    subprocess.run(command+['run-as com.eleknow.homa_mobile chmod 600 files/camera-pairing-import.txt'],check=True,capture_output=True)
    print('Android private pairing import prepared')
