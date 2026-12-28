"""آرشیو خصوصی تصاویر دزدگیر در Google Drive؛ بدون توقف مسیر تشخیص حرکت."""
import json
import re
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid


class DriveArchive:
    table = 'drive_uploads'
    config_name = 'drive-oauth.json'

    def __init__(self, store, directory):
        self.store = store
        self.credentials = directory / self.config_name
        self.stop = threading.Event()
        self.thread = threading.Thread(target=self.run, daemon=True, name='homa-drive')
        self.token = None
        self.expires = 0
        self.folder = None
        with store.lock:
            store.db.execute(f'''CREATE TABLE IF NOT EXISTS {self.table} (
                id TEXT PRIMARY KEY, attempts INTEGER NOT NULL DEFAULT 0,
                next_attempt REAL NOT NULL DEFAULT 0, remote_id TEXT, error TEXT NOT NULL DEFAULT '')''')
            store.db.commit()

    def enabled(self):
        return self.credentials.is_file()

    def request(self, url, data=None, headers=None, method=None):
        req = urllib.request.Request(url, data=data, headers=headers or {}, method=method)
        with urllib.request.urlopen(req, timeout=15) as response:
            return json.load(response)

    def access_token(self):
        if self.token and time.time() < self.expires:
            return self.token
        credentials = json.loads(self.credentials.read_text(encoding='utf-8'))
        data = urllib.parse.urlencode(dict(client_id=credentials['client_id'],
            client_secret=credentials['client_secret'], refresh_token=credentials['refresh_token'],
            grant_type='refresh_token')).encode()
        result = self.request('https://oauth2.googleapis.com/token', data)
        self.token = result['access_token']
        self.expires = time.time() + max(0, int(result['expires_in']) - 60)
        return self.token

    def api(self, path, data=None, content_type='application/json', method=None):
        return self.request('https://www.googleapis.com' + path, data,
            {'Authorization': 'Bearer ' + self.access_token(), 'Content-Type': content_type}, method)

    def get_folder(self, name, parent=None):
        query = "trashed = false and mimeType = 'application/vnd.google-apps.folder' and name = '" + name + "'"
        if parent:
            query += " and '" + parent + "' in parents"
        else:
            query += " and 'root' in parents"
        args = urllib.parse.urlencode(dict(q=query, fields='files(id)', pageSize=100))
        found = self.api('/drive/v3/files?' + args).get('files', [])
        if found:
            return found[0]['id']
        metadata = dict(name=name, mimeType='application/vnd.google-apps.folder')
        if parent:
            metadata['parents'] = [parent]
        return self.api('/drive/v3/files?fields=id', json.dumps(metadata).encode())['id']

    def upload(self, ident, image):
        if not re.fullmatch('[a-f0-9]{32}', ident):
            raise ValueError('invalid id')
        if not self.folder:
            self.folder = self.get_folder('Alarm', self.get_folder('Homa'))
        # شناسهٔ رخداد برای پیدا کردن آپلود قبلی پس از قطع ارتباط ثابت می‌ماند.
        query = "trashed = false and '" + self.folder + "' in parents and name = 'alarm-" + ident + ".jpg'"
        args = urllib.parse.urlencode(dict(q=query, fields='files(id)', pageSize=100))
        found = self.api('/drive/v3/files?' + args).get('files', [])
        if found:
            return found[0]['id']
        boundary = 'homa_' + uuid.uuid4().hex
        metadata = json.dumps(dict(name='alarm-' + ident + '.jpg', mimeType='image/jpeg',
                                   parents=[self.folder])).encode()
        body = (('--' + boundary + '\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n').encode()
                + metadata + ('\r\n--' + boundary + '\r\nContent-Type: image/jpeg\r\n\r\n').encode()
                + image + ('\r\n--' + boundary + '--\r\n').encode())
        return self.api('/upload/drive/v3/files?uploadType=multipart&fields=id', body,
                        'multipart/related; boundary=' + boundary)['id']

    def tick(self):
        if not self.enabled():
            return
        with self.store.lock:
            row = self.store.db.execute(f'''SELECT u.id,u.attempts,i.jpeg FROM {self.table} u
                JOIN motion_images i ON i.id=u.id WHERE u.remote_id IS NULL AND u.next_attempt<=?
                ORDER BY i.ts LIMIT 1''', (time.time(),)).fetchone()
        if not row:
            return
        try:
            remote = self.upload(row['id'], bytes(row['jpeg']))
            with self.store.lock:
                self.store.db.execute(f"UPDATE {self.table} SET remote_id=?,error='' WHERE id=?", (remote, row['id']))
                self.store.db.commit()
        except Exception as error:
            # فقط نوع خطا ثبت می‌شود؛ توکن و محتوای درخواست وارد لاگ نمی‌شوند.
            self.token = None
            self.folder = None
            delay = min(300, 2 ** min(row['attempts'] + 1, 8))
            with self.store.lock:
                self.store.db.execute(f'''UPDATE {self.table} SET attempts=attempts+1,next_attempt=?,error=?
                    WHERE id=?''', (time.time() + delay, type(error).__name__, row['id']))
                self.store.db.commit()

    def run(self):
        while not self.stop.is_set():
            try:
                self.tick()
            except Exception:
                pass
            self.stop.wait(0.5)
