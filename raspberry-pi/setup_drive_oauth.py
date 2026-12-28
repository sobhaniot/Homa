"""دریافت مجوز کاربر روی رایانه؛ فایل خروجی را در مخزن پروژه قرار ندهید."""
import argparse
import base64
import hashlib
import http.server
import json
import os
from pathlib import Path
import secrets
import time
import urllib.parse
import urllib.request


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('client_json', type=Path, help='فایل OAuth Desktop از Google Cloud')
    args = parser.parse_args()
    client = json.loads(args.client_json.read_text(encoding='utf-8'))['installed']
    state, verifier = secrets.token_urlsafe(32), secrets.token_urlsafe(64)
    challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).decode().rstrip('=')
    result = {}

    class Callback(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            query = urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query)
            if not secrets.compare_digest(query.get('state', [''])[0], state):
                self.send_error(400)
                return
            result.update(code=query.get('code', [''])[0], error=query.get('error', [''])[0])
            self.send_response(200)
            self.end_headers()
            self.wfile.write('Return to the terminal.'.encode())

        def log_message(self, *_):
            pass

    with http.server.HTTPServer(('127.0.0.1', 0), Callback) as server:
        redirect = 'http://127.0.0.1:' + str(server.server_port) + '/'
        params = dict(client_id=client['client_id'], redirect_uri=redirect, response_type='code',
            scope='https://www.googleapis.com/auth/drive.file', access_type='offline', prompt='consent',
            state=state, code_challenge=challenge, code_challenge_method='S256')
        print('Open this URL in the browser and approve access:', flush=True)
        print('https://accounts.google.com/o/oauth2/v2/auth?' + urllib.parse.urlencode(params), flush=True)
        server.timeout = 1
        deadline = time.time() + 300
        while not result and time.time() < deadline:
            server.handle_request()
    if not result.get('code'):
        raise SystemExit('Authorization cancelled or timed out')
    body = urllib.parse.urlencode(dict(client_id=client['client_id'], client_secret=client['client_secret'],
        code=result['code'], code_verifier=verifier, redirect_uri=redirect, grant_type='authorization_code')).encode()
    with urllib.request.urlopen('https://oauth2.googleapis.com/token', body, timeout=20) as response:
        token = json.load(response)
    if not token.get('refresh_token'):
        raise SystemExit('No refresh token returned; revoke prior consent and retry')
    directory = Path(os.environ.get('LOCALAPPDATA', str(Path.home() / '.config'))) / 'Homa'
    directory.mkdir(parents=True, exist_ok=True)
    target = directory / 'drive-oauth.json'
    # فایل قبلی بدون اطلاع بازنویسی نمی‌شود.
    with target.open('x', encoding='utf-8') as output:
        json.dump(dict(client_id=client['client_id'], client_secret=client['client_secret'],
                       refresh_token=token['refresh_token']), output)
    if os.name != 'nt':
        target.chmod(0o600)
    print('Private credentials saved to:', target)


if __name__ == '__main__':
    main()
