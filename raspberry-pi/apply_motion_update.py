#!/usr/bin/env python3
"""نصب محدود دزدگیر با پشتیبان و بازگشت خودکار در صورت خطای سرویس."""
import ast
from datetime import datetime, timezone
import os
from pathlib import Path
import shutil
import sqlite3
import subprocess
import time
import urllib.request


def main():
    if os.geteuid() != 0:
        raise SystemExit('اجرای نصب به sudo نیاز دارد')
    source = Path(__file__).resolve().parent
    dest = Path('/opt/homa')
    names = ('server.py', 'motion_service.py', 'alert_service.py', 'push_service.py', 'remote_control.py')
    for name in names:
        ast.parse((source / name).read_text())
    backup = Path('/var/backups/homa') / ('motion-' + datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ'))
    backup.mkdir(parents=True, mode=0o700)
    for name in names:
        if (dest / name).exists():
            shutil.copy2(dest / name, backup / name)
    override = Path('/etc/systemd/system/homa.service.d/30-homa-gpio.conf')
    if override.exists():
        shutil.copy2(override, backup / 'gpio-override.conf')
    # نسخهٔ سازگار SQLite بدون توقف یا حذف تاریخچه گرفته می‌شود.
    with sqlite3.connect('file:/var/lib/homa/homa.sqlite3?mode=ro', uri=True) as db:
        with sqlite3.connect(backup / 'homa.sqlite3') as snapshot:
            db.backup(snapshot)
            if snapshot.execute('PRAGMA integrity_check').fetchone()[0] != 'ok':
                raise RuntimeError('پشتیبان پایگاه داده معتبر نیست')
    try:
        override.parent.mkdir(parents=True, exist_ok=True)
        override.write_text('[Service]\nSupplementaryGroups=gpio\n')
        subprocess.run(['systemctl', 'daemon-reload'], check=True)
        for name in names:
            shutil.copy2(source / name, dest / name)
            (dest / name).chmod(0o644)
        subprocess.run(['systemctl', 'restart', 'homa'], check=True)
        for _ in range(25):
            try:
                with urllib.request.urlopen('http://127.0.0.1:8080/api/health', timeout=2) as response:
                    if response.status == 200:
                        break
            except OSError:
                time.sleep(1)
        else:
            raise RuntimeError('سرویس پس از نصب پاسخ نداد')
        subprocess.run(['systemctl', 'is-active', '--quiet', 'homa'], check=True)
    except Exception:
        for name in names:
            if (backup / name).exists():
                shutil.copy2(backup / name, dest / name)
        if (backup / 'gpio-override.conf').exists():
            shutil.copy2(backup / 'gpio-override.conf', override)
        elif override.exists():
            override.unlink()
        subprocess.run(['systemctl', 'daemon-reload'], check=True)
        subprocess.run(['systemctl', 'restart', 'homa'], check=True)
        raise
    print('نصب انجام شد؛ پشتیبان:', backup)


if __name__ == '__main__':
    main()
