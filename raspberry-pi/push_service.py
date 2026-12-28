"""ارسال FCM از محیط قابل اعتماد؛ توکن‌ها و کلید سرور وارد MQTT عمومی نمی‌شوند."""
import hashlib
import hmac
import json
import os
from pathlib import Path
import re
import sqlite3
import subprocess
import sys
import threading
import time
import uuid
import urllib.request
import urllib.error
import base64


def motion_thumbnail(jpeg):
    """نسخهٔ کوچک سازگار با سقف بایتی FCM؛ اصل تصویر روی رزبری می‌ماند."""
    for width, quality in ((160, 12), (128, 16), (96, 20)):
        try:
            result = subprocess.run(['ffmpeg', '-hide_banner', '-loglevel', 'error',
                '-f', 'image2pipe', '-i', 'pipe:0', '-vf', f'scale={width}:-2',
                '-frames:v', '1', '-q:v', str(quality), '-f', 'image2pipe',
                '-vcodec', 'mjpeg', 'pipe:1'], input=jpeg, capture_output=True,
                timeout=5, check=True).stdout
            if result.startswith(b'\xff\xd8') and len(result) <= 2300:
                return base64.b64encode(result).decode('ascii')
        except (OSError, subprocess.SubprocessError):
            break
    return None


class PushFailure(Exception):
    def __init__(self, code, retry=False, delay=0):
        super().__init__(code)
        self.retry, self.delay = retry, delay


class FcmSender:
    def __init__(self, credential_path):
        self.path = Path(credential_path) if credential_path else None
        self.credentials = None

    @property
    def configured(self):
        try:
            return bool(self.path and self.path.is_file())
        except OSError:
            return False

    def send(self, token, event, ttl):
        if not self.configured:
            raise PushFailure('not_configured')
        try:
            # کلید فقط روی رزبری خوانده می‌شود؛ احراز هویت مطابق HTTP v1 است.
            dependencies = Path(__file__).parent / 'push-deps'
            if dependencies.is_dir() and str(dependencies) not in sys.path:
                sys.path.insert(0, str(dependencies))
            from google.oauth2 import service_account
            from google.auth.transport.requests import Request
            if self.credentials is None:
                data = json.loads(self.path.read_text())
                if data.get('token_uri') != 'https://oauth2.googleapis.com/token':
                    raise PushFailure('invalid_credentials')
                self.credentials = service_account.Credentials.from_service_account_info(
                    data, scopes=['https://www.googleapis.com/auth/firebase.messaging'])
            if not self.credentials.valid:
                self.credentials.refresh(lambda **kwargs: Request()(timeout=10, **kwargs))
            project = self.credentials.project_id
            if not re.fullmatch(r'[a-z][a-z0-9-]{4,62}', project or ''):
                raise PushFailure('invalid_project')
            message = dict(token=token,
                notification=dict(title=event['title'], body=event['body']),
                data=dict(event_id=event['id'], module_id=event.get('module_id', '')),
                android=dict(priority='high', ttl=f'{max(1, int(ttl))}s',
                    notification=dict(channel_id='homa_alerts', tag=event['id'])))
            if event.get('module_id') == 'system-motion':
                # پیام داده‌ای به سرویس گوشی فرصت ساخت اعلان مخصوص آژیر می‌دهد.
                del message['notification']
                del message['android']['notification']
                message['data'].update(title=event['title'], body=event['body'])
                if event.get('image'):
                    message['data']['image'] = event['image']
                if event.get('silent'):
                    message['data']['silent'] = '1'
            request = urllib.request.Request(
                f'https://fcm.googleapis.com/v1/projects/{project}/messages:send',
                data=json.dumps(dict(message=message)).encode(),
                headers={'Authorization': 'Bearer '+self.credentials.token, 'Content-Type': 'application/json'})
            with urllib.request.urlopen(request, timeout=10) as response:
                result = json.load(response)
            if not isinstance(result.get('name'), str):
                raise PushFailure('invalid_response')
            return result['name']
        except PushFailure:
            raise
        except urllib.error.HTTPError as error:
            # متن پاسخ، توکن یا اعتبارنامه در لاگ/وضعیت عمومی بازتاب داده نمی‌شوند.
            code = 'http_'+str(error.code)
            try:
                details = json.loads(error.read(8192)).get('error', {}).get('details', [])
                if any(d.get('@type', '').endswith('FcmError') and d.get('errorCode') == 'UNREGISTERED' for d in details):
                    code = 'unregistered'
            except (ValueError, TypeError):
                pass
            retry_after = error.headers.get('Retry-After', '')
            delay = min(int(retry_after), 3600) if retry_after.isdigit() else 0
            raise PushFailure(code, retry=error.code in (429, 500, 503), delay=delay) from None
        except ImportError:
            raise PushFailure('sender_dependency_missing') from None
        except Exception:
            raise PushFailure('transport_or_auth_error', retry=True) from None


class PushService:
    def __init__(self, directory, sender=None):
        self.lock = threading.RLock()
        path = Path(directory) / 'push.sqlite3'
        self.db = sqlite3.connect(path, check_same_thread=False)
        self.db.row_factory = sqlite3.Row
        if os.name != 'nt':
            path.chmod(0o600)
        self.db.executescript('''
            PRAGMA journal_mode=WAL;
            CREATE TABLE IF NOT EXISTS devices(id TEXT PRIMARY KEY, secret TEXT NOT NULL,
                token TEXT NOT NULL, enabled INTEGER NOT NULL DEFAULT 1, updated REAL NOT NULL);
            CREATE TABLE IF NOT EXISTS deliveries(id TEXT PRIMARY KEY, device TEXT NOT NULL,
                event TEXT NOT NULL, created REAL NOT NULL, expires REAL NOT NULL,
                state TEXT NOT NULL DEFAULT 'pending', attempts INTEGER NOT NULL DEFAULT 0,
                next_attempt REAL NOT NULL, error TEXT NOT NULL DEFAULT '', receipt TEXT NOT NULL DEFAULT '');
        ''')
        self.sender = sender or FcmSender(os.environ.get('HOMA_FCM_CREDENTIALS', str(Path(directory) / 'firebase-service-account.json')))
        self.stop = threading.Event()
        self.thread = threading.Thread(target=self.run, daemon=True, name='homa-push')

    def identity(self, data):
        ident, secret = data.get('device_id', ''), data.get('device_secret', '')
        if not isinstance(ident, str) or not re.fullmatch(r'[a-zA-Z0-9_-]{16,80}', ident):
            raise ValueError('شناسهٔ گوشی نامعتبر است')
        if not isinstance(secret, str) or not re.fullmatch(r'[a-zA-Z0-9_-]{32,128}', secret):
            raise ValueError('اعتبار ثبت گوشی نامعتبر است')
        return ident, hashlib.sha256(secret.encode()).hexdigest()

    def register(self, data):
        ident, digest = self.identity(data)
        token = data.get('token', '')
        if not isinstance(token, str) or not 20 <= len(token) <= 4096 or any(c.isspace() for c in token):
            raise ValueError('توکن اعلان نامعتبر است')
        with self.lock:
            row = self.db.execute('SELECT secret FROM devices WHERE id=?', (ident,)).fetchone()
            if row and not hmac.compare_digest(row['secret'], digest):
                raise ValueError('اعتبار ثبت گوشی مطابقت ندارد')
            if not row and self.db.execute('SELECT count(*) FROM devices').fetchone()[0] >= 100:
                raise ValueError('ظرفیت ثبت گوشی پر است')
            self.db.execute('INSERT INTO devices VALUES (?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET token=excluded.token, enabled=1, updated=excluded.updated',
                            (ident, digest, token, 1, time.time()))
            self.db.commit()
        return dict(registered=True, configured=self.sender.configured)

    def verify_device(self, data):
        ident, digest = self.identity(data)
        row = self.db.execute('SELECT * FROM devices WHERE id=?', (ident,)).fetchone()
        if not row or not row['enabled'] or not hmac.compare_digest(row['secret'], digest):
            raise ValueError('گوشی ثبت‌شده پیدا نشد')
        return ident

    def refresh(self, data):
        # کار پس‌زمینه اجازهٔ فعال‌سازی دوبارهٔ گوشی غیرفعال‌شده را ندارد.
        token = data.get('token', '')
        if not isinstance(token, str) or not 20 <= len(token) <= 4096 or any(c.isspace() for c in token):
            raise ValueError('توکن اعلان نامعتبر است')
        with self.lock:
            ident = self.verify_device(data)
            self.db.execute('UPDATE devices SET token=?,updated=? WHERE id=?', (token, time.time(), ident))
            self.db.commit()
        return dict(registered=True, configured=self.sender.configured)

    def unregister(self, data):
        with self.lock:
            ident = self.verify_device(data)
            self.db.execute('UPDATE devices SET enabled=0,token=? WHERE id=?', ('', ident))
            self.db.execute("UPDATE deliveries SET state='cancelled' WHERE device=? AND state='pending'", (ident,))
            self.db.commit()
        return dict(disabled=True)

    def enqueue(self, event, device=None, ttl=900):
        if not self.sender.configured:
            raise ValueError('ارسال FCM هنوز در رزبری پیکربندی نشده است')
        if not all(isinstance(event.get(k), str) and 0 < len(event[k]) <= limit for k, limit in [('id', 128), ('title', 150), ('body', 1000)]):
            raise ValueError('اعلان نامعتبر است')
        now = time.time()
        with self.lock:
            if self.db.execute("SELECT count(*) FROM deliveries WHERE state='pending'").fetchone()[0] >= 1000:
                raise ValueError('ظرفیت اعلان‌های منتظر پر است')
            devices = self.db.execute('SELECT id FROM devices WHERE enabled=1').fetchall()
            count = 0
            for row in devices:
                if device and row['id'] != device:
                    continue
                delivery = hashlib.sha256((event['id']+':'+row['id']).encode()).hexdigest()
                result = self.db.execute('INSERT OR IGNORE INTO deliveries(id,device,event,created,expires,next_attempt) VALUES (?,?,?,?,?,?)',
                    (delivery, row['id'], json.dumps(event, ensure_ascii=False), now, now+min(max(ttl, 1), 86400), now))
                count += result.rowcount
            self.db.commit()
        return dict(queued=count, event_id=event['id'], device_received=False)

    def test(self, data):
        with self.lock:
            ident = self.verify_device(data)
        return self.enqueue(dict(id='test_'+uuid.uuid4().hex, module_id='', title='آزمون اعلان هما',
            body='مسیر اعلان گوشی و رزبری برقرار است؛ این هشدار واقعی سنسور نیست.'), device=ident, ttl=300)

    def status(self):
        with self.lock:
            counts = {r[0]: r[1] for r in self.db.execute('SELECT state,count(*) FROM deliveries GROUP BY state')}
            return dict(configured=self.sender.configured,
                devices=self.db.execute('SELECT count(*) FROM devices WHERE enabled=1').fetchone()[0], deliveries=counts,
                acceptance_is_delivery=False)

    def tick(self):
        with self.lock:
            now = time.time()
            self.db.execute("UPDATE deliveries SET state='expired' WHERE state='pending' AND expires<=?", (now,))
            row = self.db.execute("SELECT d.*,v.token,v.enabled FROM deliveries d JOIN devices v ON d.device=v.id WHERE d.state='pending' AND d.next_attempt<=? ORDER BY d.created LIMIT 1", (now,)).fetchone()
            self.db.commit()
        if not row:
            return
        state, error, receipt, delay = 'accepted_by_fcm', '', '', 0
        try:
            if not row['enabled']:
                raise PushFailure('disabled')
            receipt = self.sender.send(row['token'], json.loads(row['event']), row['expires']-time.time())
        except PushFailure as failure:
            error = str(failure)
            state = 'pending' if failure.retry and row['attempts'] < 5 else 'failed'
            delay = max(failure.delay, min(30 * 2 ** row['attempts'], 1800))
        except Exception:
            state, error = 'failed', 'sender_error'
        with self.lock:
            if error == 'unregistered':
                self.db.execute('UPDATE devices SET enabled=0,token=? WHERE id=?', ('', row['device']))
            self.db.execute('UPDATE deliveries SET state=?,attempts=attempts+1,next_attempt=?,error=?,receipt=? WHERE id=?',
                (state, time.time()+delay, error, receipt, row['id']))
            # وضعیت ارسال تشخیصی است، نه آرشیو هشدار؛ از رشد نامحدود جلوگیری می‌شود.
            self.db.execute("DELETE FROM deliveries WHERE state!='pending' AND created<?", (time.time()-30*86400,))
            self.db.commit()

    def run(self):
        while not self.stop.wait(2):
            try:
                self.tick()
            except Exception:
                # خطای اعلان نباید سرویس MQTT و آرشیو را متوقف کند.
                self.stop.wait(5)
