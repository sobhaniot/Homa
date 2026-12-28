"""پایش ورودی حرکتی دزدگیر؛ هیچ پایه‌ای را خروجی نمی‌کند."""
import re
import socket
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
        self.upload_enabled = lambda: False
        self.eleknow_enabled = lambda: False
        self.lock = threading.RLock()
        with store.lock:
            store.db.execute('CREATE TABLE IF NOT EXISTS motion_events (id TEXT PRIMARY KEY, ts REAL, mode TEXT)')
            store.db.execute('CREATE TABLE IF NOT EXISTS motion_images (id TEXT PRIMARY KEY, ts REAL NOT NULL, jpeg BLOB NOT NULL)')
            store.db.commit()

    def snapshot(self):
        """تصویر تازه فقط از سوکت خصوصی سرویس دوربین خوانده می‌شود."""
        if not hasattr(socket, 'AF_UNIX'):
            return None
        try:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
                client.settimeout(0.5)
                client.connect('/run/homa-camera/snapshot.sock')
                data = bytearray()
                while len(data) < 500000:
                    chunk = client.recv(min(65536, 500000-len(data)))
                    if not chunk:
                        break
                    data.extend(chunk)
            if data.startswith(b'\xff\xd8') and data.endswith(b'\xff\xd9'):
                return bytes(data)
        except OSError:
            pass
        return None

    def image(self, ident):
        # دسترسی به این عملیات از مسیر احراز هویت‌شدهٔ گوشی انجام می‌شود.
        if not isinstance(ident, str) or not re.fullmatch('[a-f0-9]{32}', ident):
            raise ValueError('شناسهٔ تصویر نامعتبر است')
        with self.store.lock:
            row = self.store.db.execute('SELECT jpeg FROM motion_images WHERE id=?', (ident,)).fetchone()
        if not row:
            raise ValueError('تصویر موجود نیست')
        return bytes(row['jpeg'])

    def images(self, offset=0):
        if type(offset) is not int or not 0 <= offset <= 10000000:
            raise ValueError('بازهٔ تصاویر نامعتبر است')
        with self.store.lock:
            return [dict(id=row['id'], ts=row['ts']) for row in self.store.db.execute(
                'SELECT id,ts FROM motion_images ORDER BY ts DESC,id DESC LIMIT 20 OFFSET ?', (offset,))]

    def thumbnail(self, ident):
        from push_service import motion_thumbnail
        return dict(data=motion_thumbnail(self.image(ident)))

    def delete_image(self, ident):
        # فقط تصویر انتخاب‌شده حذف می‌شود؛ سابقهٔ رخداد هشدار باقی می‌ماند.
        if not isinstance(ident, str) or not re.fullmatch('[a-f0-9]{32}', ident):
            raise ValueError('شناسهٔ تصویر نامعتبر است')
        with self.store.lock:
            cursor = self.store.db.execute('DELETE FROM motion_images WHERE id=?', (ident,))
            self.store.db.commit()
            if cursor.rowcount != 1:
                raise ValueError('تصویر موجود نیست')
        return dict(ok=True)

    def image_chunk(self, ident, offset):
        import base64
        image = self.image(ident)
        if type(offset) is not int or not 0 <= offset < len(image):
            raise ValueError('بازهٔ تصویر نامعتبر است')
        # قطعه‌های کوچک با محدودیت بستهٔ MQTT و کانال رمزگذاری سازگارند.
        return dict(data=base64.b64encode(image[offset:offset+9000]).decode('ascii'),
                    total=len(image), offset=offset)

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
            if now - self.changed < 0.2:
                return
            edge = value != self.motion
            self.motion = value
            config = self.store.setting('motion_config_v1', dict(mode='off', cooldown=60))
            if not value or config['mode'] == 'off':
                return
            # هنگام حرکت پیوسته، تا وقتی دزدگیر فعال است در هر فاصله تصویر تازه می‌گیریم؛ سقف تعداد نداریم.
            due = config['mode'] == 'alarm' and now - self.last_notice >= config['cooldown']
            if not edge and not due:
                return
            ident = uuid.uuid4().hex
            if config['mode'] == 'alarm' and edge:
                self.alarm = True
            image = self.snapshot() if due else None
            with self.store.lock:
                self.store.db.execute('INSERT INTO motion_events VALUES (?,?,?)', (ident, now, config['mode']))
                if due:
                    if image:
                        self.store.db.execute('INSERT INTO motion_images VALUES (?,?,?)', (ident, now, image))
                        # صف پایدار فقط برای عکس‌های جدید و پس از فعال‌سازی مجوز Drive ساخته می‌شود.
                        if self.upload_enabled():
                            self.store.db.execute('INSERT OR IGNORE INTO drive_uploads(id) VALUES (?)', (ident,))
                        if self.eleknow_enabled():
                            self.store.db.execute('INSERT OR IGNORE INTO eleknow_uploads(id) VALUES (?)', (ident,))
                    event = dict(event_id=ident, module_id='system-motion', name='تشخیص حرکت',
                                 level='critical', value=0, started=now)
                    self.alerts.record(event, 'raised', now, True, 'motion' if edge else 'motion_repeat')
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
