"""فرستندهٔ خصوصی تصاویر هما به الکنو."""
import base64
import json
import re
import time
import urllib.request

from drive_archive import DriveArchive


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        # اعتبارنامه نباید به مقصد دیگری منتقل شود.
        return None


class EleknowArchive(DriveArchive):
    table = 'eleknow_uploads'
    config_name = 'eleknow-archive.json'
    endpoint = 'https://www.eleknow.com/wp-json/homa-alarm/v1/images/'
    retention_seconds = 7 * 86400
    _next_cleanup = 0.0

    def prune_uploaded(self, now):
        # رسید الکنو باید دقیقاً با شناسهٔ عکس یکسان باشد. رخداد و رسید حفظ می‌شوند.
        with self.store.lock, self.store.db:
            return self.store.db.execute('''
                DELETE FROM motion_images WHERE ts <= ? AND id IN (
                    SELECT id FROM eleknow_uploads WHERE remote_id = id
                )
            ''', (now - self.retention_seconds,)).rowcount

    def tick(self):
        if self.enabled() and time.monotonic() >= self._next_cleanup:
            self.prune_uploaded(time.time())
            self._next_cleanup = time.monotonic() + 3600
        super().tick()

    def upload(self, ident, image):
        if not re.fullmatch('[a-f0-9]{32}', ident) or not 4 < len(image) <= 500000:
            raise ValueError('invalid image')
        config = json.loads(self.credentials.read_text(encoding='utf-8'))
        auth = base64.b64encode((config['username'] + ':' + config['application_password']).encode()).decode()
        request = urllib.request.Request(self.endpoint + ident, image, {
            'Authorization': 'Basic ' + auth, 'Content-Type': 'image/jpeg',
        }, method='POST')
        with urllib.request.build_opener(NoRedirect()).open(request, timeout=10) as response:
            result = json.loads(response.read(8192))
        if result.get('ok') is not True or result.get('id') != ident:
            raise ValueError('invalid upload receipt')
        return ident
