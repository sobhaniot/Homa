#!/usr/bin/env python3
"""نصب محدود اتصال دوربین و تصاویر دزدگیر؛ در صورت خطا بازگشت خودکار."""
import ast
from datetime import datetime, timezone
import os
from pathlib import Path
import shutil
import subprocess
import time
import urllib.request


def main():
    if os.geteuid() != 0:
        raise SystemExit('نصب به sudo نیاز دارد')
    source = Path(__file__).resolve().parent
    files = {
        'gateway.py': Path('/home/sobhan/homa-camera/gateway.py'),
        'homa-camera.service': Path('/etc/systemd/system/homa-camera.service'),
        **{name: Path('/opt/homa') / name for name in
           ('server.py', 'motion_service.py', 'alert_service.py', 'push_service.py')},
    }
    for name in files:
        if name.endswith('.py'):
            ast.parse((source/name).read_text(encoding='utf-8'))
        if not (source/name).is_file() or not files[name].is_file():
            raise SystemExit('فایل نصب یا مقصد موجود نیست: '+name)
    backup = Path('/var/backups/homa') / ('camera-alarm-'+datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ'))
    backup.mkdir(parents=True, mode=0o700)
    for name, destination in files.items():
        shutil.copy2(destination, backup/name)
    try:
        for name, destination in files.items():
            # نوشتن روی فایل موجود مالکیت قبلی آن را حفظ می‌کند.
            shutil.copyfile(source/name, destination)
        subprocess.run(['systemctl', 'daemon-reload'], check=True)
        subprocess.run(['systemctl', 'restart', 'homa-camera'], check=True)
        subprocess.run(['systemctl', 'restart', 'homa'], check=True)
        for _ in range(25):
            try:
                subprocess.run(['systemctl', 'is-active', '--quiet', 'homa-camera', 'homa'], check=True)
                with urllib.request.urlopen('http://127.0.0.1:8080/api/health', timeout=2) as response:
                    if response.status == 200 and Path('/run/homa-camera/snapshot.sock').exists():
                        break
            except (OSError, subprocess.CalledProcessError):
                pass
            time.sleep(1)
        else:
            raise RuntimeError('سلامت سرویس‌ها تأیید نشد')
    except Exception:
        for name, destination in files.items():
            shutil.copy2(backup/name, destination)
        subprocess.run(['systemctl', 'daemon-reload'], check=False)
        subprocess.run(['systemctl', 'restart', 'homa-camera', 'homa'], check=False)
        raise
    print('نصب موفق؛ پشتیبان:', backup)


if __name__ == '__main__':
    main()
