"""دسترسی اعلان با گوشی و TLS ساختگی؛ بدون تماس با شبکه یا تغییر دستگاه."""
import json
from pathlib import Path
import ssl
import sys
import tempfile
import time
import unittest
from unittest.mock import Mock
from types import SimpleNamespace
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from server import Application, Handler


class AlertAccessTests(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.app = Application(self.folder.name, 'test-password', 'test-mqtt')
        self.app.store.set_setting('web_auth_required', False)
        self.device = dict(installation=self.app.store.setting('installation'), device_id='test-phone-1234567', device_secret='a'*64, token='test-token-'+'b'*40)
        self.app.push.register(self.device)
        module = self.app.store.modules()[0]
        self.app.alerts.save(module['id'], dict(revision=0, rules=[dict(id='test', name='آزمون', field='TempIn', threshold=10, condition='above', enabled=True, hold_seconds=0)]), {'TempIn'})
        self.app.alerts.evaluate(module, dict(ts=time.time(), payload=json.dumps(dict(TempIn=20))))
        self.event = self.app.alerts.events()[0]['event_id']

    def tearDown(self):
        self.app.push.db.close()
        self.app.store.db.close()
        self.folder.cleanup()

    def request(self, path, data=None, tls=True):
        handler = object.__new__(Handler)
        handler.server = SimpleNamespace(app=self.app)
        handler.path, handler.command, handler.headers = path, 'POST', {}
        handler.client_address = ('192.168.1.8', 1234)
        handler.connection = Mock(spec=ssl.SSLSocket) if tls else object()
        handler.body = lambda: data or self.device
        handler.reply = lambda status, payload: (status, payload)
        return handler.dispatch()

    def test_read_has_no_ack_and_ack_preserves_active_event(self):
        self.assertEqual(self.request('/api/push/alerts')[0], 200)
        self.assertIsNone(self.app.alerts.events()[0]['acknowledged'])
        self.assertEqual(self.request('/api/push/ack', dict(self.device, event_id=self.event))[0], 200)
        event = self.app.alerts.events()[0]
        self.assertIsNotNone(event['acknowledged'])
        self.assertIsNone(event['resolved'])
        self.assertEqual([r['kind'] for r in self.request('/api/push/alert-history')[1]['events']], ['acknowledged', 'raised'])

    def test_power_history_requires_registered_phone_and_tls(self):
        self.assertEqual(self.request('/api/push/power-history'), (200, dict(events=[])))
        with self.assertRaises(ValueError):
            self.request('/api/push/power-history', dict(self.device, device_secret='c'*64))
        self.assertEqual(self.request('/api/push/power-history', tls=False)[0], 403)

    def test_forged_disabled_or_wrong_house_cannot_ack(self):
        for data in (dict(self.device, device_secret='c'*64), dict(self.device, installation='wrong-house')):
            with self.assertRaises(ValueError):
                self.request('/api/push/ack', dict(data, event_id=self.event))
        self.app.push.unregister(self.device)
        with self.assertRaises(ValueError):
            self.request('/api/push/alerts')
        self.assertIsNone(self.app.alerts.events()[0]['acknowledged'])

    def test_plain_http_rejected(self):
        self.assertEqual(self.request('/api/push/alerts', tls=False)[0], 403)


if __name__ == '__main__': unittest.main()
