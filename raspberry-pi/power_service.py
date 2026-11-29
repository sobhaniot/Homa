"""برآورد خاموشی بدون حسگر؛ تغییر boot_id مدرک قطع برق شهری نیست."""
import json
from pathlib import Path
import subprocess
import threading
import time
import uuid


def system_sample():
    boot = Path('/proc/sys/kernel/random/boot_id').read_text().strip()
    uptime = float(Path('/proc/uptime').read_text().split()[0])
    # پیش از همگام‌شدن ساعت، تاریخ ساختگی وارد تاریخچه نمی‌شود.
    synced = subprocess.run(['timedatectl', 'show', '-p', 'NTPSynchronized', '--value'],
                            capture_output=True, text=True, timeout=3).stdout.strip() == 'yes'
    return boot, uptime, time.time(), synced


class PowerService:
    def __init__(self, store, alerts, sample=system_sample):
        self.store, self.alerts, self.sample = store, alerts, sample
        self.stop = threading.Event()
        self.thread = threading.Thread(target=self.run, daemon=True, name='homa-power')
        with store.lock:
            store.db.execute('''CREATE TABLE IF NOT EXISTS power_events (
                boot_id TEXT PRIMARY KEY, detected REAL NOT NULL, payload TEXT NOT NULL)''')
            store.db.commit()

    def tick(self):
        boot, uptime, now, synced = self.sample()
        if not synced or now < 1700000000 or uptime < 0:
            return
        with self.store.lock:
            previous = self.store.setting('power_heartbeat_v1')
            boot_time = now - uptime
            if previous and previous['boot_id'] != boot:
                exists = self.store.db.execute('SELECT 1 FROM power_events WHERE boot_id=?', (boot,)).fetchone()
                if not exists:
                    last = previous['ts']
                    valid = 0 <= boot_time - last
                    event = dict(event_id=uuid.uuid4().hex, module_id='system-power',
                        name='خاموشی احتمالی و راه‌اندازی مجدد', level='warning', value=None,
                        started=last if valid else None, resolved=boot_time, acknowledged=None,
                        detected=now, last_seen=last, boot_time=boot_time,
                        duration_seconds=round(boot_time-last) if valid else None,
                        time_uncertain=not valid, heartbeat_seconds=30,
                        previous_service_stopped=bool(previous.get('clean', False)),
                        description='زمان‌ها تقریبی‌اند؛ قطع برق از هنگ یا ری‌استارت قابل تشخیص قطعی نیست.')
                    self.store.db.execute('INSERT INTO power_events VALUES (?,?,?)',
                        (boot, now, json.dumps(event, ensure_ascii=False)))
                    # تاریخچه و اعلان در همان تراکنش؛ ACK ویندوز بعد از ذخیرهٔ پایدار است.
                    self.alerts.record(event, 'raised', now, True, 'boot_changed')
            # setting در Store خودش commit می‌کند؛ اینجا عمداً تراکنش یکپارچه است.
            self.store.db.execute('INSERT OR REPLACE INTO settings(key,value) VALUES (?,?)',
                ('power_heartbeat_v1', json.dumps(dict(boot_id=boot, ts=now, uptime=uptime, clean=False))))
            self.store.db.commit()

    def history(self, limit=500):
        with self.store.lock:
            rows = self.store.db.execute('SELECT payload FROM power_events ORDER BY detected DESC LIMIT ?',
                                        (max(1, min(int(limit), 500)),)).fetchall()
            return [json.loads(row['payload']) for row in rows]

    def close(self):
        boot, _, _, _ = self.sample()
        with self.store.lock:
            previous = self.store.setting('power_heartbeat_v1')
            if previous and previous['boot_id'] == boot:
                previous['clean'] = True
                self.store.set_setting('power_heartbeat_v1', previous)

    def run(self):
        while not self.stop.is_set():
            try:
                self.tick()
            except Exception as error:
                print('Power monitor:', type(error).__name__, flush=True)
            self.stop.wait(30)
