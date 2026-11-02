"""ورود کلید هما به فضای خصوصی اپ آزمایشی، بدون چاپ کلید."""
from pathlib import Path
import subprocess
root=Path(__file__).resolve().parents[1]
adb='F:/_DevTools/android-toolchain/android-sdk/platform-tools/adb.exe'
command=[adb,'-s','R58M76XRN9M','shell']
subprocess.run(command+['run-as com.eleknow.homa_direct_probe mkdir -p files'],check=True,capture_output=True)
subprocess.run(command+['run-as com.eleknow.homa_direct_probe sh -c "cat > files/probe-pairing.txt"'],
    input=(root/'.local'/'pairing-code.txt').read_bytes(),stdout=subprocess.DEVNULL,check=True)
subprocess.run(command+['run-as com.eleknow.homa_direct_probe chmod 600 files/probe-pairing.txt'],check=True,capture_output=True)
print('Probe private configuration prepared')
