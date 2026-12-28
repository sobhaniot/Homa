#!/usr/bin/env python3
"""نصب محدود گالری دزدگیر با پشتیبان و بازگشت خودکار در خطا."""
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
        raise SystemExit('نصب به دسترسی root نیاز دارد')
    source = Path(__file__).resolve().parent
    destination = Path('/opt/homa')
    names = ('server.py', 'motion_service.py')
    for name in names:
        ast.parse((source / name).read_text(encoding='utf-8'))
        if not (destination / name).is_file():
            raise SystemExit('فایل مقصد موجود نیست: ' + name)
    backup = Path('/var/backups/homa') / ('gallery-' + datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ'))
    backup.mkdir(parents=True, mode=0o700)
    for name in names:
        shutil.copy2(destination / name, backup / name)
    try:
        for name in names:
            shutil.copyfile(source / name, destination / name)
        subprocess.run(['systemctl', 'restart', 'homa'], check=True)
        for _ in range(25):
            try:
                subprocess.run(['systemctl', 'is-active', '--quiet', 'homa'], check=True)
                with urllib.request.urlopen('http://127.0.0.1:8080/api/health', timeout=2) as response:
                    if response.status == 200:
                        break
            except (OSError, subprocess.CalledProcessError):
                time.sleep(1)
        else:
            raise RuntimeError('سلامت سرویس تأیید نشد')
    except Exception:
        for name in names:
            shutil.copyfile(backup / name, destination / name)
        subprocess.run(['systemctl', 'restart', 'homa'], check=False)
        raise
    print('نصب موفق؛ پشتیبان:', backup)


if __name__ == '__main__':
    main()
