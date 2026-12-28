"""آزمون سرتاسری آرشیو با فایل JPEG مصنوعی و حذف فقط همان نمونه."""
import argparse
import base64
from datetime import datetime
import json
from pathlib import Path
from urllib.error import HTTPError
import urllib.request
import uuid

from eleknow_archive import EleknowArchive, NoRedirect


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('synthetic_jpeg', type=Path)
    args = parser.parse_args()
    image = args.synthetic_jpeg.read_bytes()
    archive = EleknowArchive.__new__(EleknowArchive)
    archive.credentials = Path('/var/lib/homa/eleknow-archive.json.awaiting-test')
    config = json.loads(archive.credentials.read_text(encoding='utf-8'))
    auth = base64.b64encode((config['username'] + ':' + config['application_password']).encode()).decode()
    opener = urllib.request.build_opener(NoRedirect())
    ident = uuid.uuid4().hex

    def request(method, url):
        req = urllib.request.Request(url, headers={'Authorization': 'Basic ' + auth}, method=method)
        with opener.open(req, timeout=10) as response:
            return response.headers.get_content_type(), response.read(500001)

    item = archive.endpoint + ident
    listing = archive.endpoint.rstrip('/') + '?offset=0'
    print('POST', datetime.now().astimezone().isoformat(), 'id=' + ident, flush=True)
    try:
        archive.upload(ident, image)
    except HTTPError as error:
        raw = error.read(2048).decode('utf-8', 'replace')
        # هیچ HTML خام یا هدر احراز هویت وارد گزارش نمی‌شود.
        try:
            data = json.loads(raw)
            body = {k: str(data[k])[:240] for k in ('code', 'message') if k in data}
            for key, value in body.items():
                for secret in (config['application_password'], config['username'], auth):
                    if secret:
                        value = value.replace(secret, '[redacted]')
                body[key] = value
        except (ValueError, TypeError):
            body = {'format': error.headers.get_content_type(), 'detail': 'Non-JSON body omitted'}
        print('RESPONSE', datetime.now().astimezone().isoformat(), 'HTTP', error.code,
              json.dumps(body, ensure_ascii=False), flush=True)
        raise SystemExit(1) from None
    print('RESPONSE', datetime.now().astimezone().isoformat(), 'HTTP 2xx, receipt confirmed', flush=True)
    try:
        mime, downloaded = request('GET', item)
        if mime != 'image/jpeg' or downloaded != image:
            raise RuntimeError('Original JPEG did not round-trip')
        if not any(row['id'] == ident for row in json.loads(request('GET', listing)[1])['images']):
            raise RuntimeError('Synthetic image missing from list')
    finally:
        # شناسهٔ تصادفی همین آزمون حذف می‌شود، نه هیچ تصویر واقعی.
        if json.loads(request('DELETE', item)[1]).get('ok') is not True:
            raise RuntimeError('Synthetic image deletion not confirmed')
    try:
        request('GET', item)
    except HTTPError as error:
        if error.code != 404:
            raise
    else:
        raise RuntimeError('Deleted image remains available')
    if any(row['id'] == ident for row in json.loads(request('GET', listing)[1])['images']):
        raise RuntimeError('Deleted image remains in list')
    print('PASS: upload, original JPEG, list, delete, GET 404, list cleared')


if __name__ == '__main__':
    main()
