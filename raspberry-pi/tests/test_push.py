"""آزمون اعلان با فرستندهٔ ساختگی؛ بدون تماس با گوگل، گوشی یا ماژول واقعی."""
import json
from pathlib import Path
import sys
import tempfile
import time
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from push_service import PushService, PushFailure


class Sender:
    configured = True
    def __init__(self):
        self.sent, self.failure = [], None
    def send(self, token, event, ttl):
        self.sent.append((token, event, ttl))
        if self.failure:
            raise self.failure
        return 'projects/test/messages/test-only'


class PushTests(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.sender = Sender()
        self.push = PushService(self.folder.name, self.sender)
        self.device = dict(device_id='phone-test-123456', device_secret='a'*64, token='test-token-'+('b'*40))
        self.push.register(self.device)
        self.event = dict(id='event-test', module_id='underground', title='آزمایش', body='هشدار ساختگی')
    def tearDown(self):
        self.push.db.close()
        self.folder.cleanup()
    def state(self):
        return self.push.db.execute('SELECT state FROM deliveries').fetchone()[0]
    def test_refresh_never_reenables_disabled_phone(self):
        self.push.refresh(dict(self.device, token='rotated-token-'+'z'*40))
        self.assertTrue(self.push.db.execute('SELECT token FROM devices').fetchone()[0].startswith('rotated-token-'))
        self.push.unregister(self.device)
        with self.assertRaises(ValueError): self.push.refresh(self.device)
        self.assertEqual(self.push.status()['devices'], 0)

    def test_registration_ownership_and_no_secret_in_status(self):
        with self.assertRaises(ValueError): self.push.register(dict(self.device, device_secret='c'*64))
        raw = json.dumps(self.push.status())
        self.assertNotIn(self.device['token'], raw)
        self.assertNotIn(self.device['device_secret'], raw)
    def test_enqueue_persist_and_deduplicate(self):
        self.assertEqual(self.push.enqueue(self.event)['queued'], 1)
        self.assertEqual(self.push.enqueue(self.event)['queued'], 0)
        self.assertFalse(self.sender.sent)
        self.push.tick()
        self.assertEqual(self.state(), 'accepted_by_fcm')
        self.assertFalse(self.push.status()['acceptance_is_delivery'])
        self.assertEqual(len(self.sender.sent), 1)
    def test_retry_backoff(self):
        self.sender.failure = PushFailure('http_429', retry=True, delay=120)
        self.push.enqueue(self.event)
        self.push.tick()
        self.assertEqual(self.state(), 'pending')
        row = self.push.db.execute('SELECT * FROM deliveries').fetchone()
        self.assertGreater(row['next_attempt'], time.time()+110)
        self.push.tick()
        self.assertEqual(len(self.sender.sent), 1)
    def test_invalid_token_is_disabled(self):
        self.sender.failure = PushFailure('unregistered')
        self.push.enqueue(self.event)
        self.push.tick()
        self.assertEqual(self.state(), 'failed')
        self.assertEqual(self.push.status()['devices'], 0)
    def test_expiry(self):
        self.push.enqueue(self.event)
        self.push.db.execute('UPDATE deliveries SET expires=0')
        self.push.db.commit()
        self.push.tick()
        self.assertEqual(self.state(), 'expired')
        self.assertFalse(self.sender.sent)
    def test_disable_cancels_pending(self):
        self.push.enqueue(self.event)
        self.push.unregister(self.device)
        self.push.tick()
        self.assertEqual(self.state(), 'cancelled')
        self.assertFalse(self.sender.sent)
    def test_missing_account_is_honest(self):
        self.sender.configured = False
        with self.assertRaises(ValueError): self.push.test(self.device)
        self.assertEqual(self.push.status()['deliveries'], {})
    def test_pending_survives_restart(self):
        self.push.enqueue(self.event)
        self.push.db.close()
        self.push = PushService(self.folder.name, self.sender)
        self.push.tick()
        self.assertEqual(self.state(), 'accepted_by_fcm')
    def test_test_notification_only_targets_owner(self):
        self.push.register(dict(self.device, device_id='other-phone-12345', device_secret='d'*64))
        result = self.push.test(self.device)
        self.assertEqual(result['queued'], 1)
        self.assertFalse(result['device_received'])


if __name__ == '__main__': unittest.main()
