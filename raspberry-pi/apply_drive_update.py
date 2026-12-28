#!/usr/bin/env python3
"""نصب محدود آرشیو Drive؛ بدون تغییر اعتبارنامه‌ها و با بازگشت در خطا."""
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
        raise SystemExit('نصب نیازمند root است')
    source, dest = Path(__file__).resolve().parent, Path('/opt/homa')
    names = ('server.py', 'motion_service.py', 'drive_archive.py', 'eleknow_archive.py')
    for name in names:
        ast.parse((source / name).read_text(encoding='utf-8'))
    backup = Path('/var/backups/homa') / ('drive-' + datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ'))
    backup.mkdir(parents=True, mode=0o700)
    existing = set()
    for name in names:
        if (dest / name).exists():
            shutil.copy2(dest / name, backup / name)
            existing.add(name)
    try:
        for name in names:
            shutil.copyfile(source / name, dest / name)
            (dest / name).chmod(0o644)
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
            if name in existing:
                shutil.copy2(backup / name, dest / name)
            elif (dest / name).exists():
                (dest / name).unlink()
        subprocess.run(['systemctl', 'restart', 'homa'], check=False)
        raise
    print('نصب موفق؛ پشتیبان:', backup)


if __name__ == '__main__':
    main()
