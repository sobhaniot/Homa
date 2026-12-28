"""آزمون بدون دست‌زدن به GPIO یا ارسال اعلان واقعی."""
import sqlite3
import sys
import threading
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from motion_service import MotionService, read_gpio18


class Store:
    def __init__(self):
        self.lock = threading.RLock()
        self.db = sqlite3.connect(':memory:', check_same_thread=False)
        self.db.row_factory = sqlite3.Row
        self.settings = {}

    def setting(self, key, default=None):
        return self.settings.get(key, default)

    def set_setting(self, key, value):
        self.settings[key] = value


class MotionTests(unittest.TestCase):
    def setUp(self):
        self.store = Store()
        self.now = 100
        self.notices = []
        alerts = SimpleNamespace(record=lambda *args: self.notices.append(args))
        self.motion = MotionService(self.store, alerts, clock=lambda: self.now)

    def tearDown(self):
        self.store.db.close()

    def sample(self, value):
        self.motion.sample(value)
        self.now += .3
        self.motion.sample(value)
        self.now += .3

    def test_default_off_and_monitor_never_push(self):
        self.sample(False)
        self.sample(True)
        self.assertEqual(self.motion.history(), [])
        self.motion.configure(dict(mode='monitor', cooldown=60))
        self.sample(False)
        self.sample(True)
        self.assertEqual(len(self.motion.history()), 1)
        self.assertFalse(self.motion.state()['alarm'])
        self.assertEqual(self.notices, [])

    def test_alarm_latches_and_limits_notifications(self):
        self.motion.configure(dict(mode='alarm', cooldown=60))
        self.sample(False)
        self.sample(True)
        self.assertTrue(self.motion.state()['alarm'])
        self.assertEqual(len(self.notices), 1)
        self.motion.reset()
        self.sample(True)
        self.assertFalse(self.motion.state()['alarm'])
        self.sample(False)
        self.sample(True)
        self.assertTrue(self.motion.state()['alarm'])
        self.assertEqual(len(self.notices), 1)
        self.motion.configure(dict(mode='off', cooldown=60))
        self.assertFalse(self.motion.state()['alarm'])

    def test_invalid_configuration_rejected(self):
        for config in (dict(mode='bad'), dict(mode='alarm', cooldown=True),
                       dict(mode='alarm', cooldown=0)):
            with self.assertRaises(ValueError):
                self.motion.configure(config)

    def test_continuous_motion_captures_without_count_limit(self):
        self.motion.configure(dict(mode='alarm', cooldown=5))
        with patch.object(self.motion, 'snapshot', return_value=b'\xff\xd8test\xff\xd9'):
            self.sample(False)
            self.sample(True)
            for _ in range(3):
                self.now += 6
                self.motion.sample(True)
        images = self.motion.images()
        self.assertEqual(len(images), 4)
        self.assertEqual(len(self.notices), 4)
        part = self.motion.image_chunk(images[0]['id'], 0)
        self.assertEqual(part['total'], 8)
        with self.assertRaises(ValueError):
            self.motion.image_chunk(images[0]['id'], -1)

    def test_delete_only_selected_image(self):
        self.motion.configure(dict(mode='alarm', cooldown=5))
        with patch.object(self.motion, 'snapshot', return_value=b'\xff\xd8test\xff\xd9'):
            self.sample(False)
            self.sample(True)
            self.now += 6
            self.motion.sample(True)
        images = self.motion.images()
        self.assertEqual(len(images), 2)
        self.assertTrue(self.motion.delete_image(images[0]['id'])['ok'])
        self.assertEqual([x['id'] for x in self.motion.images()], [images[1]['id']])
        with self.assertRaises(ValueError):
            self.motion.delete_image(images[0]['id'])
        with self.assertRaises(ValueError):
            self.motion.delete_image('../invalid')

    @patch('motion_service.shutil.which', return_value='pinctrl')
    @patch('motion_service.subprocess.run')
    def test_input_only_and_active_low(self, run, _which):
        run.return_value.stdout = '18: ip pu | lo // GPIO18 = input'
        self.assertTrue(read_gpio18())
        run.return_value.stdout = '18: ip pu | hi // GPIO18 = input'
        self.assertFalse(read_gpio18())
        run.return_value.stdout = '18: op | lo // GPIO18 = output'
        with self.assertRaises(RuntimeError):
            read_gpio18()
        run.return_value.stdout = 'GPIO 18: level=0 fsel=0 func=INPUT'
        self.assertTrue(read_gpio18())
        run.assert_called_with(['pinctrl', 'get', '18'], capture_output=True,
                               text=True, timeout=2, check=True)


if __name__ == '__main__':
    unittest.main()
