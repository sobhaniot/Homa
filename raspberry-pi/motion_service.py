"""پایش ورودی حرکتی دزدگیر؛ هیچ پایه‌ای را خروجی نمی‌کند."""
import re
import shutil
import subprocess
import threading
import time
import uuid


def read_gpio18():
    """فقط وضعیت ورودی BCM18 خوانده می‌شود؛ تنظیم پایه تغییر نمی‌کند."""
    tool = shutil.which('pinctrl') or shutil.which('raspi-gpio')
    if not tool:
        raise RuntimeError('ابزار خواندن GPIO موجود نیست')
    output = subprocess.run([tool, 'get', '18'], capture_output=True, text=True,
                            timeout=2, check=True).stdout
    # قالب ابزار قدیمی raspi-gpio با pinctrl متفاوت است.
    if 'level=' in output:
        level = re.search(r'level=([01])\b', output)
        if not level or not re.search(r'func=INPUT\b', output, re.I):
            raise RuntimeError('GPIO18 ورودی نیست')
        return level.group(1) == '0'
    if not re.search(r'\b(ip|input)\b', output):
        raise RuntimeError('GPIO18 ورودی نیست')
    match = re.search(r'\|\s*(hi|lo)\b', output)
    if not match:
        raise RuntimeError('وضعیت GPIO18 نامشخص است')
    return match.group(1) == 'lo'


class MotionService:
    def __init__(self, store, alerts, read=read_gpio18, clock=time.time):
        self.store, self.alerts, self.read, self.clock = store, alerts, read, clock
        self.stop = threading.Event()
        self.thread = threading.Thread(target=self.run, daemon=True, name='homa-motion')
        self.motion = self.raw = None
        self.changed = 0
        self.error = None
        self.alarm = False
        self.last_notice = 0
        self.lock = threading.RLock()
        with store.lock:
            store.db.execute('CREATE TABLE IF NOT EXISTS motion_events (id TEXT PRIMARY KEY, ts REAL, mode TEXT)')
            store.db.commit()

    def state(self):
        with self.lock:
            config = self.store.setting('motion_config_v1', dict(mode='off', cooldown=60))
            return dict(**config, motion=self.motion, alarm=self.alarm, error=self.error, pin=18)

    def configure(self, data):
        mode, cooldown = data.get('mode'), data.get('cooldown', 60)
        if mode not in ('off', 'monitor', 'alarm') or type(cooldown) is not int or not 5 <= cooldown <= 3600:
            raise ValueError('حالت یا فاصلهٔ هشدار نامعتبر است')
        with self.lock:
            previous = self.store.setting('motion_config_v1', dict(mode='off', cooldown=60))
            self.store.set_setting('motion_config_v1', dict(mode=mode, cooldown=cooldown))
            if previous['mode'] != mode:
                self.alarm = False
            return self.state()

    def reset(self):
        with self.lock:
            self.alarm = False
            return self.state()

    def history(self):
        with self.store.lock:
            return [dict(row) for row in self.store.db.execute(
                'SELECT * FROM motion_events ORDER BY ts DESC LIMIT 500')]

    def sample(self, value):
        now = self.clock()
        with self.lock:
            self.error = None
            if value != self.raw:
                self.raw, self.changed = value, now
            if now - self.changed < 0.2 or value == self.motion:
                return
            self.motion = value
            config = self.store.setting('motion_config_v1', dict(mode='off', cooldown=60))
            if not value or config['mode'] == 'off':
                return
            ident = uuid.uuid4().hex
            if config['mode'] == 'alarm':
                self.alarm = True
            with self.store.lock:
                self.store.db.execute('INSERT INTO motion_events VALUES (?,?,?)', (ident, now, config['mode']))
                if config['mode'] == 'alarm' and now - self.last_notice >= config['cooldown']:
                    event = dict(event_id=ident, module_id='system-motion', name='تشخیص حرکت',
                                 level='critical', value=0, started=now)
                    self.alerts.record(event, 'raised', now, True, 'motion')
                    self.last_notice = now
                self.store.db.commit()

    def run(self):
        while not self.stop.is_set():
            try:
                self.sample(self.read())
            except Exception as error:
                with self.lock:
                    self.error = type(error).__name__
                    self.motion = self.raw = None
            self.stop.wait(0.25)
