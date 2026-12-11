"""برق واقعی قطع نمی‌شود؛ بوت، ساعت و اعلان با نمونهٔ ساختگی آزموده می‌شوند."""
import json
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from server import Store
from alert_service import AlertService, power_duration
from power_service import PowerService


class PowerTests(unittest.TestCase):
    def test_notification_duration_is_readable_without_zero_units(self):
        cases = [(0, '۰ ثانیه'), (45, '۴۵ ثانیه'), (60, '۱ دقیقه'),
                 (900, '۱۵ دقیقه'), (3600, '۱ ساعت'), (3725, '۱ ساعت و ۲ دقیقه و ۵ ثانیه'),
                 (90061, '۱ روز و ۱ ساعت و ۱ دقیقه و ۱ ثانیه')]
        for seconds, text in cases:
            with self.subTest(seconds=seconds):
                self.assertEqual(power_duration(seconds), text+' (تقریبی)')
        for invalid in (None, -1, True, float('nan'), '60'):
            self.assertEqual(power_duration(invalid), 'مدت نامشخص')

    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.store = Store(Path(self.folder.name)/'test.sqlite3')
        self.store.set_setting('installation', 'test')
        self.sample = ('boot-a', 100, 1800000000, True)
        self.sent = []
        sender = SimpleNamespace(sender=SimpleNamespace(configured=True),
            enqueue=lambda e, ttl: self.sent.append((e, ttl)))
        self.alerts = AlertService(self.store, lambda: sender, lambda: self.sample[2])
        self.power = PowerService(self.store, self.alerts, lambda: self.sample)

    def tearDown(self):
        self.store.db.close()
        self.folder.cleanup()

    def reboot(self):
        self.power.tick()
        self.sample = ('boot-b', 100, 1800001000, True)
        self.power.tick()

    def test_first_install_and_service_restart_not_outage(self):
        self.power.tick()
        again = PowerService(self.store, self.alerts, lambda: self.sample)
        again.tick()
        self.assertEqual(self.power.history(), [])

    def test_boot_event_exactly_once_and_durable_archive_push(self):
        self.reboot()
        self.power.tick()
        self.assertEqual(len(self.power.history()), 1)
        row = self.power.history()[0]
        self.assertEqual(row['duration_seconds'], 900)
        history = self.alerts.history(module='system-power')
        self.assertEqual(len(history), 1)
        self.assertEqual(json.loads(history[0]['payload'])['event_id'], row['event_id'])
        self.alerts.dispatch(); self.alerts.dispatch()
        self.assertEqual(len(self.sent), 1)
        self.assertIn('تقریبی', self.sent[0][0]['body'])
        self.assertIn('۱۵ دقیقه (تقریبی)', self.sent[0][0]['body'])
        self.assertNotIn('900', self.sent[0][0]['body'])
        self.assertGreater(self.sent[0][1], 900)
        again = PowerService(self.store, self.alerts, lambda: self.sample)
        again.tick()
        self.assertEqual(len(again.history()), 1)

    def test_wait_for_clock_sync_and_unknown_negative_duration(self):
        self.power.tick()
        self.sample = ('boot-b', 100, 1000, False)
        self.power.tick()
        self.assertEqual(self.store.setting('power_heartbeat_v1')['boot_id'], 'boot-a')
        self.sample = ('boot-b', 100, 1799999000, True)
        self.power.tick()
        self.assertIsNone(self.power.history()[0]['duration_seconds'])
        self.assertTrue(self.power.history()[0]['time_uncertain'])

    def test_clean_stop_recorded_but_not_claimed_power_loss(self):
        self.power.tick(); self.power.close()
        self.sample = ('boot-b', 100, 1800001000, True)
        self.power.tick()
        self.assertTrue(self.power.history()[0]['previous_service_stopped'])

    def test_history_survives_alert_archive_cleanup(self):
        self.reboot()
        self.sample = ('boot-b', 100, 1800001000+40*86400, True)
        self.alerts.dispatch()
        info = self.alerts.archive('register', dict(consumer='test'))
        page = self.alerts.archive('page', dict(consumer='test', through=info['through']))
        self.alerts.archive('ack', dict(consumer='test', after=page['next_after'], stream_id='test'))
        self.assertEqual(len(self.power.history()), 1)


if __name__ == '__main__':
    unittest.main()
