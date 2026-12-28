"""نصب محدود پاک‌سازی الکنو با پشتیبان سازگار SQLite."""
import ast
from pathlib import Path
import shutil
import sqlite3
import subprocess
import tempfile
import time
import urllib.request


def main():
    source = Path(__file__).with_name('eleknow_archive.py')
    target = Path('/opt/homa/eleknow_archive.py')
    ast.parse(source.read_text(encoding='utf-8'))
    root = Path('/var/backups/homa')
    root.mkdir(exist_ok=True, mode=0o700)
    backup = Path(tempfile.mkdtemp(prefix='eleknow-retention-', dir=root))
    shutil.copy2(target, backup / target.name)
    # قبل از فعال‌شدن حذف، یک نسخهٔ قابل بازیابی از پایگاه تهیه می‌شود.
    with sqlite3.connect('file:/var/lib/homa/homa.sqlite3?mode=ro', uri=True) as db:
        with sqlite3.connect(backup / 'homa.sqlite3') as copy:
            db.backup(copy)
            if copy.execute('PRAGMA quick_check').fetchone()[0] != 'ok':
                raise RuntimeError('Invalid database backup')
    try:
        shutil.copyfile(source, target)
        subprocess.run(['systemctl', 'restart', 'homa'], check=True)
        for _ in range(20):
            try:
                with urllib.request.urlopen('http://127.0.0.1:8080/api/health', timeout=2) as res:
                    if res.status == 200:
                        print('Active; backup:', backup)
                        return
            except OSError:
                time.sleep(1)
        raise RuntimeError('Health check failed')
    except Exception:
        shutil.copyfile(backup / target.name, target)
        subprocess.run(['systemctl', 'restart', 'homa'], check=False)
        raise


if __name__ == '__main__':
    main()
