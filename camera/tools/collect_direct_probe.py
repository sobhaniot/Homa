"""ثبت گزارش اپ آزمایشی در پوشهٔ خصوصی گزارش‌ها؛ کلید جفت‌سازی خوانده نمی‌شود."""
import argparse
import json
from pathlib import Path
import subprocess
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--label',choices=['lan','cellular'],required=True)
args=parser.parse_args()
root=Path(__file__).resolve().parents[1]
adb='F:/_DevTools/android-toolchain/android-sdk/platform-tools/adb.exe'
result=subprocess.run([adb,'-s','R58M76XRN9M','exec-out','run-as','com.eleknow.homa_direct_probe','cat','files/direct-report.json'],capture_output=True)
if result.returncode:
    raise SystemExit('Probe report is not ready')
data=json.loads(result.stdout)
if args.label=='cellular':
    baseline=root/'reports'/'rtc-lan-phone.json'
    if baseline.exists():
        previous=json.loads(baseline.read_text())
        if not data or data[0]['started']<=previous[0]['started']:
            raise SystemExit('Waiting for a new cellular report; previous LAN result ignored')
(root/'reports'/('rtc-'+args.label+'-phone.json')).write_text(json.dumps(data,indent=2),encoding='utf8')
print(json.dumps([{'stun':item['stun'],'frames':item['frames'],'ice':item.get('final_ice'),
    'error':item.get('error'),'timeout':item.get('timeout',False)} for item in data]))
